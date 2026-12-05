require "date"
require "yaml"
require "zlib"

module Sitepress
  # Reads frontmatter-style YAML that's embedded in an image file, so photos
  # can carry their own data, like alt text or a caption, the way pages carry
  # frontmatter:
  #
  #   magick photo.jpg -set comment "alt: A lake at dusk" photo.jpg
  #
  # JPEG keeps it in the comment segment (COM). PNG keeps it in a text chunk
  # (tEXt or iTXt) with the "Comment" keyword. Comments that aren't a YAML
  # mapping, like "Created with GIMP", are ignored.
  module ImageMetadata
    JPEG_SIGNATURE = "\xFF\xD8".b
    PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b
    JPEG_COMMENT = 0xFE
    JPEG_START_OF_SCAN = 0xDA

    def self.read(path)
      text = File.open(path, "rb") { |file| comment(file) }
      data = text && YAML.safe_load(text, permitted_classes: [Date, Time])
      data.is_a?(Hash) ? data : {}
    rescue Errno::ENOENT, Psych::Exception, ArgumentError
      {}
    end

    def self.comment(file)
      signature = file.read(8).to_s
      if signature.start_with?(JPEG_SIGNATURE)
        file.seek(2)
        jpeg_comment(file)
      elsif signature == PNG_SIGNATURE
        png_comment(file)
      end
    end

    # Walks the header segments, which come before the image data.
    def self.jpeg_comment(file)
      while (marker = file.read(2)) && marker.getbyte(0) == 0xFF
        length = file.read(2)&.unpack1("n") or return
        case marker.getbyte(1)
        when JPEG_COMMENT then return utf8(file.read(length - 2))
        when JPEG_START_OF_SCAN then return
        else file.seek(length - 2, IO::SEEK_CUR)
        end
      end
    end

    # Text chunks may come before or after the image data, so skip over
    # everything else without reading it.
    def self.png_comment(file)
      while (header = file.read(8)) && header.bytesize == 8
        length, type = header.unpack("Na4")
        return if type == "IEND"
        unless type == "tEXt" || type == "iTXt"
          file.seek(length + 4, IO::SEEK_CUR) # data + CRC
          next
        end
        chunk = file.read(length)
        file.seek(4, IO::SEEK_CUR) # CRC

        case type
        when "tEXt"
          keyword, text = chunk.split("\x00".b, 2)
          return utf8(text) if keyword.casecmp?("comment")
        when "iTXt"
          # keyword\0 compression-flag compression-method language\0 translated\0 text
          keyword, rest = chunk.split("\x00".b, 2)
          next unless keyword.casecmp?("comment") && rest
          compressed = rest.getbyte(0) == 1
          _language, _translated, text = rest.byteslice(2..).split("\x00".b, 3)
          text = Zlib::Inflate.inflate(text) if compressed
          return utf8(text)
        end
      end
    end

    def self.utf8(bytes)
      bytes&.dup&.force_encoding(Encoding::UTF_8)&.scrub
    end
  end
end

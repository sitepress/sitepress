require "fastimage"

module Sitepress
  # A source for image files. Extracts dimensions via fastimage, and any
  # YAML embedded in the image's comment (see ImageMetadata), so images can
  # carry data the way pages carry frontmatter.
  #
  # Example:
  #   image = Image.new(path: "photos/sunset.jpg")
  #   image.width   # => 1920
  #   image.height  # => 1080
  #   image.data["width"]  # => 1920
  #   image.data["alt"]    # => "The sun setting over the bay"
  #
  class Image < Static
    MIME_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze

    def self.mime_types
      MIME_TYPES
    end

    def filename
      path.basename.to_s
    end

    def size
      exists? ? File.size(path) : nil
    end

    def width
      dimensions[0]
    end

    def height
      dimensions[1]
    end

    # Embedded metadata, then the measured dimensions, which always win.
    def data
      @data ||= Data.manage(metadata.merge({
        "width" => width,
        "height" => height
      }.compact))
    end

    def metadata
      @metadata ||= exists? ? ImageMetadata.read(path) : {}
    end

    private

    def dimensions
      @dimensions ||= begin
        return [nil, nil] unless exists?
        FastImage.size(path.to_s) || [nil, nil]
      rescue
        [nil, nil]
      end
    end
  end
end

module Sitepress
  # Builds and parses request paths that carry a content digest, e.g.
  # `/de/foo/hero.webp` <-> `/de/foo/hero-3f9a1c2b.webp`. The digest goes
  # before the last extension, or at the end for files without one.
  #
  # @api private
  module DigestedPath
    # Matches the last path segment of a digested path. Only lowercase hex
    # digests of `Static::DIGEST_LENGTH` characters count, and only the last
    # `-<hex>` is the digest, so `logo-deadbeef-3f9a1c2b.png` parses back to
    # `logo-deadbeef.png`.
    PATTERN = /\A(?<name>.+)-(?<digest>[0-9a-f]{#{Static::DIGEST_LENGTH}})(?<extension>\.[^.]+)?\z/

    # Returns the request path with the digest inserted.
    def self.build(request_path, digest)
      dir, basename = File.split(request_path)
      File.join(dir, filename(basename, digest))
    end

    # Returns the filename with the digest inserted, e.g. `hero-3f9a1c2b.webp`.
    def self.filename(filename, digest)
      extension = File.extname(filename)
      "#{filename.delete_suffix(extension)}-#{digest}#{extension}"
    end

    # Returns `[undigested_request_path, digest]`, or nil if the path
    # doesn't carry a digest.
    def self.parse(request_path)
      dir, basename = File.split(request_path)
      match = PATTERN.match(basename)
      return unless match

      [File.join(dir, "#{match[:name]}#{match[:extension]}"), match[:digest]]
    end
  end
end

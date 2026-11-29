require "forwardable"
require "set"

module Sitepress
  # Flattens a tree of Sitepress::Node and Sitepress:Resource classes into a collection of
  # resources that can be quickly globbed, queried, or accessed.
  class ResourceIndexer
    extend Forwardable
    def_delegators :resources, :each, :size, :index, :[], :last, :length, :fetch, :count, :at

    include Enumerable

    # Used by `#glob` to determine the full path when
    # given a relative glob pattern.
    attr_reader :root_path

    def initialize(node: , root_path: ".")
      @node = node
      @root_path = Pathname.new(root_path)
    end

    def glob(pattern)
      paths = Dir.glob(root_path.join(pattern)).to_set
      resources.select { |r| paths.include?(r.asset.path.to_s) }
    end

    def get(request_path)
      @node.get(request_path)
    end

    # Returns the resource a digested request path such as
    # `/de/foo/hero-3f9a1c2b.webp` points to, whatever digest it carries, or
    # nil. Only the canonical digested path of a resource that has a digest
    # matches. The caller compares the request path with the resource's
    # `digested_request_path` to tell a current digest from a stale one.
    def get_digested(request_path)
      path, digest = DigestedPath.parse(request_path)
      return unless path

      resource = get(path)
      resource if resource&.digest && DigestedPath.build(resource.request_path, digest) == request_path
    end

    private
    def resources
      @node.resources.flatten
    end
  end
end

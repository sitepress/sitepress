require "pathname"
require "sitepress/extensions/proc_manipulator"
require "forwardable"

module Sitepress
  # A collection of pages from a directory.
  class Site
    # Default root_path for site.
    DEFAULT_ROOT_PATH = Pathname.new(".").freeze

    attr_reader :root_path
    attr_writer :resources_pipeline

    extend Forwardable
    def_delegators :resources, :get, :glob
    def_delegators :root, :dig

    def initialize(root_path: DEFAULT_ROOT_PATH)
      self.root_path = root_path
    end

    # A tree representation of the resources within the site. The root is a node that's
    # processed by the `resources_pipeline`.
    def root
      @root ||= Node.new.tap do |root|
        root << asset_node_mapper
        resources_pipeline.process root
      end
    end

    # Maps a path of directories and files into the root node.
    def asset_node_mapper
      Directory.new(pages_path)
    end

    # Returns a list of all the resources within #root.
    def resources
      @resources ||= ResourceIndexer.new(node: root, root_path: pages_path)
    end

    # Resolves a digested request path such as `/de/foo/hero-3f9a1c2b.webp`
    # to `[resource, requested_digest]`. Returns nil if the path carries no
    # digest or the undigested resource is missing or renderable. The caller
    # compares the requested digest with `resource.digest`.
    def get_digested(request_path)
      path, digest = DigestedPath.parse(request_path)
      return unless path

      resource = get(path)
      # Only the canonical digested path matches, not aliases of it.
      return unless resource&.digest && DigestedPath.build(resource.request_path, digest) == request_path

      [resource, digest]
    end

    def reload!
      @resources = @root = nil
      self
    end

    # Root path to website project. Contains helpers, pages, and more.
    def root_path=(path)
      @root_path = Pathname.new(path)
    end

    # Location of website pages.
    def pages_path
      @pages_path ||= root_path.join("pages")
    end

    def pages_path=(path)
      @pages_path = Pathname.new(path)
    end

    # Location of helper files.
    def helpers_path
      @helpers_path ||= root_path.join("helpers")
    end

    def helpers_path=(path)
      @helpers_path = Pathname.new(path)
    end

    # Location of rails assets
    def assets_path
      @assets_path ||= root_path.join("assets")
    end

    def assets_path=(path)
      @assets_path = Pathname.new(path)
    end

    # Location of pages models.
    def models_path
      @models_path ||= root_path.join("models")
    end

    def models_path=(path)
      @models_path = Pathname.new(path)
    end

    # Quick and dirty way to manipulate resources in the site without
    # creating classes that implement the #process_resources method.
    #
    # A common example may be adding data to a resource if it begins with a
    # certain path:
    #
    # ```ruby
    # Sitepress.site.manipulate do |root|
    #   root.get("videos").each do |resource|
    #     resource.data["layout"] = "video"
    #   end
    # end
    # ```
    #
    # A more complex, contrived example that sets index.html as the root node
    # in the site:
    #
    # ```ruby
    # Sitepress.site.manipulate do |root|
    #   root.get("blog").each do |post|
    #     post.move_to root
    #   end
    #
    #   if resource.request_path == "/index"
    #     # Remove the HTML format of index from the current resource level
    #     # so we can level it up.
    #     node = resource.node
    #     node.formats.remove ".html"
    #     node.remove
    #     root.add path: "/", asset: resource.asset # Now we can get to this from `/`.
    #   end
    # end
    # ```
    def manipulate(&block)
      resources_pipeline << Extensions::ProcManipulator.new(block)
    end

    # An array of procs that manipulate the tree and resources from the
    # Node returned by #root.
    def resources_pipeline
      @resources_pipeline ||= ResourcesPipeline.new
    end
  end
end

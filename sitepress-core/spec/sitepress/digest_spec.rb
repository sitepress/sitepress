require "spec_helper"
require "tmpdir"
require "fileutils"
require "digest"

# Digested request paths give files co-located with pages (images, PDFs,
# SVG, CSS, ...) a URL that changes with their content, so they can be
# cached forever. Renderable pages never get one, and neither do templates
# whose engine isn't installed.
RSpec.describe "digested request paths" do
  let(:root) { Pathname.new(Dir.mktmpdir) }
  let(:site) { Sitepress::Site.new(root_path: root) }

  def write(path, content)
    file = root.join("pages", path)
    FileUtils.mkdir_p(file.dirname)
    File.binwrite(file, content)
    file
  end

  def short_digest(content)
    Digest::SHA256.hexdigest(content)[0, 8]
  end

  before do
    write "index.html.erb", "<h1>Home</h1>"
    write "about.html.erb", "<h1>About</h1>"
    write "de/foo/hero.webp", "hero-bytes"
    write "LICENSE", "license text"
    write "logo-deadbeef.png", "logo-bytes"
    write "images/dot.gif", "dot-bytes"
    write "images/icon.svg", "<svg/>"
    write "site.css", "body{}"
    write "site.js", "console.log(1)"
    write "data.json", "{}"
    write "notes.slim", "p = secret"
  end

  after { FileUtils.rm_rf(root) }

  describe Sitepress::Static do
    describe "#digest" do
      it "is the first 8 hex characters of the SHA256 of the file" do
        source = Sitepress::Static.new(path: root.join("pages/de/foo/hero.webp"))
        expect(source.digest).to eq(short_digest("hero-bytes"))
      end

      it "is memoized" do
        source = Sitepress::Static.new(path: root.join("pages/de/foo/hero.webp"))
        digest = source.digest
        write "de/foo/hero.webp", "changed"
        expect(source.digest).to eq(digest)
      end
    end
  end

  describe Sitepress::Page do
    describe "#digest" do
      it "is the content digest for text files such as SVG, CSS, JS and JSON" do
        %w[images/icon.svg site.css site.js data.json].each do |path|
          page = Sitepress::Page.new(path: root.join("pages", path))
          expect(page.digest).to eq(short_digest(File.binread(root.join("pages", path)))), path
        end
      end

      # A template whose engine isn't installed isn't renderable, so it would
      # otherwise be digested and copied as raw source.
      it "is nil for template types such as Markdown and Haml" do
        %w[notes.md notes.html.md notes.markdown notes.html.haml].each do |path|
          page = Sitepress::Page.new(path: write(path, "secret"))
          expect(page.digest).to be_nil, path
        end
      end

      it "is nil for files without a known MIME type, such as Slim or Liquid" do
        %w[notes.slim notes.liquid].each do |path|
          page = Sitepress::Page.new(path: write(path, "secret"))
          expect(page.digest).to be_nil, path
        end
      end
    end
  end

  describe Sitepress::Resource do
    describe "#digested_request_path" do
      it "inserts the digest before the extension" do
        resource = site.get("/de/foo/hero.webp")
        expect(resource.digested_request_path).to eq("/de/foo/hero-#{short_digest("hero-bytes")}.webp")
      end

      it "is set for non-renderable text files such as SVG, CSS, JS and JSON" do
        expect(site.get("/images/icon.svg").digested_request_path).to eq("/images/icon-#{short_digest("<svg/>")}.svg")
        expect(site.get("/site.css").digested_request_path).to eq("/site-#{short_digest("body{}")}.css")
        expect(site.get("/site.js").digested_request_path).to eq("/site-#{short_digest("console.log(1)")}.js")
        expect(site.get("/data.json").digested_request_path).to eq("/data-#{short_digest("{}")}.json")
      end

      it "is nil for files without an extension, which have no known MIME type" do
        expect(site.get("/LICENSE").digested_request_path).to be_nil
      end

      it "is nil for templates whose engine isn't installed" do
        resource = site.get("/notes.slim")
        expect(resource.renderable?).to be false
        expect(resource.digested_request_path).to be_nil
      end

      it "appends another digest to filenames that already end in -<hex>" do
        resource = site.get("/logo-deadbeef.png")
        expect(resource.digested_request_path).to eq("/logo-deadbeef-#{short_digest("logo-bytes")}.png")
      end

      it "is nil for renderable pages" do
        expect(site.get("/about").digested_request_path).to be_nil
        expect(site.get("/about").digest).to be_nil
      end
    end

    describe "#digested_request_filename" do
      it "is private, like request_filename" do
        expect(Sitepress::Resource.private_method_defined?(:digested_request_filename)).to be true
        expect(Sitepress::Resource.private_method_defined?(:request_filename)).to be true
      end
    end
  end

  describe Sitepress::ResourceIndexer do
    describe "#get_digested" do
      it "returns the resource for a digested path, whatever digest it carries" do
        expect(site.resources.get_digested("/de/foo/hero-0123abcd.webp")).to eq(site.get("/de/foo/hero.webp"))
      end
    end
  end

  describe Sitepress::Site do
    describe "#get_digested" do
      it "is delegated to the resources and returns only the resource" do
        expect(site.get_digested("/de/foo/hero-0123abcd.webp")).to eq(site.get("/de/foo/hero.webp"))
        current = site.get("/de/foo/hero.webp").digested_request_path
        expect(site.get_digested(current)).to eq(site.get("/de/foo/hero.webp"))
      end

      it "resolves text files such as SVG" do
        expect(site.get_digested("/images/icon-0123abcd.svg")).to eq(site.get("/images/icon.svg"))
      end

      it "does not match templates whose engine isn't installed, or files without an extension" do
        expect(site.get_digested("/notes-0123abcd.slim")).to be_nil
        expect(site.get_digested("/LICENSE-0123abcd")).to be_nil
      end

      it "strips only the last digest from filenames that already end in -<hex>" do
        expect(site.get_digested("/logo-deadbeef-0123abcd.png")).to eq(site.get("/logo-deadbeef.png"))
      end

      it "does not match renderable pages whose path looks digested" do
        expect(site.get_digested("/about-0123abcd")).to be_nil
        expect(site.get_digested("/about-0123abcd.html")).to be_nil
      end

      it "is nil for paths without a digest" do
        expect(site.get_digested("/de/foo/hero.webp")).to be_nil
        expect(site.get_digested("/de/foo/hero-xyz.webp")).to be_nil
        expect(site.get_digested("/de/foo/hero-0123ABCD.webp")).to be_nil
      end

      it "only matches the canonical digested path, not aliases of it" do
        expect(site.get_digested("/images/dot-0123abcd.gif")).not_to be_nil
        expect(site.get_digested("/images/dot.gif-0123abcd")).to be_nil
        expect(site.get_digested("/images/./dot-0123abcd.gif")).to be_nil
      end

      it "is nil for digests that are too short or too long, or a missing name" do
        expect(site.get_digested("/de/foo/hero-0123abc.webp")).to be_nil
        expect(site.get_digested("/de/foo/hero-0123abcde.webp")).to be_nil
        expect(site.get_digested("/-0123abcd.png")).to be_nil
      end

      it "is nil when the undigested resource doesn't exist" do
        expect(site.get_digested("/de/foo/missing-0123abcd.webp")).to be_nil
      end
    end

    describe "#reload!" do
      it "recomputes digests after a file changes" do
        before_digest = site.get("/de/foo/hero.webp").digest
        write "de/foo/hero.webp", "new-hero-bytes"
        site.reload!
        after_digest = site.get("/de/foo/hero.webp").digest
        expect(after_digest).not_to eq(before_digest)
        expect(after_digest).to eq(short_digest("new-hero-bytes"))
      end
    end
  end

  describe Sitepress::DigestedPath do
    ["/a/archive.tar.gz", "/.hidden", "/v1.2-beta/x.png", "/LICENSE", "/de/foo/hero.webp"].each do |path|
      it "parses what it builds for #{path}" do
        built = Sitepress::DigestedPath.build(path, "0123abcd")
        expect(Sitepress::DigestedPath.parse(built)).to eq([path, "0123abcd"])
      end
    end
  end
end

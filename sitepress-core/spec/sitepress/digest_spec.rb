require "spec_helper"
require "tmpdir"
require "fileutils"
require "digest"

# Digested request paths give files co-located with pages (images, PDFs,
# fonts, ...) a URL that changes with their content, so they can be cached
# forever. Renderable pages never get one.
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
    write "notes.txt", "<%= secret %>"
    write "logo-deadbeef.png", "logo-bytes"
    write "images/dot.gif", "dot-bytes"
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

  describe Sitepress::Resource do
    describe "#digested_request_filename" do
      it "is the filename with the digest before the extension" do
        expect(site.get("/de/foo/hero.webp").digested_request_filename).to eq("hero-#{short_digest("hero-bytes")}.webp")
      end


      it "is nil for renderable pages" do
        expect(site.get("/about").digested_request_filename).to be_nil
      end
    end

    describe "#digested_request_path" do
      it "inserts the digest before the extension" do
        resource = site.get("/de/foo/hero.webp")
        expect(resource.digested_request_path).to eq("/de/foo/hero-#{short_digest("hero-bytes")}.webp")
      end

      # Directory reads text files and files without an extension as Page
      # sources. They may be templates whose engine isn't installed, so they
      # never get a digested URL (or a digested copy in builds).
      it "is nil for text files, which may be templates without a handler" do
        expect(site.get("/notes.txt").renderable?).to be false
        expect(site.get("/notes.txt").digest).to be_nil
        expect(site.get("/notes.txt").digested_request_path).to be_nil
      end
      
      it "is nil for files without an extension, which are read as pages" do
        expect(site.get("/LICENSE").digest).to be_nil
        expect(site.get("/LICENSE").digested_request_path).to be_nil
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
  end

  describe Sitepress::Site do
    describe "#get_digested" do
      it "resolves a digested path to the resource and the requested digest" do
        resource, digest = site.get_digested("/de/foo/hero-0123abcd.webp")
        expect(resource).to eq(site.get("/de/foo/hero.webp"))
        expect(digest).to eq("0123abcd")
      end

      it "does not match text files or files without an extension" do
        expect(site.get_digested("/LICENSE-0123abcd")).to be_nil
        expect(site.get_digested("/notes-0123abcd.txt")).to be_nil
      end

      it "strips only the last digest from filenames that already end in -<hex>" do
        resource, digest = site.get_digested("/logo-deadbeef-0123abcd.png")
        expect(resource).to eq(site.get("/logo-deadbeef.png"))
        expect(digest).to eq("0123abcd")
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

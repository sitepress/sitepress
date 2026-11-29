require "spec_helper"
require "digest"
require "fileutils"

# Files co-located with pages can be requested at a digested URL such as
# `/images/dot-3f9a1c2b.gif`. A matching digest is cached forever; a stale
# digest redirects to the current one, so HTML a CDN still serves with an
# old digest keeps its images working.
describe "digested resource URLs", type: :request do
  let(:file) { Rails.root.join("app/content/pages/images/dot.gif") }
  let(:digest) { Digest::SHA256.file(file).hexdigest[0, 8] }
  let(:digested_path) { "/images/dot-#{digest}.gif" }

  # spec_helper resets Sitepress.configuration after every example, and
  # SecondaryController looks its site up when it first loads. Re-register
  # the secondary site, like multi_site_integration_spec.rb does.
  before do
    secondary_path = Rails.root.join("app/content/secondary").to_s
    unless Sitepress.sites.any? { |s| s.root_path.to_s == secondary_path }
      Sitepress.sites << Sitepress::Site.new(root_path: secondary_path)
    end
  end

  it "serves a matching digest with a cache-forever header" do
    get digested_path
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("image/gif")
    expect(response.body.b).to eq(File.binread(file))
    cache_control = response.headers["Cache-Control"].split(", ")
    expect(cache_control).to contain_exactly("public", "max-age=31536000", "immutable")
  end

  # CachedController (dummy app, mounted at /cached) sets a one-hour
  # Cache-Control before Sitepress runs. A matching digest still gets the
  # long one: its URL changes with the content, so it never serves stale
  # bytes, and the app's shorter window must not win there.
  it "sends the immutable header for a matching digest even if the app set its own Cache-Control" do
    get "/cached#{digested_path}"
    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("max-age=31536000, public, immutable")
  end

  it "redirects a stale digest to the current digested URL" do
    get "/images/dot-0123abcd.gif"
    expect(response).to have_http_status(:found)
    expect([nil, "www.example.com"]).to include(URI(response.location).host)
    expect(URI(response.location).path).to eq(digested_path)
  end

  it "serves a file that is really named like a digested path as is" do
    get "/images/pair-0123abcd.gif"
    expect(response).to have_http_status(:ok)
    expect(response.body.b).to eq(File.binread(Rails.root.join("app/content/pages/images/pair-0123abcd.gif")))
    expect(response.body.b).not_to eq(File.binread(Rails.root.join("app/content/pages/images/pair.gif")))
  end

  # Text files and files without an extension are Page sources. One that
  # isn't renderable may be a template whose engine isn't installed (here
  # `.md`: the dummy app has no Markdown handler), so it must never get a
  # digested URL.
  %w[images/notes.md images/NOTICE].each do |file|
    it "gives #{file} no digested URL" do
      digest = Digest::SHA256.file(Rails.root.join("app/content/pages", file)).hexdigest[0, 8]
      digested = Sitepress::DigestedPath.build("/#{file}", digest)
      expect(Sitepress.site.get("/#{file}").digested_request_path).to be_nil
      begin
        get digested
        expect(response).to have_http_status(:not_found)
      rescue ActionController::RoutingError
        # Not routed, as expected.
      end
    end
  end

  it "keeps serving the undigested URL with revalidation headers" do
    get "/images/dot.gif"
    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("max-age=0, public, must-revalidate")
    expect(response.headers["ETag"]).to be_present
  end

  it "does not treat a renderable page as digested" do
    constraint = Sitepress::RouteConstraint.new(site: Sitepress.site)
    request = ->(path) { ActionDispatch::Request.new(Rack::MockRequest.env_for(path)) }
    expect(constraint.matches?(request.call("/hi-0123abcd"))).to be(false)
    expect(constraint.matches?(request.call(digested_path))).to be(true)
  end

  it "keeps the mount path when redirecting a stale digest of a registered site" do
    badge = Rails.root.join("app/content/secondary/pages/images/badge.gif")
    badge_digest = Digest::SHA256.file(badge).hexdigest[0, 8]
    get "/secondary/images/badge-0123abcd.gif"
    expect(response).to have_http_status(:found)
    expect([nil, "www.example.com"]).to include(URI(response.location).host)
    expect(URI(response.location).path).to eq("/secondary/images/badge-#{badge_digest}.gif")
  end

  describe "with site reloading, as in development" do
    let(:scratch) { Rails.root.join("app/content/pages/images/scratch.gif") }

    before do
      Sitepress.configuration.cache_resources = false
      File.binwrite(scratch, File.binread(file))
    end

    after { FileUtils.rm_f(scratch) }

    it "redirects the old digest to the new one after the file changes" do
      old_digest = Digest::SHA256.file(scratch).hexdigest[0, 8]
      get "/images/scratch-#{old_digest}.gif"
      expect(response).to have_http_status(:ok)

      File.binwrite(scratch, File.binread(file) + "changed")
      new_digest = Digest::SHA256.file(scratch).hexdigest[0, 8]

      get "/images/scratch-#{old_digest}.gif"
      expect(response).to have_http_status(:found)
      expect(URI(response.location).path).to eq("/images/scratch-#{new_digest}.gif")
    end
  end

  it "serves SVG files at their digested URL" do
    svg = Rails.root.join("app/content/pages/images/icon.svg")
    get "/images/icon-#{Digest::SHA256.file(svg).hexdigest[0, 8]}.svg"
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("image/svg+xml")
    expect(response.headers["Cache-Control"]).to eq("max-age=31536000, public, immutable")
  end

  describe "linking from a page" do
    # Pages reach the digested URL through the objects they already have:
    # `current_page.node.get(...)` for files next to the page and
    # `site.get(...)` for any file in the site.
    it "renders digested URLs from a page that isn't an index page, nil-safe for missing files" do
      svg = Rails.root.join("app/content/pages/images/icon.svg")
      get "/images/gallery"
      expect(response).to have_http_status(:ok)
      body = Nokogiri::HTML(response.body)
      expect(body.at_css("#any-page")["src"]).to eq(digested_path)
      expect(body.at_css("#sibling")["src"]).to eq(digested_path)
      expect(body.at_css("#svg")["src"]).to eq("/images/icon-#{Digest::SHA256.file(svg).hexdigest[0, 8]}.svg")
      expect(body.at_css("#missing")["src"]).to eq("/images/missing.gif")
      expect(body.at_css("#image-tag")["src"]).to eq(digested_path)
    end

    it "renders digested URLs via current_page and site, also inside image_tag" do
      get "/images"
      expect(response).to have_http_status(:ok)
      body = Nokogiri::HTML(response.body)
      expect(body.at_css("#relative")["src"]).to eq(digested_path)
      expect(body.at_css("#absolute")["src"]).to eq(digested_path)
      expect(body.at_css("#image-tag")["src"]).to eq(digested_path)
    end
  end
end

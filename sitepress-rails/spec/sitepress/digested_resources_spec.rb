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

  it "redirects a stale digest to the current digested URL" do
    get "/images/dot-0123abcd.gif"
    expect(response).to have_http_status(:found)
    expect(URI(response.location).path).to eq(digested_path)
  end

  it "keeps serving the undigested URL with revalidation headers" do
    get "/images/dot.gif"
    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("max-age=0, public, must-revalidate")
    expect(response.headers["ETag"]).to be_present
  end

  it "does not treat a renderable page as digested" do
    # Depending on the Rails version an unmatched route raises or 404s,
    # like in multi_site_integration_spec.rb.
    begin
      get "/hi-0123abcd"
      expect(response).to have_http_status(:not_found)
    rescue ActionController::RoutingError
      # Not routed, as expected.
    end
  end

  it "keeps the mount path when redirecting a stale digest of a registered site" do
    badge = Rails.root.join("app/content/secondary/pages/images/badge.gif")
    badge_digest = Digest::SHA256.file(badge).hexdigest[0, 8]
    get "/secondary/images/badge-0123abcd.gif"
    expect(response).to have_http_status(:found)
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

  describe "sitepress_asset_path" do
    # A controller instance with a request, as during a page render.
    def site_controller(path = "/hi")
      Sitepress::SiteController.new.tap do |controller|
        controller.set_request! ActionDispatch::Request.new(Rack::MockRequest.env_for(path))
      end
    end

    it "resolves relative and absolute paths to digested URLs under the site's mount, also inside image_tag" do
      badge = Rails.root.join("app/content/secondary/pages/images/badge.gif")
      badge_path = "/secondary/images/badge-#{Digest::SHA256.file(badge).hexdigest[0, 8]}.gif"

      get "/secondary/images/gallery"
      expect(response).to have_http_status(:ok)
      body = Nokogiri::HTML(response.body)
      expect(body.at_css("#relative")["src"]).to eq(badge_path)
      expect(body.at_css("#absolute")["src"]).to eq(badge_path)
      expect(body.at_css("#image-tag")["src"]).to eq(badge_path)
      expect(body.at_css("#page")["href"]).to eq("/secondary/welcome")
    end

    it "accepts a resource" do
      resource = Sitepress.site.get("/images/dot.gif")
      expect(site_controller.send(:sitepress_asset_path, resource)).to eq(digested_path)
    end

    it "returns the plain path for renderable pages" do
      expect(site_controller.send(:sitepress_asset_path, "/hi")).to eq("/hi")
    end

    it "raises for a path that isn't in the site" do
      expect { site_controller.send(:sitepress_asset_path, "/images/missing.gif") }
        .to raise_exception(Sitepress::ResourceNotFound)
    end

    it "raises for a relative path outside a page" do
      expect { site_controller.send(:sitepress_asset_path, "dot.gif") }
        .to raise_exception(ArgumentError)
    end
  end
end

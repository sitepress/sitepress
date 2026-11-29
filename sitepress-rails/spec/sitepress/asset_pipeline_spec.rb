require "spec_helper"

# Sitepress registers each site's `assets/` subdirectories (stylesheets,
# images, javascripts, ...) with the host app's asset pipeline. The dummy
# app runs Propshaft, the Rails 8 default, so these specs cover the
# "Propshaft works out of the box" path end to end:
#
#   - the default site (app/content) registers through `app.paths["app/assets"]`,
#   - registered sites (`Sitepress.sites << ...`, here app/content/secondary)
#     register late through `config.assets.paths`.
#
# Both must resolve under the same logical names, so `stylesheet_link_tag
# "secondary"` works the same way `stylesheet_link_tag "site"` does.
describe "asset pipeline integration", type: :request do
  let(:load_path) { Rails.application.assets.load_path }
  let(:helpers) { ActionController::Base.helpers }

  it "runs the dummy app on Propshaft" do
    expect(Rails.application.assets).to be_a(Propshaft::Assembly)
  end

  describe "default site assets" do
    it "resolves by logical name, without the subdirectory" do
      expect(load_path.find("site.css")).to be_present
    end

    it "is served at its digested URL" do
      get helpers.asset_path("site.css")
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Default Sitepress site stylesheet")
    end
  end

  describe "registered site assets" do
    it "resolves by logical name, like the default site" do
      expect(load_path.find("secondary.css")).to be_present
    end

    it "does not leak the assets subdirectory into the logical name" do
      expect(load_path.find("stylesheets/secondary.css")).to be_nil
    end

    it "is served at its digested URL" do
      get helpers.asset_path("secondary.css")
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Registered secondary site stylesheet")
    end
  end
end

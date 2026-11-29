require "spec_helper"
require "digest"

# Apps filter what Sitepress serves by overriding the controller's `get`
# finder. Digested URLs must go through that finder too, or a hidden file
# would become reachable at its digested URL.
describe "digested URLs in a controller that hides files in #get", type: :controller do
  controller(Sitepress::SiteController) do
    private

    def get(path)
      raise Sitepress::ResourceNotFound, "Hidden: #{path}" if path.start_with?("/images/dot")
      super
    end
  end

  before { routes.draw { get "*resource_path" => "sitepress/site#show", format: false } }

  def digest_of(file)
    Digest::SHA256.file(Rails.root.join("app/content/pages", file)).hexdigest[0, 8]
  end

  def show(resource_path)
    get :show, params: { resource_path: resource_path }
  end

  it "hides the plain URL" do
    expect { show "images/dot.gif" }.to raise_exception(ActionController::RoutingError)
  end

  it "hides the current digested URL" do
    expect { show "images/dot-#{digest_of("images/dot.gif")}.gif" }.to raise_exception(ActionController::RoutingError)
  end

  it "hides a stale digested URL instead of redirecting to the current one" do
    expect { show "images/dot-0123abcd.gif" }.to raise_exception(ActionController::RoutingError)
  end

  it "still serves files it doesn't hide at their digested URL" do
    show "images/pair-#{digest_of("images/pair.gif")}.gif"
    expect(response).to have_http_status(:ok)
  end
end

# An app may set its own Cache-Control, e.g. a short window for its pages.
# A matching digest still gets the long one: its URL changes with the
# content, so it can never serve stale bytes.
describe "digested URLs in a controller that sets its own Cache-Control", type: :controller do
  controller(Sitepress::SiteController) do
    before_action { response.headers["Cache-Control"] = "max-age=60, public" }
  end

  before { routes.draw { get "*resource_path" => "sitepress/site#show", format: false } }

  it "sends the immutable header for a matching digest" do
    digest = Digest::SHA256.file(Rails.root.join("app/content/pages/images/dot.gif")).hexdigest[0, 8]
    get :show, params: { resource_path: "images/dot-#{digest}.gif" }
    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("max-age=31536000, public, immutable")
  end
end

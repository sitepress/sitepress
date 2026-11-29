Rails.application.routes.draw do
  get "/baseline/render", to: "baseline#show"

  scope "secondary" do
    sitepress_pages controller: "secondary", as: :secondary_page
  end

  scope "cached" do
    sitepress_pages controller: "cached", as: :cached_page
  end

  sitepress_pages
end

# Serves the default site with its own Cache-Control, set before Sitepress
# runs. See spec/sitepress/binary_resource_caching_spec.rb.
class CachedController < Sitepress::SiteController
  before_action { expires_in 1.hour, public: true }
end

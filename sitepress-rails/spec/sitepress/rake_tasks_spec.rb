require "spec_helper"
require "rake"

# The README documents `rake sitepress:compile` and friends for host Rails
# apps. Those tasks have to be loaded by the engine; the dummy app's
# Rakefile only calls `Rails.application.load_tasks`, like any Rails app.
describe "Sitepress rake tasks" do
  before(:all) do
    Rails.application.load_tasks unless Rake::Task.task_defined?("sitepress:compile")
  end

  %w[sitepress:compile sitepress:sites sitepress:sites:compile].each do |task_name|
    it "defines #{task_name} in the host app" do
      expect(Rake::Task.task_defined?(task_name)).to be true
    end
  end
end

require "spec_helper"
require "rake"
require "tmpdir"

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

  describe "sitepress:compile" do
    let(:task) { Rake::Task["sitepress:compile"] }

    around do |example|
      Dir.mktmpdir do |dir|
        @output_path = dir
        original = ENV["OUTPUT_PATH"]
        ENV["OUTPUT_PATH"] = dir
        example.run
      ensure
        ENV["OUTPUT_PATH"] = original
      end
    end

    after { task.reenable }

    it "builds the site and prints the summary" do
      expect { task.invoke }.to output(/Compilation Summary\n  Sites:      1\n/).to_stdout
      expect(Dir.glob(File.join(@output_path, "**", "*.html"))).not_to be_empty
    end
  end
end

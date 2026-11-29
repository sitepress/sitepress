require "spec_helper"

# Files co-located with pages that have no template handler (images, PDFs,
# fonts, ...) are served by SitePages#send_binary_resource. Their URLs don't
# change when the file does, so they can't be cached forever, but clients
# and CDNs should be able to revalidate them cheaply with a conditional GET
# instead of re-downloading the whole file every time.
describe "serving non-renderable resources", type: :request do
  let(:path) { "/images/dot.gif" }
  let(:file) { Rails.root.join("app/content/pages/images/dot.gif") }

  it "sends the file inline with its mime type" do
    get path
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("image/gif")
    expect(response.body.b).to eq(File.binread(file))
  end

  it "sends validators for conditional GETs" do
    get path
    expect(response.headers["ETag"]).to be_present
    expect(response.headers["Last-Modified"]).to eq(File.mtime(file).httpdate)
  end

  it "marks the response public so shared caches and CDNs may store and revalidate it" do
    get path
    expect(response.headers["Cache-Control"]).to eq("max-age=0, public, must-revalidate")
  end

  it "answers 304 Not Modified to a matching If-None-Match" do
    get path
    get path, headers: { "If-None-Match" => response.headers["ETag"] }
    expect(response).to have_http_status(:not_modified)
    expect(response.body).to be_empty
  end

  it "answers 304 Not Modified to a current If-Modified-Since" do
    get path, headers: { "If-Modified-Since" => File.mtime(file).httpdate }
    expect(response).to have_http_status(:not_modified)
  end

  it "sends the file again when the ETag doesn't match" do
    get path, headers: { "If-None-Match" => '"stale"' }
    expect(response).to have_http_status(:ok)
  end

  it "sends the file again when If-Modified-Since is older than the file" do
    get path, headers: { "If-Modified-Since" => (File.mtime(file) - 86_400).httpdate }
    expect(response).to have_http_status(:ok)
  end

  it "changes the ETag when the file changes" do
    get path
    etag = response.headers["ETag"]
    atime, mtime = File.atime(file), File.mtime(file)
    begin
      File.utime(atime, mtime + 60, file)
      get path
      expect(response.headers["ETag"]).not_to eq(etag)
    ensure
      File.utime(atime, mtime, file)
    end
  end

  it "keeps the ETag when the same file is served from another directory" do
    get path
    etag = response.headers["ETag"]
    Dir.mktmpdir do |dir|
      copy = Pathname(dir).join(file.basename)
      FileUtils.cp(file, copy, preserve: true)
      allow_any_instance_of(Sitepress::Static).to receive(:path).and_return(copy)
      get path
    end
    expect(response.headers["ETag"]).to eq(etag)
  end

  context "when the app already set Cache-Control" do
    # CachedController sets `expires_in 1.hour, public: true` in a before_action.
    let(:path) { "/cached/images/dot.gif" }

    it "keeps the app's Cache-Control" do
      get path
      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to eq("max-age=3600, public")
    end

    it "still answers 304 Not Modified to a matching If-None-Match" do
      get path
      get path, headers: { "If-None-Match" => response.headers["ETag"] }
      expect(response).to have_http_status(:not_modified)
    end
  end
end

require "spec_helper"
require "tempfile"
require "zlib"

RSpec.describe Sitepress::ImageMetadata do
  let(:fixtures) { File.expand_path("../fixtures/images", __dir__) }
  let(:yaml) do
    { "alt" => "A lake at dusk", "caption" => "Lexington Reservoir", "ridge" => 0.32, "width" => 9999 }
  end

  it "reads YAML from a JPEG comment" do
    expect(described_class.read("#{fixtures}/yaml.jpg")).to eq(yaml)
  end

  it "reads YAML from a PNG text chunk that comes after the image data" do
    expect(described_class.read("#{fixtures}/yaml.png")).to eq(yaml)
  end

  it "ignores a comment that isn't a YAML mapping" do
    expect(described_class.read("#{fixtures}/plain.jpg")).to eq({})
  end

  it "returns an empty hash when there's no comment" do
    expect(described_class.read("#{fixtures}/none.jpg")).to eq({})
  end

  it "returns an empty hash for a missing file" do
    expect(described_class.read("#{fixtures}/missing.jpg")).to eq({})
  end

  it "returns an empty hash for a file that isn't an image" do
    Tempfile.create(["notes", ".jpg"]) do |file|
      file.write("alt: not really a jpeg")
      file.flush
      expect(described_class.read(file.path)).to eq({})
    end
  end

  it "returns an empty hash for YAML it can't parse" do
    Tempfile.create(["broken", ".png"]) do |file|
      file.binmode
      file.write(png_with_chunk("tEXt", "Comment\x00alt: [unclosed".b))
      file.flush
      expect(described_class.read(file.path)).to eq({})
    end
  end

  it "reads a compressed PNG iTXt chunk" do
    text = Zlib::Deflate.deflate("alt: Über den Wolken")
    Tempfile.create(["itxt", ".png"]) do |file|
      file.binmode
      file.write(png_with_chunk("iTXt", "Comment\x00\x01\x00de\x00\x00".b + text))
      file.flush
      expect(described_class.read(file.path)).to eq({ "alt" => "Über den Wolken" })
    end
  end

  # A 1x1 PNG with an extra chunk before IEND.
  def png_with_chunk(type, data)
    chunk = ->(t, d) { [d.bytesize].pack("N") + t.b + d + [Zlib.crc32(t.b + d)].pack("N") }
    "\x89PNG\r\n\x1A\n".b +
      chunk.("IHDR", [1, 1, 8, 2, 0, 0, 0].pack("NNCCCCC")) +
      chunk.(type, data) +
      chunk.("IEND", "".b)
  end
end

RSpec.describe Sitepress::Image do
  let(:fixtures) { File.expand_path("../fixtures/images", __dir__) }

  it "includes embedded metadata in #data" do
    image = described_class.new(path: "#{fixtures}/yaml.jpg")
    expect(image.data["alt"]).to eq("A lake at dusk")
    expect(image.data["ridge"]).to eq(0.32)
  end

  it "keeps the measured dimensions over embedded ones" do
    image = described_class.new(path: "#{fixtures}/yaml.jpg")
    expect(image.data["width"]).to eq(4)
    expect(image.data["height"]).to eq(3)
  end

  it "has only dimensions when there's no embedded metadata" do
    image = described_class.new(path: "#{fixtures}/plain.jpg")
    expect(image.data.keys).to contain_exactly("width", "height")
  end
end

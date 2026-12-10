require 'frameit/image'

describe Frameit::Image do
  it "creates an image from what the block writes, without running ImageMagick to check it" do
    expect_any_instance_of(MiniMagick::Shell).not_to receive(:run)

    image = described_class.create(".png") { |file| file.write("pixels") }
    expect(image).to be_a(described_class)
    expect(File.read(image.path)).to eq("pixels")
  end

  it "reads a PNG's size from its header, without running ImageMagick" do
    path = './frameit/spec/fixtures/editor/apostrophes.png'
    expect_any_instance_of(MiniMagick::Shell).not_to receive(:run)

    image = described_class.new(path)
    expect([image.width, image.height]).to eq(FastImage.size(path))
  end

  it "reads a MIFF's size from its header, without running ImageMagick" do
    expect_any_instance_of(MiniMagick::Shell).not_to receive(:run)
    Tempfile.create(["framed", ".miff"]) do |file|
      file.write("id=ImageMagick  version=1.0\nclass=DirectClass  colors=0\ncolumns=1309  rows=2655  depth=8\n\f\n:\x1A")
      file.write("\x00\xFF columns=1 rows=1".b) # pixels, which may contain anything
      file.flush

      image = described_class.new(file.path)
      expect([image.width, image.height]).to eq([1309, 2655])
    end
  end

  it "reads a MIFF's colorspace from its header, without running ImageMagick" do
    expect_any_instance_of(MiniMagick::Shell).not_to receive(:run)
    Tempfile.create(["framed", ".miff"]) do |file|
      file.write("id=ImageMagick  version=1.0\ncolumns=1309  rows=2655  depth=8\ncolorspace=sRGB\n\f\n:\x1A")
      file.flush

      expect(described_class.new(file.path)["%[colorspace]"]).to eq("sRGB")
    end
  end

  it "asks ImageMagick for the size of other images, as FastImage turns a JPEG by its orientation" do
    allow_any_instance_of(MiniMagick::Image).to receive(:width).and_return(640)
    allow_any_instance_of(MiniMagick::Image).to receive(:height).and_return(480)
    expect(FastImage).not_to receive(:size)

    image = described_class.new('./frameit/spec/fixtures/background.jpg')
    expect([image.width, image.height]).to eq([640, 480])
  end
end

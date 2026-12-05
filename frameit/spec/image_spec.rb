require 'frameit/image'

describe Frameit::Image do
  it "reads a PNG's size from its header, without running ImageMagick" do
    path = './frameit/spec/fixtures/editor/apostrophes.png'
    expect_any_instance_of(MiniMagick::Shell).not_to receive(:run)

    image = described_class.new(path)
    expect([image.width, image.height]).to eq(FastImage.size(path))
  end

  it "asks ImageMagick for the size of other images, as FastImage turns a JPEG by its orientation" do
    allow_any_instance_of(MiniMagick::Image).to receive(:width).and_return(640)
    allow_any_instance_of(MiniMagick::Image).to receive(:height).and_return(480)
    expect(FastImage).not_to receive(:size)

    image = described_class.new('./frameit/spec/fixtures/background.jpg')
    expect([image.width, image.height]).to eq([640, 480])
  end
end

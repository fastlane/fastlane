require 'frameit/canvas'

describe Frameit::Canvas do
  let(:background) { double("background", path: "background.jpg") }
  let(:title) { double("title", path: "title.png") }
  let(:device) { double("device", path: "device.png") }
  let(:commands) { [] }

  before do
    allow_any_instance_of(MiniMagick::Tool::Convert).to receive(:call) { |tool| commands << tool.args.dup && '' }
  end

  it "composites the layers in order onto the background in one command" do
    canvas = described_class.new(background, width: 1170, height: 2532, operations: ["-resize", "1170x2532^"])
    canvas.composite(title, "png") { |c| c.compose("Over").geometry("+85+107") }
    canvas.composite(device, "png") { |c| c.colorspace("sRGB").compose("Over").geometry("+85+287") }
    image = canvas.render

    expect(commands.count).to eq(1)
    expect(commands.first).to eq([
                                   "background.jpg", "-resize", "1170x2532^",
                                   "(", "title.png", ")", "-compose", "Over", "-geometry", "+85+107", "-composite",
                                   "(", "device.png", ")", "-colorspace", "sRGB", "-compose", "Over", "-geometry", "+85+287", "-composite",
                                   "+set", "date:create", "+set", "date:modify", "+set", "date:timestamp",
                                   "-define", "png:exclude-chunks=date,time", image.path
                                 ])
  end

  it "reads the background's size only when asked, as ImageMagick may not be needed" do
    allow(background).to receive_messages(width: 1600, height: 3000)
    canvas = described_class.new(background)
    canvas.composite(title)
    expect(background).not_to have_received(:width)

    expect([canvas.width, canvas.height]).to eq([1600, 3000])
  end

  it "keeps the size it was given until it's rendered" do
    canvas = described_class.new(background, width: 1170, height: 2532)
    expect(canvas.composite(title)).to be(canvas)
    expect([canvas.width, canvas.height]).to eq([1170, 2532])
    expect(commands).to be_empty
  end
end

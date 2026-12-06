require 'frameit/editor'

describe Frameit::Editor do
  describe "screen masks" do
    let(:source) { './frameit/spec/fixtures/editor/apostrophes.png' }
    let(:template) { 'duo-frame.png' }
    let(:mask_path) { File.join('device_frames', 'mask.png') }
    let(:image) { double("screenshot image", path: source, width: 1398, height: 2034) }
    let(:frame) { double("frame", path: template) }
    let(:offset) { { "offset" => "+88+80", "width" => 1398, "mask" => "mask.png" } }
    let(:screenshot) { Frameit::Screenshot.new(source, nil, { "force_device_type" => "iphone-duo-outer" }, Frameit::Platform::IOS) }
    let(:commands) { [] }

    before do
      Frameit::Editor.clear_reusable_images
      allow(MiniMagick::Image).to receive(:open).with(source).and_return(image)
      allow(MiniMagick::Image).to receive(:open).with(template).and_return(frame)
      allow(Frameit::TemplateFinder).to receive(:get_template).and_return(template)
      allow(Frameit::FrameDownloader).to receive(:templates_path).and_return('device_frames')
      allow(Frameit::Offsets).to receive(:image_offset).and_return(offset)
      allow(File).to receive(:file?).and_call_original
      allow(File).to receive(:file?).with(mask_path).and_return(true)
      allow_any_instance_of(MiniMagick::Tool::Convert).to receive(:call) { |tool| commands << tool.args.dup && '' }
      allow_any_instance_of(MiniMagick::Image).to receive(:format)
      allow_any_instance_of(MiniMagick::Image).to receive(:write)
    end

    # The one command that puts the screenshot into the frame
    def frame_command
      frame_commands = commands.select { |args| args.include?("DstOver") }
      expect(frame_commands.count).to eq(1)
      frame_commands.first
    end

    def expect_in_order(args, *parts)
      positions = parts.map { |part| args.each_cons(part.length).find_index(part) }
      expect(positions).to all(be_an(Integer)), "expected #{parts} in #{args}"
      expect(positions).to eq(positions.sort)
    end

    it "resizes and applies the screen mask before placing the screenshot behind the bezel" do
      expect(MiniMagick::Image).not_to receive(:open).with(template) # the frame is read where it is
      described_class.new(screenshot, {}).frame!

      expect_in_order(frame_command,
                      [template],
                      ["(", source],
                      ["(", mask_path, "-resize", "1398x2034!", ")", "-compose", "CopyOpacity", "-composite", ")"],
                      ["-compose", "DstOver", "-geometry", "+88+80", "-composite"])
    end

    it "normalizes landscape orientation before applying the portrait screen mask" do
      allow(image).to receive_messages(width: 2034, height: 1398)
      allow(screenshot).to receive(:landscape_right?).and_return(true)
      described_class.new(screenshot, {}).frame!

      expect_in_order(frame_command,
                      [template, "-rotate", "90", "-rotate", "-90"],
                      ["(", source, "-rotate", "-90"],
                      ["(", mask_path, "-resize", "1398x2034!", ")", "-compose", "CopyOpacity", "-composite", ")"],
                      ["-compose", "DstOver", "-geometry", "+88+80", "-composite", "-rotate", "90"])
    end

    it "keeps the existing composition unchanged when no screen mask is configured" do
      offset.delete('mask')
      described_class.new(screenshot, {}).frame!

      expect(frame_command).not_to include(mask_path, "CopyOpacity")
      expect_in_order(frame_command, [template, "(", source, ")", "-compose", "DstOver", "-geometry", "+88+80", "-composite"])
    end

    it "rounds the screenshot's corners on an iPhone 14, with a mask drawn once per screenshot size" do
      offset.delete('mask')
      iphone = Frameit::Screenshot.new(source, nil, { "force_device_type" => "iphone-14" }, Frameit::Platform::IOS)
      2.times { described_class.new(iphone, {}).frame! }

      width = image.width
      height = image.height
      mask_commands = commands.select { |args| args.include?("canvas:none") }
      expect(mask_commands.count).to eq(1)
      expect(mask_commands.first).to match(["-size", "#{width}x#{height}", "canvas:none", "-draw", "roundrectangle 0,0,#{width},#{height},100,100", end_with(".miff")])

      frame_commands = commands.select { |args| args.include?("DstOver") }
      expect(frame_commands.count).to eq(2)
      expect_in_order(frame_commands.last,
                      ["(", source],
                      ["(", mask_commands.first.last, ")", "-alpha", "on", "-channel", "A", "-compose", "DstIn", "-composite", "+channel", ")"],
                      ["-compose", "DstOver", "-geometry", "+88+80", "-composite"])
    end

    it "rounds a landscape iPhone 14 screenshot with a mask of its size once turned to portrait" do
      offset.delete('mask')
      iphone = Frameit::Screenshot.new(source, nil, { "force_device_type" => "iphone-14" }, Frameit::Platform::IOS)
      allow(iphone).to receive(:landscape_right?).and_return(true)
      allow(image).to receive_messages(width: 2532, height: 1170)
      described_class.new(iphone, {}).frame!

      mask_commands = commands.select { |args| args.include?("canvas:none") }
      expect(mask_commands.count).to eq(1)
      expect(mask_commands.first).to match(["-size", "1170x2532", "canvas:none", "-draw", "roundrectangle 0,0,1170,2532,100,100", end_with(".miff")])
      expect_in_order(frame_command, ["(", source, "-rotate", "-90"], ["(", mask_commands.first.last, ")"])
    end

    it "reports a missing mask before compositing the screenshot" do
      allow(File).to receive(:file?).with(mask_path).and_return(false)

      expect { described_class.new(screenshot, {}).frame! }.to raise_error(FastlaneCore::Interface::FastlaneError, "Could not find screen mask '#{mask_path}'")
      expect(commands).to be_empty
    end
  end
end

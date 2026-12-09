require 'frameit/convert'

describe Frameit::Convert do
  let(:deprecation) { %(WARNING: The convert command is deprecated in IMv7, use "magick" instead of "convert" or "magick convert"\n\n) }

  def stub_shell(stdout: "", stderr: "")
    allow_any_instance_of(MiniMagick::Shell).to receive(:execute).and_return([stdout, stderr, 0])
  end

  # `magick` takes the backslash out of "text 0,0 'Don\'t'" before it's drawn, which ends the text at that apostrophe
  it "runs `magick convert` with ImageMagick 7, not `magick`" do
    allow(MiniMagick).to receive(:imagemagick7?).and_return(true)
    expect(described_class.new.command).to eq(["magick", "convert"])
  end

  it "runs `convert` with ImageMagick 6" do
    allow(MiniMagick).to receive(:imagemagick7?).and_return(false)
    expect(described_class.new.command).to eq(["convert"])
  end

  it "runs the command when given a block, and returns what it printed" do
    stub_shell(stdout: "750x1334\n")
    expect(described_class.new { |c| c << "screenshot.png" }).to eq("750x1334")
  end

  it "doesn't print ImageMagick 7's warning that `convert` is deprecated" do
    stub_shell(stderr: deprecation)
    expect { described_class.new { |c| c << "screenshot.png" } }.not_to output.to_stderr
  end

  it "prints the other warnings" do
    stub_shell(stderr: "#{deprecation}convert: profile 'icc': 'RGB ': RGB color space not permitted on grayscale PNG\n")
    expect { described_class.new { |c| c << "screenshot.png" } }.to output("convert: profile 'icc': 'RGB ': RGB color space not permitted on grayscale PNG\n").to_stderr
  end
end

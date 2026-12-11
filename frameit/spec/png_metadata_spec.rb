require 'frameit/canvas'
require 'frameit/editor'

# Runs ImageMagick, as the date and time chunks depend on its version: ImageMagick 6 wrote them despite the arguments.
# Without ImageMagick it is skipped, or fails when FRAMEIT_REQUIRE_IMAGEMAGICK is set, as on the CI jobs that install it.
describe "Frameit's PNG files" do
  let(:source) { './frameit/spec/fixtures/editor/apostrophes.png' }

  before do
    next if FastlaneCore::CommandExecutor.which("magick") || FastlaneCore::CommandExecutor.which("identify")
    raise "FRAMEIT_REQUIRE_IMAGEMAGICK is set, but ImageMagick is not installed" unless ENV["FRAMEIT_REQUIRE_IMAGEMAGICK"].to_s.empty?
    skip("needs ImageMagick")
  end

  # The type of each chunk of a PNG file
  def chunk_types(path)
    data = File.binread(path)
    offset = 8 # the PNG signature
    types = []
    while offset < data.bytesize
      length, type = data.byteslice(offset, 8).unpack("Na4")
      types << type
      offset += 12 + length # length and type, the data, its CRC
    end
    types
  end

  def metadata_chunks(path)
    chunk_types(path) & %w[tIME tEXt zTXt iTXt]
  end

  it "has no date, time or text chunks when composed on a background" do
    canvas = Frameit::Canvas.new(Frameit::Image.open(source))
    canvas.composite(Frameit::Image.open(source)) { |c| c.compose("Over").geometry("+10+10") }

    expect(metadata_chunks(canvas.render.path)).to eq([])
  end

  it "has no date, time or text chunks when only framed" do
    Dir.mktmpdir do |dir|
      output_path = File.join(dir, "framed.png")
      editor = Frameit::Editor.new(double("screenshot", output_path: output_path), {})
      editor.image = Frameit::Image.open(source)
      editor.send(:store_result)

      expect(metadata_chunks(output_path)).to eq([])
    end
  end
end

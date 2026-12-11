require 'screengrab/reports_generator'
require 'tmpdir'

describe Screengrab::ReportsGenerator do
  describe "#generate" do
    # Windows does not allow quotes in file names, so such screenshots cannot exist there
    unless FastlaneCore::Helper.windows?
      around do |example|
        Dir.mktmpdir do |dir|
          @dir = dir
          example.run
        end
      end

      before do
        folder = File.join(@dir, "en-US", "images", "phoneScreenshots")
        FileUtils.mkdir_p(folder)
        # Screenshot names are file names, so they can contain quotes
        File.write(File.join(folder, %(x" onerror="window.pwned=1" data-x=".png)), "")
        allow(Screengrab).to receive(:config).and_return({ output_directory: @dir, skip_open_summary: true })
      end

      it "escapes screenshot names in the generated HTML" do
        described_class.new.generate
        html = File.read(File.join(@dir, "screenshots.html"))

        expect(html).not_to include(%(" onerror="))
        expect(html).to include("x&quot; onerror=&quot;window.pwned=1&quot;")
      end

      it "opens the summary with its path as one argument" do
        dir = File.join(@dir, "Kaldi's Kafe")
        FileUtils.mkdir_p(dir)
        allow(Screengrab).to receive(:config).and_return({ output_directory: dir, skip_open_summary: false })
        generator = described_class.new

        expect(generator).to receive(:system).with("open", File.join(dir, "screenshots.html"))
        generator.generate
      end
    end
  end

  describe "framed screenshots" do
    around do |example|
      Dir.mktmpdir do |dir|
        @dir = dir
        example.run
      end
    end

    before do
      FileUtils.mkdir_p(File.join(@dir, "en-US", "images", "phoneScreenshots"))
      allow(Screengrab).to receive(:config).and_return({ output_directory: @dir, skip_open_summary: true })
    end

    def generate(*names)
      names.each { |name| File.write(File.join(@dir, "en-US", "images", "phoneScreenshots", name), "") }
      described_class.new.generate
      File.read(File.join(@dir, "screenshots.html"))
    end

    it "lets the page switch to the framed screenshot when frameit wrote one" do
      html = generate("01Main.png", "01Main_framed.png", "02Detail.png")

      expect(html).to include(%(id="framedToggle"))
      expect(html).to include(%(data-original="./en-US/images/phoneScreenshots/01Main.png" data-framed="./en-US/images/phoneScreenshots/01Main_framed.png"))
      expect(html).not_to include(%(data-original="./en-US/images/phoneScreenshots/02Detail.png"))
    end

    it "has no toggle without framed screenshots" do
      html = generate("01Main.png")

      expect(html).not_to include(%(id="framedToggle"))
      expect(html).not_to include("data-framed=")
    end
  end

  describe "image viewer" do
    # The viewer runs in the browser and cannot be exercised here: this only guards against
    # file names going back into innerHTML (CodeQL js/xss-through-dom)
    it "does not render file names as HTML" do
      template = File.read(File.join(Screengrab::ROOT, "lib", "screengrab/page.html.erb"))

      expect(template).not_to match(/imageInfo\.innerHTML/)
    end
  end
end

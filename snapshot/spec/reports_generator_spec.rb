require 'snapshot/reports_generator'
require 'tmpdir'

describe Snapshot::ReportsGenerator do
  describe '#available_devices' do
    it "xcode 9 devices have keys that contain spaces" do
      device_name_keys = Snapshot::ReportsGenerator.new.available_devices.keys
      expect(device_name_keys.any? { |k| k.include?(' ') }).to be(true)
    end
  end
  describe "#generate" do
    # Windows does not allow quotes or angle brackets in file names, so such screenshots cannot exist there
    unless FastlaneCore::Helper.windows?
      around do |example|
        Dir.mktmpdir do |dir|
          @dir = dir
          example.run
        end
      end

      # Screenshot names are file names, so they can contain quotes and angle brackets
      let(:names) { [%(iPhone 15-x" onerror="window.pwned=1" data-x=".png), "iPhone 15-<img src=x onerror=window.pwned=1>.png"] }

      before do
        FileUtils.mkdir_p(File.join(@dir, "en-US"))
        names.each { |name| File.write(File.join(@dir, "en-US", name), "") }
        allow(Snapshot).to receive(:config).and_return({ output_directory: @dir, skip_open_summary: true })
        allow_any_instance_of(described_class).to receive(:available_devices).and_return({ "iPhone 15" => "iPhone 15" })
      end

      it "escapes screenshot names in the generated HTML" do
        described_class.new.generate
        html = File.read(File.join(@dir, "screenshots.html"))

        expect(html).not_to include(%(" onerror="))
        expect(html).not_to include("<img src=x onerror")
        expect(html).to include("x&quot; onerror=&quot;window.pwned=1&quot;")
        expect(html).to include("&lt;img src=x onerror=window.pwned=1&gt;")
      end

      it "opens the summary with its path as one argument" do
        dir = File.join(@dir, "Kaldi's Kafe")
        FileUtils.mkdir_p(dir)
        allow(Snapshot).to receive(:config).and_return({ output_directory: dir, skip_open_summary: false })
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
      FileUtils.mkdir_p(File.join(@dir, "en-US"))
      allow(Snapshot).to receive(:config).and_return({ output_directory: @dir, skip_open_summary: true })
      allow_any_instance_of(described_class).to receive(:available_devices).and_return({ "iPhone 15" => "iPhone 15" })
    end

    def generate(*names)
      names.each { |name| File.write(File.join(@dir, "en-US", name), "") }
      described_class.new.generate
      File.read(File.join(@dir, "screenshots.html"))
    end

    it "lets the page switch to the framed screenshot when frameit wrote one" do
      html = generate("iPhone 15-01Main.png", "iPhone 15-01Main_framed.png", "iPhone 15-02Detail.png")

      expect(html).to include(%(id="framedToggle"))
      expect(html).to include(%(data-original="./en-US/iPhone 15-01Main.png" data-framed="./en-US/iPhone 15-01Main_framed.png"))
      expect(html).not_to include(%(data-original="./en-US/iPhone 15-02Detail.png"))
    end

    it "has no toggle without framed screenshots" do
      html = generate("iPhone 15-01Main.png")

      expect(html).not_to include(%(id="framedToggle"))
      expect(html).not_to include("data-framed=")
    end
  end

  describe "device names" do
    around do |example|
      Dir.mktmpdir do |dir|
        @dir = dir
        example.run
      end
    end

    before do
      FileUtils.mkdir_p(File.join(@dir, "en-US"))
      allow(Snapshot).to receive(:config).and_return({ output_directory: @dir, skip_open_summary: true })
    end

    ["iPad Pro 13-inch (M5)", "iPad Pro 13-inch (M5) (16GB)", "iPad Pro 11-inch (M4)", "iPad Air 13-inch (M4)", "iPhone Air", "iPhone 17e"].each do |device|
      it "labels #{device} screenshots with their own device name" do
        File.write(File.join(@dir, "en-US", "#{device}-01Main.png"), "")
        described_class.new.generate
        html = File.read(File.join(@dir, "screenshots.html"))

        expect(html).to include(%(class="deviceName" href="#en-US-#{device}">#{device}</a>))
        expect(html).to include(%(<h2 id="01Main" class="screen">))
      end
    end
  end

  describe "image viewer" do
    # The viewer runs in the browser and cannot be exercised here: this only guards against
    # file names going back into innerHTML (CodeQL js/xss-through-dom)
    it "does not render file names as HTML" do
      allow(Snapshot).to receive(:config).and_return({})
      template = File.read(described_class.new.html_path)

      expect(template).not_to match(/imageInfo\.innerHTML/)
    end
  end
end

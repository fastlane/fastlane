describe Frameit do
  describe Frameit::ConfigParser do
    it "doesn't mind if there is no config file" do
      result = Frameit::ConfigParser.new.load("./invalid")
      expect(result).to eq(nil)
    end

    describe "Invalid JSON file" do
      it "raises an exception" do
        expect do
          Frameit::ConfigParser.new.parse("invalid_json")
        end.to raise_exception("Invalid JSON file at path ''. Make sure it's a valid JSON file")
      end
    end

    describe "Valid JSON file" do
      it "correctly parses and stores the data" do
        data = Frameit::ConfigParser.new.parse({
          default: {},
          data: []
        }.to_json)
      end

      it "let's the user access the stored data using both default and specific values" do
        # A real directory, because the parser checks the font path exists. A
        # literal "/tmp" is not one on Windows, where it resolves against the
        # current drive and nothing in the suite creates it. See fastlane#30184.
        font = Dir.tmpdir
        default = {
          title: {
            font: "/",
            color: "#7F8081"
          },
          background: "./frameit/spec/fixtures/background.jpg"
        }
        specific = {
          filter: "filter",
          title: {
            font: font
          }
        }

        config = Frameit::ConfigParser.new.parse({
          default: default,
          data: [
            specific
          ]
        }.to_json)

        expect(config.fetch_value("nothing")).to eq(JSON.parse(default.to_json)) # JSON.parse because of symbols != string

        expect(config.fetch_value("filter")).to eq(JSON.parse({
          title: {
            font: font,
            color: "#7F8081"
          },
          background: "./frameit/spec/fixtures/background.jpg",
          filter: "filter"
        }.to_json))
      end
    end

    describe "unknown keys" do
      def load_framefile(content)
        Dir.mktmpdir do |dir|
          path = File.join(dir, "Framefile.json")
          File.write(path, content.to_json)
          yield(path)
        end
      end

      it "warns about a misspelled key and suggests the right one" do
        load_framefile({ default: { min_title_height: 500, title: { color: "#FFFFFF" } }, data: [] }) do |path|
          expect(FastlaneCore::UI).to receive(:important).with("frameit ignores the unknown key 'min_title_height' in default of #{path}. Did you mean 'title_min_height'?")
          Frameit::ConfigParser.new.load(path)
        end
      end

      it "warns about keys nested in title and keyword" do
        load_framefile({ default: {}, data: [{ filter: "01", title: { text: "Hi", fontsize: 20 } }] }) do |path|
          expect(FastlaneCore::UI).to receive(:important).with("frameit ignores the unknown key 'fontsize' in data[0].title of #{path}. Did you mean 'font_size'?")
          Frameit::ConfigParser.new.load(path)
        end
      end

      it "doesn't warn about the documented keys" do
        documented = {
          device_frame_version: "latest",
          default: {
            background: "./background.jpg", padding: "5%x10%", title_min_height: "35%", stack_title: true, title_below_image: false,
            show_complete_frame: true, font_scale_factor: 0.1, frame: "BLACK", use_platform: "IOS", force_device_type: "iPhone 8", interline_spacing: 10,
            title: { color: "#545454", font_size: 128, font_weight: 700, fonts: [{ font: "./fonts/MyFont.otf", supported: ["de-DE"] }, { font: "./fonts/Other.otf" }] },
            keyword: { color: "#d21559", font: "./fonts/MyFont.otf" },
            offset: { offset: "+676+479", titleHeight: 320 }
          },
          data: [{ filter: "Brainstorming", keyword: { text: "Brainstorm" } }]
        }
        load_framefile(documented) do |path|
          expect(FastlaneCore::UI).not_to receive(:important)
          Frameit::ConfigParser.new.load(path)
        end
      end

      it "warns once per file, though the file is loaded for each screenshot" do
        load_framefile({ default: { paddding: 50 }, data: [] }) do |path|
          expect(FastlaneCore::UI).to receive(:important).once
          3.times { Frameit::ConfigParser.new.load(path) }
        end
      end
    end

    describe "font and background paths" do
      it "resolves relative paths from the Framefile's folder and keeps absolute ones" do
        Dir.mktmpdir do |dir|
          background = File.join(dir, "background.png")
          File.write(background, "")
          font = File.expand_path("fixtures/editor/Framefile.json", __dir__) # any existing file, outside the Framefile's folder
          framefile = File.join(dir, "Framefile.json")
          File.write(framefile, { default: { background: "./background.png", title: { font: font } }, data: [] }.to_json)

          values = Frameit::ConfigParser.new.load(framefile).fetch_value("screenshot.png")

          expect(values["background"]).to eq(File.expand_path(background))
          expect(values["title"]["font"]).to eq(font)
        end
      end

      it "keeps a color or gradient background as it is" do
        Dir.mktmpdir do |dir|
          framefile = File.join(dir, "Framefile.json")
          backgrounds = ["xc:#03A9F4", "gradient:#03A9F4-#0277BD", "radial-gradient:#03A9F4-#0277BD"]
          File.write(framefile, { default: {}, data: backgrounds.map { |background| { filter: background, background: background } } }.to_json)
          parser = Frameit::ConfigParser.new.load(framefile)

          expect(backgrounds.map { |background| parser.fetch_value("#{background}.png")["background"] }).to eq(backgrounds)
        end
      end
    end

    describe "title_min_height" do
      it "names title_min_height when its value is invalid" do
        expect do
          Frameit::ConfigParser.new.validate_key('title_min_height', 'tall')
        end.to raise_error(FastlaneCore::Interface::FastlaneError, /\Atitle_min_height must be/)
      end
    end
  end
end

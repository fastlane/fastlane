require 'frameit/config_parser'

describe Frameit do
  describe Frameit::Editor do
    describe "frame!" do
      before do
        Frameit::Editor.clear_reusable_images
        allow_any_instance_of(MiniMagick::Tool::Mogrify).to receive(:call) { '' }
        allow(MiniMagick::Image).to receive(:open) { |path| MiniMagick::Image.new(path) }
        allow_any_instance_of(MiniMagick::Image).to receive(:height) { 1334 }
        allow_any_instance_of(MiniMagick::Image).to receive(:width) { 750 }
        allow_any_instance_of(MiniMagick::Image).to receive(:composite) { |instance| instance }
        allow_any_instance_of(MiniMagick::Image).to receive(:format) {}
        allow_any_instance_of(MiniMagick::Image).to receive(:write) {}
        # The text command prints the canvas size, then the trimmed text's size and offset on it
        allow_any_instance_of(MiniMagick::Tool::Convert).to receive(:call) { "3750x1334 300x60+10+20" }
        allow_any_instance_of(MiniMagick::Image).to receive(:[]).with("%[colorspace]").and_return("sRGB")

        expect(Frameit::Offsets).to receive(:image_offset).and_return({
          "offset" => "+60+225",
          "width" => 752
        })

        Frameit.config = {}
      end

      it "properly frame screenshots with captions that include apostrophes" do
        expect_any_instance_of(MiniMagick::Tool::Convert).to receive(:draw).with("text 0,0 'Don\\'t forget the apostrophes'")
        screenshot_path = './frameit/spec/fixtures/editor/apostrophes.png'
        config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
        screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
        Frameit::Editor.new(screenshot, config).frame!
      end

      it "does not double escape apostrophes" do
        expect_any_instance_of(MiniMagick::Tool::Convert).to receive(:draw).with("text 0,0 'Don\\'t forget the apostrophes'")
        screenshot_path = './frameit/spec/fixtures/editor/escaped-apostrophes.png'
        config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
        screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
        Frameit::Editor.new(screenshot, config).frame!
      end

      it "writes the framed screenshot without date and time chunks" do
        commands = []
        allow_any_instance_of(MiniMagick::Tool::Convert).to receive(:call) { |tool| commands << tool.args.dup && "3750x1334 300x60+10+20" }
        expect_any_instance_of(MiniMagick::Image).not_to receive(:format) # the command that composes it writes the PNG
        screenshot_path = './frameit/spec/fixtures/editor/apostrophes.png'
        config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
        screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
        Frameit::Editor.new(screenshot, config).frame!

        expect(commands.last.each_cons(2).to_a).to include(["-define", "png:exclude-chunks=date,time"])
      end

      it "writes a screenshot that's only framed without date and time chunks" do
        format_block = nil
        allow_any_instance_of(MiniMagick::Image).to receive(:format) { |_image, *_args, &block| format_block = block }
        screenshot_path = './frameit/spec/fixtures/editor/apostrophes.png'
        config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
        config.delete('background') # no background: only the frame
        screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
        Frameit::Editor.new(screenshot, config).frame!

        convert = MiniMagick::Tool::Convert.new
        format_block.call(convert)
        expect(convert.args).to eq(["-define", "png:exclude-chunks=date,time"])
      end

      # Every ImageMagick call reads and writes the whole image, so framing
      # should not make the calls that leave the image as it is
      describe "ImageMagick passes" do
        let(:mogrify_args) { [] }
        let(:convert_args) { [] }
        let(:trimmed_sizes) { {} }
        # The frame's bounds within its image, and the image's height: by default, no transparent rows
        let(:frame_boxes) { ["752x1334+0+0 1334"] }

        before do
          allow_any_instance_of(MiniMagick::Tool::Mogrify).to receive(:call) do |tool|
            mogrify_args << tool.args.dup
            ''
          end
          allow_any_instance_of(MiniMagick::Tool::Convert).to receive(:call) do |tool|
            convert_args << tool.args.dup
            next frame_boxes.last if tool.args.include?("extract")
            # Prints the size of the canvas it was asked for, then the trimmed text's size and offset on it
            canvas = tool.args[tool.args.index("-resize") + 1].delete("!").split("x").map { |size| size.to_f.round } if tool.args.include?("-draw")
            text = trimmed_sizes.keys.find { |t| tool.args.include?("text 0,0 '#{t}'") }
            trimmed = trimmed_sizes.fetch(text, '300x60+10+20')
            trimmed = trimmed.call(canvas) if trimmed.respond_to?(:call)
            "#{canvas&.join('x')} #{trimmed}"
          end
          allow_any_instance_of(MiniMagick::Image).to receive(:composite) do |instance, *_args, &block|
            block&.call(double('composite command').as_null_object)
            instance
          end
          allow_any_instance_of(MiniMagick::Image).to receive(:[]).with("%[colorspace]").and_return("sRGB")
          allow_any_instance_of(MiniMagick::Image).to receive(:data).and_return({ "colorspace" => "sRGB" })
        end

        def frame_screenshot(keyword: nil, padding: nil, show_complete_frame: nil, title_below_image: nil)
          screenshot_path = './frameit/spec/fixtures/editor/apostrophes.png'
          config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
          config['keyword'] = { 'text' => keyword.dup, 'color' => '#000000' } if keyword
          config['padding'] = padding if padding
          config['show_complete_frame'] = show_complete_frame unless show_complete_frame.nil?
          config['title_below_image'] = title_below_image unless title_below_image.nil?
          screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
          Frameit::Editor.new(screenshot, config).frame!
        end

        it "does not rotate a portrait screenshot or its frame" do
          frame_screenshot
          expect(mogrify_args).not_to be_empty
          expect((mogrify_args + convert_args).flatten).not_to include("-rotate")
        end

        it "resizes the frame and puts the screenshot into it in one command" do
          frame_screenshot
          frame_commands = convert_args.select { |args| args.include?("DstOver") }
          expect(frame_commands.count).to eq(1)
          expect(frame_commands.first[1..2]).to match(["-resize", end_with("x")])
          expect(frame_commands.first.last).to end_with(".miff") # only the final command reads it
          expect(mogrify_args.flatten).not_to include("-rotate")
        end

        it "draws the background, the text and the device in one command, writing the PNG once" do
          frame_screenshot
          final = convert_args.select { |args| args.include?("png:exclude-chunks=date,time") }
          expect(final.count).to eq(1)
          expect(final.first.count("-composite")).to eq(2) # the title, then the device
          expect(final.first).to include("-colorspace", "sRGB")
          expect(mogrify_args.flatten).not_to include("-crop")
        end

        it "resizes and crops a background of another size once for screenshots of that size" do
          allow_any_instance_of(MiniMagick::Image).to receive(:height) { |image| image.path.end_with?(".jpg") ? 2000 : 1334 }
          frame_screenshot
          # Another screenshot of that size gets the same background
          screenshot_path = './frameit/spec/fixtures/editor/escaped-apostrophes.png'
          config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
          other = Frameit::Editor.new(Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil), config)
          other.send(:generate_background).composite(double("device", path: "device.png")).render

          width, height = FastImage.size('./frameit/spec/fixtures/editor/apostrophes.png')
          background_commands = convert_args.select { |args| args.include?("-crop") }
          expect(background_commands.count).to eq(1)
          expect(background_commands.first[1..]).to match(["-resize", "#{width}x#{height}^", "-gravity", "center", "-crop", "#{width}x#{height}+0+0", "+gravity", end_with(".miff")])

          finals = convert_args.select { |args| args.include?("png:exclude-chunks=date,time") }
          expect(finals.map(&:first)).to eq([background_commands.first.last] * 2)
        end

        # The background is 750 wide with a padding of 50 on each side
        it "shrinks the framed screenshot to the background's width in the command that frames it" do
          frame_screenshot
          frame_command = convert_args.find { |args| args.include?("DstOver") }
          expect(frame_command.last(3)).to match(["-resize", "650.0x>", end_with(".miff")])
          expect(mogrify_args.flatten).not_to include("650.0x")
        end

        [{ show_complete_frame: true }, { padding: "5%" }].each do |layout|
          it "shrinks the framed screenshot in a pass of its own with #{layout}, as its size decides by how much" do
            frame_screenshot(**layout)
            frame_command = convert_args.find { |args| args.include?("DstOver") }
            expect(frame_command.join(" ")).not_to include("x>")
            expect(mogrify_args.select { |args| args.include?("-resize") }).not_to be_empty
          end
        end

        def device_top
          final = convert_args.find { |args| args.include?("png:exclude-chunks=date,time") }
          final[final.rindex("-geometry") + 1].split("+").last.to_f
        end

        # The framed screenshot is 1334 high, like the frame image: its transparent rows keep their size
        [[nil, -30], [true, 40]].each do |below, shift|
          it "moves the device by the frame image's transparent rows#{' below it' if below}, so the visible frame is where the layout puts it" do
            frame_screenshot(title_below_image: below)
            without_rows = device_top
            convert_args.clear
            Frameit::Editor.clear_reusable_images
            allow(Frameit::Offsets).to receive(:image_offset).and_return({ "offset" => "+60+225", "width" => 752 })
            frame_boxes << "752x1264+0+30 1334" # 30 transparent rows above the frame, 40 below

            frame_screenshot(title_below_image: below)
            expect(device_top - without_rows).to eq(shift)
          end
        end

        it "measures each frame image once per run" do
          frame_screenshot
          allow(Frameit::Offsets).to receive(:image_offset).and_return({ "offset" => "+60+225", "width" => 752 })
          frame_screenshot
          expect(convert_args.count { |args| args.include?("extract") }).to eq(1)
        end

        it "draws, trims and writes the text in one command" do
          frame_screenshot
          text_commands = convert_args.select { |args| args.include?("-draw") }
          expect(text_commands.count).to eq(1)
          expect(text_commands.first).to include("-resize", "-trim", "info:-")
          expect(mogrify_args.flatten).not_to include("-draw", "-crop")
        end

        def text_canvases
          convert_args.select { |args| args.include?("-draw") }.map { |args| args[args.index("-resize") + 1] }
        end

        # The image is 750x1334 with a padding of 50: the full canvas is 5 x 650 wide and 1234 high
        it "draws the texts on a canvas just large enough for them, of the same parity as the full one" do
          frame_screenshot(keyword: "Key")

          expect(text_canvases.uniq.count).to eq(1) # the same canvas for both texts keeps them aligned
          width, height = text_canvases.first.delete("!").split("x").map(&:to_i)
          expect(width).to be < 3250
          expect(height).to be < 1234
          expect([(3250 - width) % 2, (1234 - height) % 2]).to eq([0, 0])
        end

        it "draws the texts again on the full canvas when one reaches the edge of the smaller one" do
          trimmed_sizes["Key"] = ->(canvas) { canvas[0] < 3250 ? "#{canvas[0]}x50+0+30" : "200x50+10+30" }
          frame_screenshot(keyword: "Key")

          expect(text_canvases.count).to eq(4)
          expect(text_canvases.last(2)).to eq(["3250.0x1234.0!", "3250.0x1234.0!"])
        end

        it "draws on the full canvas right away when its size isn't a whole number" do
          frame_screenshot(padding: 50.25)

          expect(text_canvases).to eq(["3247.5x1233.5!"])
        end

        it "pads the trimmed texts to a common top and bottom" do
          trimmed_sizes["Key"] = "200x50+10+30" # rows 30 to 80
          trimmed_sizes["Don\\'t forget the apostrophes"] = "300x80+5+20" # rows 20 to 100
          frame_screenshot(keyword: "Key")

          splices = mogrify_args.select { |args| args.include?("-splice") }
          expect(splices.count).to eq(1)
          expect(splices.first).to include("-background", "none")
          expect(splices.first.each_cons(4).to_a).to include(["-gravity", "North", "-splice", "0x10"], ["-gravity", "South", "-splice", "0x20"])
        end

        it "keeps the whole canvas for a text that draws nothing, like a blank keyword" do
          trimmed_sizes[" "] = "1x1-1-1" # what -trim leaves of an empty canvas
          frame_screenshot(keyword: " ")

          canvas_commands = convert_args.select { |args| args.first.to_s.end_with?("empty.png") && !args.include?("-draw") }
          expect(canvas_commands.count).to eq(1)
          expect(canvas_commands.first).to include("-resize")
          # Its empty trim box sits at the canvas' bottom corner, so the title is padded down to there
          splices = mogrify_args.select { |args| args.include?("-splice") }
          expect(splices.count).to eq(1)
          expect(splices.first.each_cons(4).to_a).to include(["-gravity", "South", "-splice", "0x1154"]) # to the full canvas' 1234 rows
        end

        describe "blank texts" do
          let(:composited) { [] }

          before do
            allow_any_instance_of(MiniMagick::Image).to receive(:composite) do |instance, other, *_args|
              composited << other
              instance
            end
          end

          def frame_with(title:, keyword:)
            screenshot_path = './frameit/spec/fixtures/editor/apostrophes.png'
            config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
            config['title'] = { 'text' => title.dup, 'color' => '#000000' }
            config['keyword'] = { 'text' => keyword.dup, 'color' => '#000000' } if keyword
            editor = Frameit::Editor.new(Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil), config)
            editor.frame!
            editor
          end

          def drawn_texts
            mogrify_args.flat_map { |args| args.grep(/\Atext 0,0 /) }
          end

          it "leaves out a blank keyword, which would shrink the title" do
            frame_with(title: "Title", keyword: " ")
            expect(drawn_texts).to eq(["text 0,0 'Title'"])
            expect(composited.count).to eq(3) # the title, the screenshot into its frame, the device
          end

          it "puts the keyword in place of a blank title" do
            frame_with(title: " ", keyword: "Key")
            expect(drawn_texts).to eq(["text 0,0 'Key'"])
            expect(composited.count).to eq(3)
          end

          it "draws nothing when both are blank, and keeps the device where a title would put it" do
            expected_space = frame_with(title: "Title", keyword: nil).space_to_device
            mogrify_args.clear
            composited.clear
            allow(Frameit::Offsets).to receive(:image_offset).and_return({ "offset" => "+60+225", "width" => 752 })

            editor = frame_with(title: " ", keyword: " ")
            expect(drawn_texts).to be_empty
            expect(composited.count).to eq(2) # the screenshot into its frame, the device
            expect(editor.space_to_device).to eq(expected_space)
          end
        end

        it "reads the colorspace without having ImageMagick describe the whole image" do
          expect_any_instance_of(MiniMagick::Image).not_to receive(:data)
          frame_screenshot
        end
      end
    end

    describe "text that can't be drawn" do
      before do
        allow_any_instance_of(MiniMagick::Tool::Mogrify).to receive(:call) { '' }
        allow(MiniMagick::Image).to receive(:open) { |path| MiniMagick::Image.new(path) }
        allow_any_instance_of(MiniMagick::Image).to receive(:height) { 1334 }
        allow_any_instance_of(MiniMagick::Image).to receive(:width) { 750 }
        allow_any_instance_of(MiniMagick::Image).to receive(:composite) { |instance| instance }
        allow_any_instance_of(MiniMagick::Image).to receive(:format) {}
        allow_any_instance_of(MiniMagick::Image).to receive(:write) {}
        allow_any_instance_of(MiniMagick::Tool::Convert).to receive(:call) { "3750x1334 300x60+10+20" }
        allow(Frameit::Offsets).to receive(:image_offset).and_return({ "offset" => "+60+225", "width" => 752 })
        Frameit.config = {}
      end

      def frame_screenshot
        screenshot_path = './frameit/spec/fixtures/editor/apostrophes.png'
        config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
        screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
        Frameit::Editor.new(screenshot, config).frame!
      end

      it "says the font may lack the characters when the text comes out empty" do
        # What -trim leaves of a canvas with nothing drawn on it
        allow_any_instance_of(MiniMagick::Tool::Convert).to receive(:call) { |tool| tool.args.include?("-trim") ? "3750x1334 1x1-1-1" : "" }

        expect { frame_screenshot }.to raise_error(FastlaneCore::Interface::FastlaneError, /The title 'Don't forget the apostrophes' came out empty.*ImageMagick's default, may not have these characters/)
      end

      it "asks for a font when ImageMagick has no default one" do
        allow_any_instance_of(MiniMagick::Tool::Convert).to receive(:call)
          .and_raise(MiniMagick::Error, "`magick convert -draw text 0,0 'Hi'` failed with status: 1 and error:\nconvert: unable to read font `' @ error/annotate.c/RenderFreetype/1704.")

        expect { frame_screenshot }.to raise_error(FastlaneCore::Interface::FastlaneError, /ImageMagick has no default font.*Set `font`/)
      end

      it "keeps other ImageMagick errors as they are" do
        allow_any_instance_of(MiniMagick::Tool::Convert).to receive(:call)
          .and_raise(MiniMagick::Error, "convert: unable to open image")

        expect { frame_screenshot }.to raise_error(MiniMagick::Error, "convert: unable to open image")
      end
    end

    describe "should_skip?" do
      it "returns true with no matching filter in Framefile.json" do
        screenshot_path = './frameit/spec/fixtures/editor/ignore.png'
        config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
        screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
        skip = Frameit::Editor.new(screenshot, config).should_skip?
        expect(skip).to be(true)
      end
      it "returns false with matching filter in Framefile.json" do
        screenshot_path = './frameit/spec/fixtures/editor/apostrophes.png'
        config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
        screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
        skip = Frameit::Editor.new(screenshot, config).should_skip?
        expect(skip).to be(false)
      end
    end

    describe "fetch_text" do
      context ".strings" do
        it "fetches strings from ../" do
          screenshot_path = './frameit/spec/fixtures/editor/android/en-US/images/phoneScreenshots/screen1.png'
          config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
          screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
          editor = Frameit::Editor.new(screenshot, config)

          # Suppress type validation error
          allow(Fastlane::UI).to receive(:user_error!)

          expect(Frameit::StringsParser).to receive(:parse).and_call_original

          text = editor.send("fetch_text", "title-same-dir")
          expect(text).to eq("Screen1 Title - same dir")
        end

        it "fetches strings from ../../" do
          screenshot_path = './frameit/spec/fixtures/editor/android/en-US/images/phoneScreenshots/screen1.png'
          config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
          screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
          editor = Frameit::Editor.new(screenshot, config)

          # Suppress type validation error
          allow(Fastlane::UI).to receive(:user_error!)

          expect(Frameit::StringsParser).to receive(:parse).and_call_original

          text = editor.send("fetch_text", "title-1-up")
          expect(text).to eq("Screen1 Title - 1 dir up")
        end

        it "fetches strings from ../../../" do
          screenshot_path = './frameit/spec/fixtures/editor/android/en-US/images/phoneScreenshots/screen1.png'
          config = Frameit::ConfigParser.new.load('./frameit/spec/fixtures/editor/Framefile.json').fetch_value(screenshot_path)
          screenshot = Frameit::Screenshot.new(screenshot_path, Frameit::Color::BLACK, config, nil)
          editor = Frameit::Editor.new(screenshot, config)

          # Suppress type validation error
          allow(Fastlane::UI).to receive(:user_error!)

          expect(Frameit::StringsParser).to receive(:parse).and_call_original

          text = editor.send("fetch_text", "title-2-up")
          expect(text).to eq("Screen1 Title - 2 dir up")
        end
      end
    end
  end
end

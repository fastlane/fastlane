describe Frameit::Runner do
  describe "#run" do
    let(:framed) { Queue.new }

    def run_in(dir, config)
      allow_any_instance_of(Frameit::FrameDownloader).to receive(:frames_exist?).and_return(true)
      Frameit.config = config
      runner = Frameit::Runner.new
      allow(runner).to receive(:frame_screenshot) do |path, _color, _platform, show_progress:, **_kwargs|
        sleep(0.05) # long enough for the other workers to pick up screenshots meanwhile
        framed << [path, show_progress, Thread.current]
      end
      runner.run(dir)
      Array.new(framed.size) { framed.pop }
    end

    def with_screenshots(count)
      Dir.mktmpdir do |dir|
        count.times { |index| File.write(File.join(dir, "screenshot-#{index}.png"), "") }
        yield(dir)
      end
    end

    def write_empty_png(root, relative_path)
      path = File.join(root, relative_path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "")
      path
    end

    def run_with_image_sizes(entries, config, editor: nil)
      Dir.mktmpdir do |dir|
        sizes = {}
        entries.each do |relative_path, size|
          sizes[write_empty_png(dir, relative_path)] = size
        end

        allow_any_instance_of(Frameit::FrameDownloader).to receive(:frames_exist?).and_return(true)
        Frameit.config = config
        runner = Frameit::Runner.new
        editor ||= double("editor", should_skip?: false, frame!: nil)
        allow(runner).to receive(:editor).and_return(editor)
        allow(FastImage).to receive(:size) do |path|
          sizes.fetch(path)
        end
        runner.run(dir)
        editor
      end
    end

    it "frames each screenshot once, on several threads, without the shared loading indicator" do
      with_screenshots(6) do |dir|
        calls = run_in(dir, { concurrent_workers: 3 })

        expect(calls.map { |call| File.basename(call[0]) }).to match_array((0...6).map { |index| "screenshot-#{index}.png" })
        expect(calls.map { |call| call[1] }.uniq).to eq([false])
        expect(calls.map(&:last).uniq.count).to be > 1
      end
    end

    it "frames one screenshot at a time with the loading indicator by default" do
      with_screenshots(3) do |dir|
        calls = run_in(dir, {})

        expect(calls.map { |call| File.basename(call[0]) }).to match_array((0...3).map { |index| "screenshot-#{index}.png" })
        expect(calls.map { |call| call[1] }.uniq).to eq([true])
        expect(calls.map(&:last).uniq).to eq([Thread.current])
      end
    end

    it "keeps screenshots and unrecognized layouts while filtering known non-screenshot assets" do
      Dir.mktmpdir do |dir|
        excluded = [
          "iosApp/Assets.xcassets/AppIcon.appiconset/100.png",
          "fastlane/metadata/android/en-US/images/icon.png",
          "fastlane/metadata/android/en-US/images/featureGraphic.png",
          "fastlane/metadata/android/en-US/images/promoGraphic.png",
          "fastlane/metadata/android/en-US/images/tvBanner.png"
        ]
        included = [
          "fastlane/metadata/android/en-US/images/phoneScreenshots/screenshot.png",
          "fastlane/metadata/android/en-US/images/phoneScreenshots/icon.png",
          "fastlane/metadata/android/en-US/images/nested/icon.png",
          "fastlane/metadata/en-US/creative_assets/header.png",
          "assets/images/icon.png"
        ]

        excluded.each { |relative_path| write_empty_png(dir, relative_path) }
        expected = included.map { |relative_path| write_empty_png(dir, relative_path) }

        calls = run_in(dir, {})

        expect(calls.map(&:first)).to match_array(expected)
      end
    end

    it "summarizes unsupported screen sizes once while framing valid screenshots" do
      entries = {
        "fastlane/metadata/android/en-US/images/phoneScreenshots/valid.png" => [1080, 2340],
        "fastlane/metadata/en-US/creative_assets/header.png" => [3840, 1646],
        "fastlane/metadata/en-US/creative_assets/search_results.png" => [1920, 1280]
      }

      expect(UI).to receive(:important).with("Skipped 2 images with unsupported screen sizes; run with --verbose to list their paths")
      expect(UI).not_to receive(:error).with(/Unsupported screen size/)

      editor = run_with_image_sizes(entries, { concurrent_workers: 2, use_platform: Frameit::Platform::ANDROID })

      expect(editor).to have_received(:frame!).once
    end

    it "lists each unsupported screen size path in verbose mode" do
      entries = {
        "fastlane/metadata/en-US/creative_assets/header.png" => [3840, 1646],
        "fastlane/metadata/en-US/creative_assets/search_results.png" => [1920, 1280]
      }

      allow(FastlaneCore::Globals).to receive(:verbose?).and_return(true)
      expect(UI).to receive(:important).with("Skipped 2 images with unsupported screen sizes:")
      expect(UI).to receive(:verbose).with(/Unsupported screen size \[3840, 1646\] for path '.*header\.png'/)
      expect(UI).to receive(:verbose).with(/Unsupported screen size \[1920, 1280\] for path '.*search_results\.png'/)

      run_with_image_sizes(entries, { use_platform: Frameit::Platform::ANDROID })
    end

    it "lists verbose unsupported screen size paths in path order" do
      unsupported_sizes = Queue.new
      unsupported_sizes << ["fastlane/metadata/en-US/zeta.png", "Unsupported screen size [1, 1] for path 'fastlane/metadata/en-US/zeta.png'"]
      unsupported_sizes << ["fastlane/metadata/en-US/alpha.png", "Unsupported screen size [2, 2] for path 'fastlane/metadata/en-US/alpha.png'"]

      allow_any_instance_of(Frameit::FrameDownloader).to receive(:frames_exist?).and_return(true)
      allow(FastlaneCore::Globals).to receive(:verbose?).and_return(true)
      expect(UI).to receive(:important).with("Skipped 2 images with unsupported screen sizes:")
      expect(UI).to receive(:verbose).with("Unsupported screen size [2, 2] for path 'fastlane/metadata/en-US/alpha.png'").ordered
      expect(UI).to receive(:verbose).with("Unsupported screen size [1, 1] for path 'fastlane/metadata/en-US/zeta.png'").ordered

      Frameit::Runner.new.report_unsupported_screen_sizes(unsupported_sizes)
    end

    it "continues reporting unrelated framing errors" do
      editor = double("editor", should_skip?: false)
      allow(editor).to receive(:frame!).and_raise("render failed")

      expect(UI).to receive(:error).with("render failed")

      run_with_image_sizes(
        { "fastlane/metadata/android/en-US/images/phoneScreenshots/valid.png" => [1080, 2340] },
        { use_platform: Frameit::Platform::ANDROID },
        editor: editor
      )
    end

    it "lets the images reused between screenshots go once the run is done" do
      expect(Frameit::Editor).to receive(:clear_reusable_images)
      with_screenshots(2) { |dir| run_in(dir, {}) }
    end

    it "warns when there are more workers than CPUs" do
      allow(Etc).to receive(:nprocessors).and_return(3)
      expect(UI).to receive(:important).with("concurrent_workers is 4, but there are 3 CPUs: more workers than CPUs don't frame faster, and each one uses several hundred MB of memory")
      with_screenshots(2) { |dir| run_in(dir, { concurrent_workers: 4 }) }
    end

    it "doesn't warn when there are as many workers as CPUs" do
      allow(Etc).to receive(:nprocessors).and_return(3)
      expect(UI).not_to receive(:important)
      with_screenshots(2) { |dir| run_in(dir, { concurrent_workers: 3 }) }
    end
  end
end

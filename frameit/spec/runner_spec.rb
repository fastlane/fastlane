describe Frameit::Runner do
  describe "#run" do
    let(:framed) { Queue.new }

    def run_in(dir, config)
      allow_any_instance_of(Frameit::FrameDownloader).to receive(:frames_exist?).and_return(true)
      Frameit.config = config
      runner = Frameit::Runner.new
      allow(runner).to receive(:frame_screenshot) do |path, _color, _platform, show_progress:|
        sleep(0.05) # long enough for the other workers to pick up screenshots meanwhile
        framed << [File.basename(path), show_progress, Thread.current]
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

    it "frames each screenshot once, on several threads, without the shared loading indicator" do
      with_screenshots(6) do |dir|
        calls = run_in(dir, { concurrent_workers: 3 })

        expect(calls.map(&:first)).to match_array((0...6).map { |index| "screenshot-#{index}.png" })
        expect(calls.map { |call| call[1] }.uniq).to eq([false])
        expect(calls.map(&:last).uniq.count).to be > 1
      end
    end

    it "frames one screenshot at a time with the loading indicator by default" do
      with_screenshots(3) do |dir|
        calls = run_in(dir, {})

        expect(calls.map(&:first)).to match_array((0...3).map { |index| "screenshot-#{index}.png" })
        expect(calls.map { |call| call[1] }.uniq).to eq([true])
        expect(calls.map(&:last).uniq).to eq([Thread.current])
      end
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

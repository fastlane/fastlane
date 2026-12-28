describe Gym::Runner do
  describe "#compress_and_move_dsym" do
    it "zips the dSYM when the archive name contains an apostrophe" do
      Dir.mktmpdir do |tmp|
        dsyms_directory = File.join(tmp, "Kaldi's Kafe 2016-09-26 15.05.33.xcarchive", "dSYMs")
        dsym_path = File.join(dsyms_directory, "Kaldi's Kafe.app.dSYM")
        FileUtils.mkdir_p(File.join(dsym_path, "Contents"))
        File.write(File.join(dsym_path, "Contents", "Info.plist"), "")
        output_directory = File.join(tmp, "output")
        FileUtils.mkdir_p(output_directory)

        allow(Gym::PackageCommandGenerator).to receive(:dsym_path).and_return(dsym_path)
        allow(Gym).to receive(:config).and_return({ output_directory: output_directory, output_name: "Kaldi's Kafe", silent: true })

        Gym::Runner.new.send(:compress_and_move_dsym)

        zip_path = File.join(output_directory, "Kaldi's Kafe.app.dSYM.zip")
        expect(File.exist?(zip_path)).to be(true)
        expect(`unzip -Z1 #{zip_path.shellescape}`.lines.map(&:chomp)).to include("Kaldi's Kafe.app.dSYM/Contents/Info.plist")
      end
    end

    it "prints the path of the dSYM zip" do
      Dir.mktmpdir do |tmp|
        dsym_path = File.join(tmp, "App.xcarchive", "dSYMs", "App.app.dSYM")
        FileUtils.mkdir_p(File.join(dsym_path, "Contents"))
        File.write(File.join(dsym_path, "Contents", "Info.plist"), "")
        output_directory = File.join(tmp, "output")
        FileUtils.mkdir_p(output_directory)

        allow(Gym::PackageCommandGenerator).to receive(:dsym_path).and_return(dsym_path)
        allow(Gym).to receive(:config).and_return({ output_directory: output_directory, output_name: "App", silent: true })

        allow(FastlaneCore::UI).to receive(:message).and_call_original
        expect(FastlaneCore::UI).to receive(:message).with(File.join(File.expand_path(output_directory), "App.app.dSYM.zip"))
        Gym::Runner.new.send(:compress_and_move_dsym)
      end
    end

    it "fails when zip cannot write the archive" do
      Dir.mktmpdir do |tmp|
        dsym_path = File.join(tmp, "App.xcarchive", "dSYMs", "App.app.dSYM")
        FileUtils.mkdir_p(File.join(dsym_path, "Contents"))
        File.write(File.join(dsym_path, "Contents", "Info.plist"), "")

        allow(Gym::PackageCommandGenerator).to receive(:dsym_path).and_return(dsym_path)
        allow(Gym).to receive(:config).and_return({ output_directory: File.join(tmp, "missing"), output_name: "App", silent: true })

        expect do
          Gym::Runner.new.send(:compress_and_move_dsym)
        end.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not compress the dSYM/)
      end
    end

    context "when BCSymbolMaps exist", unless: FastlaneCore::Helper.windows? do
      it "warns, skips dsymutil, and still writes the zip when dwarfdump fails" do
        Dir.mktmpdir do |tmp|
          archive_path = File.join(tmp, "App.xcarchive")
          dsym_path = File.join(archive_path, "dSYMs", "App.app.dSYM")
          FileUtils.mkdir_p(File.join(dsym_path, "Contents"))
          File.write(File.join(dsym_path, "Contents", "Info.plist"), "")
          FileUtils.mkdir_p(File.join(archive_path, "BCSymbolMaps"))
          output_directory = File.join(tmp, "output")
          FileUtils.mkdir_p(output_directory)
          dsymutil_called = File.join(tmp, "dsymutil_called")

          bin_dir = File.join(tmp, "bin")
          FileUtils.mkdir_p(bin_dir)
          File.write(File.join(bin_dir, "dwarfdump"), "#!/bin/sh\necho 'error: invalid dSYM' >&2\nexit 1\n")
          File.chmod(0o755, File.join(bin_dir, "dwarfdump"))
          File.write(File.join(bin_dir, "dsymutil"), "#!/bin/sh\ntouch #{dsymutil_called.shellescape}\n")
          File.chmod(0o755, File.join(bin_dir, "dsymutil"))

          allow(Gym::PackageCommandGenerator).to receive(:dsym_path).and_return(dsym_path)
          allow(Gym).to receive(:config).and_return({ output_directory: output_directory, output_name: "App", silent: true })

          expect(FastlaneCore::UI).to receive(:important).with(/Could not read UUIDs from dSYM.*error: invalid dSYM/)

          FastlaneCore::Helper.with_env_values("PATH" => "#{bin_dir}:#{ENV['PATH']}") do
            Gym::Runner.new.send(:compress_and_move_dsym)
          end

          zip_path = File.join(output_directory, "App.app.dSYM.zip")
          expect(File.exist?(dsymutil_called)).to be(false)
          expect(File.exist?(zip_path)).to be(true)
          expect(`unzip -Z1 #{zip_path.shellescape}`.lines.map(&:chomp)).to include("App.app.dSYM/Contents/Info.plist")
        end
      end

      it "warns and still writes the zip when dsymutil fails" do
        Dir.mktmpdir do |tmp|
          archive_path = File.join(tmp, "App.xcarchive")
          dsym_path = File.join(archive_path, "dSYMs", "App.app.dSYM")
          dwarf_path = File.join(dsym_path, "Contents", "Resources", "DWARF", "App")
          FileUtils.mkdir_p(File.dirname(dwarf_path))
          File.write(dwarf_path, "")
          bcsymbolmaps_dir = File.join(archive_path, "BCSymbolMaps")
          FileUtils.mkdir_p(bcsymbolmaps_dir)
          uuid = "11111111-2222-3333-4444-555555555555"
          File.write(File.join(bcsymbolmaps_dir, "#{uuid}.bcsymbolmap"), "")
          output_directory = File.join(tmp, "output")
          FileUtils.mkdir_p(output_directory)

          bin_dir = File.join(tmp, "bin")
          FileUtils.mkdir_p(bin_dir)
          File.write(File.join(bin_dir, "dwarfdump"), "#!/bin/sh\necho 'UUID: #{uuid} (arm64) #{dwarf_path}'\n")
          File.chmod(0o755, File.join(bin_dir, "dwarfdump"))
          File.write(File.join(bin_dir, "dsymutil"), "#!/bin/sh\necho 'error: cannot parse symbol map' >&2\nexit 1\n")
          File.chmod(0o755, File.join(bin_dir, "dsymutil"))

          allow(Gym::PackageCommandGenerator).to receive(:dsym_path).and_return(dsym_path)
          allow(Gym).to receive(:config).and_return({ output_directory: output_directory, output_name: "App", silent: true })

          expect(FastlaneCore::UI).to receive(:important).with(/Could not map dSYM.*error: cannot parse symbol map/)

          FastlaneCore::Helper.with_env_values("PATH" => "#{bin_dir}:#{ENV['PATH']}") do
            Gym::Runner.new.send(:compress_and_move_dsym)
          end

          zip_path = File.join(output_directory, "App.app.dSYM.zip")
          expect(File.exist?(zip_path)).to be(true)
          expect(`unzip -Z1 #{zip_path.shellescape}`.lines.map(&:chomp)).to include("App.app.dSYM/Contents/Resources/DWARF/App")
        end
      end

      it "passes unescaped paths with spaces and apostrophes to dwarfdump and dsymutil" do
        Dir.mktmpdir do |tmp|
          archive_path = File.join(tmp, "Kaldi's Kafe.xcarchive")
          dsym_path = File.join(archive_path, "dSYMs", "Kaldi's Kafe.app.dSYM")
          dwarf_path = File.join(dsym_path, "Contents", "Resources", "DWARF", "Kaldi's Kafe")
          FileUtils.mkdir_p(File.dirname(dwarf_path))
          File.write(dwarf_path, "")
          bcsymbolmaps_dir = File.join(archive_path, "BCSymbolMaps")
          FileUtils.mkdir_p(bcsymbolmaps_dir)
          uuid = "11111111-2222-3333-4444-555555555555"
          symbol_map_path = File.join(bcsymbolmaps_dir, "#{uuid}.bcsymbolmap")
          File.write(symbol_map_path, "")
          output_directory = File.join(tmp, "output")
          FileUtils.mkdir_p(output_directory)
          recorded_args = File.join(tmp, "dsymutil_args.txt")

          bin_dir = File.join(tmp, "bin")
          FileUtils.mkdir_p(bin_dir)
          File.write(File.join(bin_dir, "dwarfdump"), "#!/bin/sh\nprintf 'UUID: #{uuid} (arm64) %s\\n' \"$2/Contents/Resources/DWARF/Kaldi's Kafe\"\n")
          File.chmod(0o755, File.join(bin_dir, "dwarfdump"))
          File.write(File.join(bin_dir, "dsymutil"), "#!/bin/sh\nprintf '%s\\n' \"$@\" > #{recorded_args.shellescape}\n")
          File.chmod(0o755, File.join(bin_dir, "dsymutil"))

          allow(Gym::PackageCommandGenerator).to receive(:dsym_path).and_return(dsym_path)
          allow(Gym).to receive(:config).and_return({ output_directory: output_directory, output_name: "Kaldi's Kafe", silent: true })

          FastlaneCore::Helper.with_env_values("PATH" => "#{bin_dir}:#{ENV['PATH']}") do
            Gym::Runner.new.send(:compress_and_move_dsym)
          end

          expect(File.readlines(recorded_args, chomp: true)).to eq(["--symbol-map", symbol_map_path, dsym_path])
        end
      end
    end
  end

  describe "#copy_mac_app" do
    it "fails naming the archive when it contains no .app" do
      Dir.mktmpdir do |tmp|
        archive_path = File.join(tmp, "App.xcarchive")
        FileUtils.mkdir_p(File.join(archive_path, "Products", "Applications"))

        allow(Gym).to receive(:project).and_return(double("project", build_settings: "App"))
        allow(Gym).to receive(:config).and_return({ output_directory: tmp })
        allow(Gym::BuildCommandGenerator).to receive(:archive_path).and_return(archive_path)

        expect do
          Gym::Runner.new.send(:copy_mac_app)
        end.to raise_error(FastlaneCore::Interface::FastlaneError, "Couldn't find application in '#{archive_path}'")
      end
    end
  end

  describe "#generate_appstore_info" do
    it "generates it for the Xcode 16 name app-store-connect" do
      allow(Gym).to receive(:config).and_return({ generate_appstore_info: true, export_method: "app-store-connect", output_directory: Dir.tmpdir })
      allow(Gym).to receive(:building_for_ios?).and_return(true)
      allow(UI).to receive(:error)
      expect(FastlaneCore::CommandExecutor).to receive(:execute).with(hash_including(command: /swinfo/))

      Gym::Runner.new.send(:generate_appstore_info, "App.ipa")
    end
  end

  describe "#build_app" do
    it "records the seconds xcodebuild took" do
      allow(Gym).to receive(:config).and_return({ skip_archive: true, silent: true })
      allow(Gym::BuildCommandGenerator).to receive(:generate).and_return("xcodebuild build")
      allow(Gym::BuildCommandGenerator).to receive(:post_build).and_return([])
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(10.0, 52.5)
      expect(FastlaneCore::CommandExecutor).to receive(:execute).with(hash_including(command: "xcodebuild build"))

      runner = Gym::Runner.new
      runner.send(:build_app)

      expect(runner.build_time).to eq(42.5)
    end
  end
end

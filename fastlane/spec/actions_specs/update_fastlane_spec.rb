describe Fastlane do
  describe Fastlane::FastFile do
    describe "update_fastlane" do
      let(:mock_updater) { double("mock_updater") }
      let(:mock_cleanup) { double("mock_cleanup") }
      let(:mock_instance) do
        {
          update: mock_updater,
          cleanup: mock_cleanup
        }
      end

      before do
        allow(Fastlane::Helper).to receive(:bundler?).and_return(false)
      end

      it "when running with Bundler" do
        allow(Fastlane::Helper).to receive(:bundler?).and_return(true)
        expect(Gem::CommandManager).not_to receive(:instance)
        expect(Fastlane::Actions::UpdateFastlaneAction).not_to receive(:exec)

        expect(UI).to receive(:success).with("Driving the lane 'test' 🚀")
        expect(UI).to receive(:important).with(/Run `bundle update fastlane` instead/)

        Fastlane::FastFile.new.parse("lane :test do
          update_fastlane
        end").runner.execute(:test)
      end

      it "when no update needed" do
        expect(Gem::CommandManager).to receive(:instance).and_return(mock_instance).twice

        expect(UI).to receive(:success).with("Driving the lane 'test' 🚀")
        expect(UI).to receive(:message).with("Looking for updates for fastlane...")
        expect(UI).to receive(:success).with("Nothing to update ✅")

        expect(mock_updater).to receive(:highest_installed_gems).and_return({})
        expect(mock_updater).to receive(:which_to_update).and_return({})

        result = Fastlane::FastFile.new.parse("lane :test do
          update_fastlane
        end").runner.execute(:test)
      end

      it "when update with RubyGems" do
        expect(Gem::CommandManager).to receive(:instance).and_return(mock_instance).twice

        # Manifest
        expect(FastlaneCore::FastlaneFolder).to receive(:swift?).and_return(true)
        expect(UI).to receive(:success).with(%r{fastlane\/swift\/upgrade_manifest.json})

        # Start
        expect(UI).to receive(:success).with("Driving the lane 'test' 🚀")
        expect(UI).to receive(:message).with("Looking for updates for fastlane...")

        # Find outdated version
        expect(mock_updater).to receive(:highest_installed_gems).and_return({
          "fastlane" => Gem::Specification.new do |s|
            s.name        = 'fastlane'
            s.version     = '2.143.0'
          end
        })
        expect(mock_updater).to receive(:which_to_update).and_return([["fastlane", "2.143.0"]])

        # Fetch latest version and update
        expect(FastlaneCore::UpdateChecker).to receive(:fetch_latest).and_return("2.165.0")
        expect(UI).to receive(:message).with(/Updating fastlane from/)
        expect(mock_updater).to receive(:update_gem)
        expect(UI).to receive(:success).with("Finished updating fastlane")

        # Clean
        expect(UI).to receive(:message).with("Cleaning up old versions...")
        expect(mock_cleanup).to receive(:options).and_return({})
        expect(mock_cleanup).to receive(:execute)

        # Restart process, with the arguments as given
        stub_const("ARGV", ["beta", "notes:fix a; b"])
        expect(UI).to receive(:message).with("fastlane.tools successfully updated! I will now restart myself... 😴")
        expect(Fastlane::Actions::UpdateFastlaneAction).to receive(:exec).with({ "FL_NO_UPDATE" => "true" }, $PROGRAM_NAME, "beta", "notes:fix a; b")

        result = Fastlane::FastFile.new.parse("lane :test do
          update_fastlane
        end").runner.execute(:test)
      end

      it "when update with Homebrew" do
        expect(Fastlane::Helper).to receive(:homebrew?).and_return(true).twice
        expect(Gem::CommandManager).to receive(:instance).and_return(mock_instance).twice

        # Manifest
        expect(FastlaneCore::FastlaneFolder).to receive(:swift?).and_return(true)
        expect(UI).to receive(:success).with(%r{fastlane\/swift\/upgrade_manifest.json})

        # Start
        expect(UI).to receive(:success).with("Driving the lane 'test' 🚀")
        expect(UI).to receive(:message).with("Looking for updates for fastlane...")

        # Find outdated version
        expect(mock_updater).to receive(:highest_installed_gems).and_return({
          "fastlane" => Gem::Specification.new do |s|
            s.name        = 'fastlane'
            s.version     = '2.143.0'
          end
        })
        expect(mock_updater).to receive(:which_to_update).and_return([["fastlane", "2.143.0"]])

        # Fetch latest version and update
        expect(FastlaneCore::UpdateChecker).to receive(:fetch_latest).and_return("2.165.0")
        expect(UI).to receive(:message).with(/Updating fastlane from/)
        expect(FastlaneCore::CommandExecutor).to receive(:run).with("brew", "upgrade", "fastlane", any_args).and_return("")
        expect(UI).to receive(:success).with("Finished updating fastlane")

        # Restart process
        expect(UI).to receive(:message).with("fastlane.tools successfully updated! I will now restart myself... 😴")
        expect(Fastlane::Actions::UpdateFastlaneAction).to receive(:exec)

        result = Fastlane::FastFile.new.parse("lane :test do
          update_fastlane
        end").runner.execute(:test)
      end

      describe "when brew upgrade fails", unless: FastlaneCore::Helper.windows? do
        before do
          allow(Fastlane::Helper).to receive(:homebrew?).and_return(true)
          allow(Gem::CommandManager).to receive(:instance).and_return(mock_instance)
          allow(mock_updater).to receive(:highest_installed_gems).and_return({ "fastlane" => Gem::Specification.new("fastlane", "2.143.0") })
          allow(mock_updater).to receive(:which_to_update).and_return([["fastlane", "2.143.0"]])
          allow(FastlaneCore::UpdateChecker).to receive(:fetch_latest).and_return("2.165.0")
          allow(UI).to receive(:success)
        end

        # The command runs in a subprocess, so PATH must really change, not just ENV in Ruby
        def update_with_path(path)
          FastlaneCore::Helper.with_env_values("PATH" => path) do
            Fastlane::Actions::UpdateFastlaneAction.run(no_update: false)
          end
        end

        def expect_warning_without_update(reason)
          expect(UI).to receive(:important).with(/`brew upgrade fastlane` failed: .*#{reason}/m)
          expect(UI).not_to receive(:success).with("Finished updating fastlane")
          expect(Fastlane::Actions::UpdateFastlaneAction).not_to receive(:exec)
        end

        it "shows what brew said, and neither reports success nor restarts" do
          expect_warning_without_update("Not upgrading 1 pinned package")

          Dir.mktmpdir("fl_spec_brew") do |bin_dir|
            File.write(File.join(bin_dir, "brew"), "#!/bin/sh\necho 'Error: Not upgrading 1 pinned package' >&2\nexit 1\n")
            File.chmod(0o755, File.join(bin_dir, "brew"))
            update_with_path("#{bin_dir}:#{ENV['PATH']}")
          end
        end

        it "says why when brew cannot be started" do
          expect_warning_without_update("No such file or directory - brew")

          Dir.mktmpdir("fl_spec_no_brew") do |empty_dir|
            update_with_path(empty_dir)
          end
        end
      end

      describe "#get_gem_name" do
        it "with RubyGems < 3.1" do
          require 'rubygems'
          tool_info = ["fastlane", Gem::Version.new("1.2.3")]
          name = Fastlane::Actions::UpdateFastlaneAction.get_gem_name(tool_info)
          expect(name).to eq("fastlane")
        end

        it "with RubyGems >= 3.1" do
          tool_info = OpenStruct.new
          tool_info.name = "fastlane"
          tool_info.version = "1.2.3"

          name = Fastlane::Actions::UpdateFastlaneAction.get_gem_name(tool_info)
          expect(name).to eq("fastlane")
        end

        it "with unsupported RubyGems" do
          expect do
            tool_info = OpenStruct.new
            Fastlane::Actions::UpdateFastlaneAction.get_gem_name(tool_info)
          end.to raise_error(FastlaneCore::Interface::FastlaneCrash, /Unknown gem update information returned from RubyGems. Please file a new issue for this/)
        end
      end
    end
  end
end

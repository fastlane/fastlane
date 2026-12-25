describe Snapshot do
  describe Snapshot::SimulatorLauncherBase do
    let(:device_udid) { "123456789" }
    let(:paths) { ['./logo.png'] }

    describe '#prepare_simulators_for_launch' do
      let(:launcher_config) do
        instance_double(
          Snapshot::SimulatorLauncherConfiguration,
          headless: headless,
          erase_simulator: false,
          localize_simulator: false,
          dark_mode: nil,
          reinstall_app: false,
          disable_slide_to_type: false
        )
      end
      let(:headless) { false }
      let(:launcher) { Snapshot::SimulatorLauncherBase.new(launcher_configuration: launcher_config) }
      let(:simulator_path) { "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app" }

      before do
        allow(Snapshot).to receive(:kill_simulator)
        allow(Fastlane::Helper).to receive(:backticks)
          .with("xcrun simctl shutdown booted", print: FastlaneCore::Globals.verbose?)
          .and_return("")
        allow(Snapshot::Fixes::SimulatorZoomFix).to receive(:patch)
        allow(Snapshot::Fixes::HardwareKeyboardFix).to receive(:patch)
        allow(Snapshot::Fixes::SharedPasteboardFix).to receive(:patch)
        allow(Fastlane::Helper).to receive(:xcode_path).and_return("/Applications/Xcode.app/Contents/Developer")
      end

      it "opens the first requested simulator" do
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).with("iPhone 16 Pro").and_return(device_udid)

        expect(Fastlane::Helper).to receive(:backticks)
          .with("open -a #{simulator_path.shellescape} -g --args -CurrentDeviceUDID #{device_udid}", print: FastlaneCore::Globals.verbose?)
          .and_return("")

        launcher.prepare_simulators_for_launch(["iPhone 16 Pro", "iPad Pro 13-inch (M4)"])
      end

      it "preserves the generic Simulator launch when the device cannot be resolved" do
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).with("Mac").and_return(nil)

        expect(Fastlane::Helper).to receive(:backticks)
          .with("open -a #{simulator_path.shellescape} -g", print: FastlaneCore::Globals.verbose?)
          .and_return("")

        launcher.prepare_simulators_for_launch(["Mac"])
      end

      it "passes Simulator.app as one argument when the Xcode path contains a space" do
        allow(Fastlane::Helper).to receive(:xcode_path).and_return("/Applications/Xcode 15.app/Contents/Developer/")
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).with("iPhone 16 Pro").and_return(device_udid)

        expect(Fastlane::Helper).to receive(:backticks).with(start_with("open -a"), print: FastlaneCore::Globals.verbose?) do |command, _options|
          expect(Shellwords.split(command)).to eq(["open", "-a", "/Applications/Xcode 15.app/Contents/Developer/Applications/Simulator.app", "-g", "--args", "-CurrentDeviceUDID", device_udid])
          ""
        end

        launcher.prepare_simulators_for_launch(["iPhone 16 Pro"])
      end

      it "does not resolve or open a simulator when running headlessly" do
        allow(launcher_config).to receive(:headless).and_return(true)

        expect(Snapshot::TestCommandGenerator).not_to receive(:device_udid)
        expect(Fastlane::Helper).not_to receive(:backticks)
          .with(match(/^open /), print: FastlaneCore::Globals.verbose?)

        launcher.prepare_simulators_for_launch(["iPhone 16 Pro"])
      end
    end

    describe '#add_media' do
      let(:booted) { instance_double(Process::Status, success?: true) }

      before do
        allow(Open3).to receive(:capture2e).with("xcrun", "simctl", "bootstatus", device_udid, "-b").and_return(["", booted])
      end

      it "waits for the simulator to boot before adding media" do
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).and_return(device_udid)

        expect(Fastlane::Helper).to receive(:backticks).with(/^open -a Simulator.app/, any_args).ordered.and_return("")
        expect(Open3).to receive(:capture2e).with("xcrun", "simctl", "bootstatus", device_udid, "-b").ordered.and_return(["", booted])
        expect(Fastlane::Helper).to receive(:backticks).with(/^xcrun simctl addmedia/, any_args).ordered.and_return("")

        Snapshot::SimulatorLauncherBase.new.add_media(['phone'], 'photo', paths)
      end

      it "warns when the simulator doesn't boot" do
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).and_return(device_udid)
        allow(Fastlane::Helper).to receive(:backticks).and_return("")
        allow(Open3).to receive(:capture2e).and_return(["Unable to boot device\n", instance_double(Process::Status, success?: false)])

        expect(Snapshot::UI).to receive(:important).with("Unable to boot phone: Unable to boot device")

        Snapshot::SimulatorLauncherBase.new.add_media(['phone'], 'photo', paths)
      end

      it "should call simctl addmedia", requires_xcode: true do
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).and_return(device_udid)

        expect(Fastlane::Helper).to receive(:backticks)
          .with("open -a Simulator.app --args -CurrentDeviceUDID #{device_udid}", print: FastlaneCore::Globals.verbose?)
          .and_return("").exactly(1).times
        expect(Fastlane::Helper).to receive(:backticks)
          .with("xcrun simctl addmedia #{device_udid} #{paths.join(' ')}", print: FastlaneCore::Globals.verbose?)
          .and_return("").exactly(1).times

        # Verify that backticks isn't called for the fallback to addphoto/addvideo
        expect(Fastlane::Helper).to receive(:backticks).with(any_args).and_return(anything).exactly(0).times

        launcher = Snapshot::SimulatorLauncherBase.new
        launcher.add_media(['phone'], 'photo', paths)
      end

      it "should call simctl addmedia and fallback to addphoto", requires_xcode: true do
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).and_return(device_udid)

        expect(Fastlane::Helper).to receive(:backticks)
          .with("open -a Simulator.app --args -CurrentDeviceUDID #{device_udid}", print: FastlaneCore::Globals.verbose?)
          .and_return("").exactly(1).times

        expect(Fastlane::Helper).to receive(:backticks)
          .with("xcrun simctl addmedia #{device_udid} #{paths.join(' ')}", print: FastlaneCore::Globals.verbose?)
          .and_return("usage: simctl [--noxpc] [--set <path>] [--profiles <path>] <subcommand> ...\n").exactly(1).times

        expect(Fastlane::Helper).to receive(:backticks).with(any_args).and_return(anything).exactly(1).times

        launcher = Snapshot::SimulatorLauncherBase.new
        launcher.add_media(['phone'], 'photo', paths)
      end
    end

    describe '#override_status_bar' do
      before(:each) do
        allow(Snapshot::UI).to receive(:message)
        allow(Kernel).to receive(:sleep)
      end

      let(:success) { double('status', "success?": true) }
      let(:failure) { double('status', "success?": false) }

      it "should use HH:MM format for time argument", requires_xcode: true do
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).and_return(device_udid)
        allow(ENV).to receive(:[]).with("SNAPSHOT_SIMULATOR_WAIT_FOR_BOOT_TIMEOUT").and_return(nil)

        expect(Open3).to receive(:capture2e)
          .with("xcrun simctl bootstatus #{device_udid} -b")
          .and_return(["", success])

        # Verify the time format is HH:MM (e.g., "09:41") not ISO8601
        expect(Open3).to receive(:capture2e)
          .with(match(/xcrun simctl status_bar #{device_udid} override --time 09:41/))
          .and_return(["", success])
        expect(Snapshot::UI).not_to receive(:important)

        launcher = Snapshot::SimulatorLauncherBase.new
        launcher.override_status_bar('phone', nil)
      end

      it "should use custom arguments when provided", requires_xcode: true do
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).and_return(device_udid)
        allow(ENV).to receive(:[]).with("SNAPSHOT_SIMULATOR_WAIT_FOR_BOOT_TIMEOUT").and_return(nil)

        expect(Open3).to receive(:capture2e)
          .with("xcrun simctl bootstatus #{device_udid} -b")
          .and_return(["", success])

        custom_args = "--time 10:30 --dataNetwork lte"
        expect(Open3).to receive(:capture2e)
          .with("xcrun simctl status_bar #{device_udid} override #{custom_args}")
          .and_return(["", success])

        launcher = Snapshot::SimulatorLauncherBase.new
        launcher.override_status_bar('phone', custom_args)
      end

      it "warns with simctl's message when the simulator does not boot or the override fails" do
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).and_return(device_udid)
        allow(ENV).to receive(:[]).with("SNAPSHOT_SIMULATOR_WAIT_FOR_BOOT_TIMEOUT").and_return(nil)
        allow(Open3).to receive(:capture2e).and_return(["Invalid device: #{device_udid}\n", failure])

        expect(Snapshot::UI).to receive(:important).with("Unable to boot phone: Invalid device: #{device_udid}").ordered
        expect(Snapshot::UI).to receive(:important)
          .with("Unable to override the status bar of phone, the screenshots will show the real one: Invalid device: #{device_udid}").ordered

        Snapshot::SimulatorLauncherBase.new.override_status_bar('phone', nil)
      end
    end

    describe '#clear_status_bar' do
      before(:each) do
        allow(Snapshot::UI).to receive(:message)
        allow(Snapshot::TestCommandGenerator).to receive(:device_udid).and_return(device_udid)
      end

      it "clears the override" do
        status = double('status', "success?": true)
        expect(Open3).to receive(:capture2e).with("xcrun simctl status_bar #{device_udid} clear").and_return(["", status])
        expect(Snapshot::UI).not_to receive(:important)

        Snapshot::SimulatorLauncherBase.new.clear_status_bar('phone')
      end

      it "warns with simctl's message when it fails" do
        status = double('status', "success?": false)
        allow(Open3).to receive(:capture2e).and_return(["Invalid device: #{device_udid}\n", status])

        expect(Snapshot::UI).to receive(:important).with("Unable to clear the status bar override of phone: Invalid device: #{device_udid}")

        Snapshot::SimulatorLauncherBase.new.clear_status_bar('phone')
      end
    end
  end
end

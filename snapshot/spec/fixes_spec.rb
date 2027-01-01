require 'climate_control'
require 'tmpdir'
require 'snapshot/fixes/hardware_keyboard_fix'
require 'snapshot/fixes/simulator_shared_pasteboard'
require 'snapshot/fixes/simulator_zoom_fix'

describe Snapshot::Fixes do
  def with_fake_bin(scripts)
    Dir.mktmpdir do |tmp|
      bin_dir = File.join(tmp, "bin")
      FileUtils.mkdir_p(bin_dir)
      scripts.each do |name, body|
        path = File.join(bin_dir, name)
        File.write(path, "#!/bin/sh\n#{body}\n")
        File.chmod(0o755, path)
      end

      ClimateControl.modify(PATH: "#{bin_dir}#{File::PATH_SEPARATOR}#{ENV['PATH']}") do
        yield(tmp)
      end
    end
  end

  describe Snapshot::Fixes::SharedPasteboardFix do
    it "runs defaults without warning on success", unless: FastlaneCore::Helper.windows? do
      with_fake_bin("defaults" => "printf '%s\\n' \"$@\" > \"$ARGS_FILE\"\nexit 0") do |tmp|
        args_file = File.join(tmp, "args.txt")
        expect(Snapshot::UI).not_to receive(:important)

        ClimateControl.modify(ARGS_FILE: args_file) do
          described_class.patch
        end

        expect(File.read(args_file).lines.map(&:chomp)).to eq(
          [
            "write",
            "com.apple.iphonesimulator",
            "PasteboardAutomaticSync",
            "-bool",
            "false"
          ]
        )
      end
    end

    it "warns when defaults fails", unless: FastlaneCore::Helper.windows? do
      with_fake_bin("defaults" => "echo 'Could not write domain com.apple.iphonesimulator' >&2\nexit 1") do
        expect(Snapshot::UI).to receive(:important).with(/Could not disable simulator Pasteboard automatic sync: Could not write domain com\.apple\.iphonesimulator/)

        described_class.patch
      end
    end
  end

  describe Snapshot::Fixes::SimulatorZoomFix do
    let(:simulator) { double("Simulator", name: "iPhone 16 Pro") }

    it "writes the scale for each simulator even when the config path contains a single quote", if: FastlaneCore::Helper.mac? do
      Dir.mktmpdir do |tmp|
        dir = File.join(tmp, "user's prefs")
        FileUtils.mkdir_p(dir)
        plist = File.join(dir, "com.apple.iphonesimulator.plist")

        allow(described_class).to receive(:config_path).and_return(plist)
        allow(FastlaneCore::DeviceManager).to receive(:simulators).and_return([simulator])
        expect(Snapshot::UI).not_to receive(:important)

        described_class.patch

        value = FastlaneCore::CommandExecutor.run(
          "defaults", "read", plist,
          "SimulatorWindowLastScale-com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro",
          print_command: false
        )
        expect(value.strip).to eq("1.0")
      end
    end

    it "warns when defaults fails and continues with remaining simulators", unless: FastlaneCore::Helper.windows? do
      second_simulator = double("Simulator", name: "iPad Pro")
      with_fake_bin("defaults" => "if [ \"$3\" = 'SimulatorWindowLastScale-com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro' ]; then echo 'write error' >&2; exit 1; fi\necho \"$3\" >> \"$OK_FILE\"\nexit 0") do |tmp|
        ok_file = File.join(tmp, "ok.txt")
        plist = File.join(tmp, "com.apple.iphonesimulator.plist")
        allow(described_class).to receive(:config_path).and_return(plist)
        allow(FastlaneCore::DeviceManager).to receive(:simulators).and_return([simulator, second_simulator])

        expect(Snapshot::UI).to receive(:important).with(/Could not set simulator zoom for 'iPhone 16 Pro': write error/)

        ClimateControl.modify(OK_FILE: ok_file) do
          described_class.patch
        end

        expect(File.read(ok_file).chomp).to eq("SimulatorWindowLastScale-com.apple.CoreSimulator.SimDeviceType.iPad-Pro")
      end
    end
  end

  describe Snapshot::Fixes::HardwareKeyboardFix do
    it "warns when defaults write fails", unless: FastlaneCore::Helper.windows? do
      with_fake_bin("defaults" => "echo 'permission denied' >&2\nexit 1") do |tmp|
        allow(described_class).to receive(:config_path).and_return(File.join(tmp, "missing.plist"))
        expect(Snapshot::UI).to receive(:important).with(/Could not disable ConnectHardwareKeyboard default: permission denied/)

        described_class.patch
      end
    end

    it "does not warn when DevicePreferences is absent", if: FastlaneCore::Helper.mac? do
      with_fake_bin("defaults" => "exit 0") do |tmp|
        plist = File.join(tmp, "com.apple.iphonesimulator.plist")
        FastlaneCore::CommandExecutor.run("/usr/libexec/PlistBuddy", "-c", "Add :ConnectHardwareKeyboard bool false", plist, print_command: false)

        allow(described_class).to receive(:config_path).and_return(plist)
        expect(Snapshot::UI).not_to receive(:important)

        described_class.patch
      end
    end

    it "sets existing and adds missing ConnectHardwareKeyboard entries under DevicePreferences", if: FastlaneCore::Helper.mac? do
      with_fake_bin("defaults" => "exit 0") do |tmp|
        plist = File.join(tmp, "com.apple.iphonesimulator.plist")
        existing_id = "11111111-2222-3333-4444-555555555555"
        missing_id = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"

        FastlaneCore::CommandExecutor.run("/usr/libexec/PlistBuddy", "-c", "Add :DevicePreferences dict", plist, print_command: false)
        FastlaneCore::CommandExecutor.run("/usr/libexec/PlistBuddy", "-c", "Add :DevicePreferences:#{existing_id} dict", plist, print_command: false)
        FastlaneCore::CommandExecutor.run("/usr/libexec/PlistBuddy", "-c", "Add :DevicePreferences:#{existing_id}:ConnectHardwareKeyboard bool true", plist, print_command: false)
        FastlaneCore::CommandExecutor.run("/usr/libexec/PlistBuddy", "-c", "Add :DevicePreferences:#{missing_id} dict", plist, print_command: false)
        FastlaneCore::CommandExecutor.run("/usr/libexec/PlistBuddy", "-c", "Add :DevicePreferences:#{missing_id}:WindowScale real 1.0", plist, print_command: false)

        allow(described_class).to receive(:config_path).and_return(plist)
        expect(Snapshot::UI).not_to receive(:important)

        described_class.patch

        existing_val = FastlaneCore::CommandExecutor.run("/usr/libexec/PlistBuddy", "-c", "Print :DevicePreferences:#{existing_id}:ConnectHardwareKeyboard", plist, print_command: false)
        missing_val = FastlaneCore::CommandExecutor.run("/usr/libexec/PlistBuddy", "-c", "Print :DevicePreferences:#{missing_id}:ConnectHardwareKeyboard", plist, print_command: false)
        expect(existing_val.strip).to eq("false")
        expect(missing_val.strip).to eq("false")
      end
    end

    it "warns when the simulator preferences plist cannot be parsed", if: FastlaneCore::Helper.mac? do
      with_fake_bin("defaults" => "exit 0") do |tmp|
        plist = File.join(tmp, "corrupt.plist")
        File.write(plist, "not a plist")

        allow(described_class).to receive(:config_path).and_return(plist)
        expect(Snapshot::UI).to receive(:important).with(/Could not read simulator device preferences from '#{Regexp.escape(plist)}'/)

        described_class.patch
      end
    end

    it "warns when adding ConnectHardwareKeyboard fails for a device" do
      Dir.mktmpdir do |tmp|
        plist = File.join(tmp, "com.apple.iphonesimulator.plist")
        File.write(plist, "")
        allow(described_class).to receive(:config_path).and_return(plist)

        allow(FastlaneCore::CommandExecutor).to receive(:run)
          .with("defaults", "write", "com.apple.iphonesimulator", "ConnectHardwareKeyboard", "0", any_args)
          .and_return("")
        allow(FastlaneCore::CommandExecutor).to receive(:run)
          .with("/usr/libexec/PlistBuddy", "-c", "Print :DevicePreferences", plist, any_args)
          .and_return("Dict {\n    DEVICE-1 = Dict {\n    }\n}\n")
        allow(FastlaneCore::CommandExecutor).to receive(:run)
          .with("/usr/libexec/PlistBuddy", "-c", "Set :DevicePreferences:DEVICE-1:ConnectHardwareKeyboard false", plist, any_args) do |*_args, error:, **_kwargs|
            error.call("Set: Entry, \":DevicePreferences:DEVICE-1:ConnectHardwareKeyboard\", Does Not Exist\n", instance_double(Process::Status, success?: false))
          end
        allow(FastlaneCore::CommandExecutor).to receive(:run)
          .with("/usr/libexec/PlistBuddy", "-c", "Add :DevicePreferences:DEVICE-1:ConnectHardwareKeyboard bool false", plist, any_args) do |*_args, error:, **_kwargs|
            error.call("Add: Cannot save plist\n", instance_double(Process::Status, success?: false))
          end

        expect(Snapshot::UI).to receive(:important).with("Could not add ConnectHardwareKeyboard for simulator 'DEVICE-1': Add: Cannot save plist")

        described_class.patch
      end
    end

    it "warns without attempting Add when updating ConnectHardwareKeyboard fails for another reason" do
      Dir.mktmpdir do |tmp|
        plist = File.join(tmp, "com.apple.iphonesimulator.plist")
        File.write(plist, "")
        allow(described_class).to receive(:config_path).and_return(plist)

        allow(FastlaneCore::CommandExecutor).to receive(:run)
          .with("defaults", "write", "com.apple.iphonesimulator", "ConnectHardwareKeyboard", "0", any_args)
          .and_return("")
        allow(FastlaneCore::CommandExecutor).to receive(:run)
          .with("/usr/libexec/PlistBuddy", "-c", "Print :DevicePreferences", plist, any_args)
          .and_return("Dict {\n    DEVICE-1 = Dict {\n    }\n}\n")
        allow(FastlaneCore::CommandExecutor).to receive(:run)
          .with("/usr/libexec/PlistBuddy", "-c", "Set :DevicePreferences:DEVICE-1:ConnectHardwareKeyboard false", plist, any_args) do |*_args, error:, **_kwargs|
            error.call("Error Saving File: permission denied\n", instance_double(Process::Status, success?: false))
          end

        expect(FastlaneCore::CommandExecutor).not_to receive(:run)
          .with("/usr/libexec/PlistBuddy", "-c", "Add :DevicePreferences:DEVICE-1:ConnectHardwareKeyboard bool false", plist, any_args)
        expect(Snapshot::UI).to receive(:important).with("Could not update ConnectHardwareKeyboard for simulator 'DEVICE-1': Error Saving File: permission denied")

        described_class.patch
      end
    end
  end
end

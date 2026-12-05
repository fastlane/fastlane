describe Snapshot::SimulatorLauncher do
  describe "#copy_screenshots" do
    let(:launcher) { Snapshot::SimulatorLauncher.new(launcher_configuration: instance_double(Snapshot::SimulatorLauncherConfiguration)) }
    let(:output_directory) { Dir.mktmpdir("snapshot_output") }
    let(:result_bundle) { File.join(output_directory, "test_output", "de-DE", "ExampleMacOS.xcresult") }

    before do
      allow(Snapshot).to receive(:config).and_return({ devices: devices, output_directory: output_directory, scheme: "ExampleMacOS" })
      allow(launcher).to receive(:xcodebuild_log_path).and_return(__FILE__)
      allow(Snapshot::Collector).to receive(:fetch_screenshots).and_return(true)
      FileUtils.mkdir_p(result_bundle)
    end

    after { FileUtils.rm_rf(output_directory) }

    context "on macOS" do
      let(:devices) { ["Mac"] }

      it "imports the screenshots from the language's result bundle before collecting them" do
        expect(Snapshot::Collector).to receive(:import_screenshots_from_result_bundle).with(result_bundle).ordered
        expect(Snapshot::Collector).to receive(:fetch_screenshots).ordered.and_return(true)

        launcher.copy_screenshots(language: "de-DE", locale: nil, launch_args: [""])
      end
    end

    context "on simulators" do
      let(:devices) { ["iPhone 17"] }

      it "collects as before" do
        expect(Snapshot::Collector).not_to receive(:import_screenshots_from_result_bundle)

        launcher.copy_screenshots(language: "de-DE", locale: nil, launch_args: [""])
      end
    end
  end

  describe "#take_screenshots_simultaneously" do
    let(:launcher_config) do
      instance_double(Snapshot::SimulatorLauncherConfiguration, launch_args_set: [[""]], languages: ["en-US"], concurrent_simulators?: true, devices: devices)
    end
    let(:launcher) { Snapshot::SimulatorLauncher.new(launcher_configuration: launcher_config) }

    before do
      allow(launcher).to receive(:xcodebuild_log_path).and_return("/path/to/missing.log")
      allow(launcher).to receive(:default_number_of_simultaneous_simulators).and_return(4)
      allow(FastlaneCore::DeviceManager).to receive(:simulators).and_return([
                                                                              FastlaneCore::DeviceManager::Device.new(name: "iPhone 17", os_type: "iOS", os_version: "26.2", is_simulator: true)
                                                                            ])
    end

    context "on macOS, with concurrent simulators" do
      let(:devices) { ["Mac"] }

      it "runs the Mac in one batch" do
        expect(launcher).to receive(:launch_simultaneously).with(["Mac"], "en-US", nil, [""]).and_return(true)

        launcher.take_screenshots_simultaneously
      end
    end
  end

  describe "retrying failed devices" do
    def write_test_summary(path, device_name, failure_messages)
      test = {
        "Duration" => 0.1,
        "TestIdentifier" => "ExampleTests/testExample()",
        "TestName" => "testExample()",
        "TestObjectClass" => "IDESchemeActionTestSummary",
        "TestStatus" => failure_messages.empty? ? "Success" : "Failure",
        "TestSummaryGUID" => "4A24BFED-03E6-4FBE-BC5E-2D80023C06B4"
      }
      unless failure_messages.empty?
        test["FailureSummaries"] = failure_messages.map do |message|
          {
            "FileName" => "ExampleTests.swift",
            "LineNumber" => 1,
            "Message" => message,
            "PerformanceFailure" => false
          }
        end
      end

      plist = {
        "FormatVersion" => "1.1",
        "RunDestination" => { "Name" => device_name },
        "TestableSummaries" => [
          {
            "ProjectPath" => "Example.xcodeproj",
            "TargetName" => "ExampleUITests",
            "TestName" => "ExampleTests",
            "Tests" => [test]
          }
        ]
      }
      File.write(path, Plist::Emit.dump(plist))
    end

    let(:devices) { ["iPhone 17 Pro Max", "iPad Pro 13-inch (M5)"] }
    let(:launcher_config) do
      instance_double(
        Snapshot::SimulatorLauncherConfiguration,
        add_photos: nil,
        add_videos: nil,
        override_status_bar: false,
        number_of_retries: 3,
        stop_after_first_error: true
      )
    end
    let(:launcher) { Snapshot::SimulatorLauncher.new(launcher_configuration: launcher_config) }
    let(:initial_command) { ["xcodebuild", "both-devices"] }
    let(:retry_command) { ["xcodebuild", "failed-device-only"] }
    let(:test_results_path) { Dir.mktmpdir("snapshot-test-results") }

    before do
      allow(launcher).to receive(:prepare_for_launch)
      allow(launcher).to receive(:cleanup_after_failure)
      allow(launcher).to receive(:prepare_directories_for_launch)
      allow(launcher).to receive(:copy_screenshots).and_return(true)
      allow(launcher).to receive(:xcodebuild_log_path).and_return("snapshot.log")
      allow(launcher).to receive(:test_results_path).and_return(test_results_path)
    end

    after do
      FileUtils.rm_rf(test_results_path)
    end

    it "only retries the devices that failed" do
      commands = []

      expect(Snapshot::TestCommandGenerator).to receive(:generate).with(
        devices: devices,
        language: "en-US",
        locale: nil,
        log_path: "snapshot.log"
      ).ordered.and_return(initial_command)
      expect(Snapshot::TestCommandGenerator).to receive(:generate).with(
        devices: ["iPad Pro 13-inch (M5)"],
        language: "en-US",
        locale: nil,
        log_path: "snapshot.log"
      ).ordered.and_return(retry_command)

      write_test_summary(File.join(test_results_path, "iPhone_TestSummaries.plist"), "iPhone 17 Pro Max", [])
      write_test_summary(File.join(test_results_path, "iPad_TestSummaries.plist"), "iPad Pro 13-inch (M5)", ["Test failed"])
      allow(FastlaneCore::CommandExecutor).to receive(:execute) do |command:, error:, **|
        commands << command
        error.call("", 65) if commands.count == 1
      end

      launcher.launch_simultaneously(devices, "en-US", nil, [""])

      expect(commands).to eq([initial_command, retry_command])
    end

    it "does not retry when all devices succeed" do
      commands = []

      expect(Snapshot::TestCommandGenerator).to receive(:generate).once.and_return(initial_command)
      allow(FastlaneCore::CommandExecutor).to receive(:execute) do |command:, **|
        commands << command
      end

      launcher.launch_simultaneously(devices, "en-US", nil, [""])

      expect(commands).to eq([initial_command])
    end
  end

end

describe Scan do
  describe Scan::DetectValues do
    before do
      fake_out_simulator_detection
      fake_out_build_settings(SCAN_BUILD_SETTINGS)
    end

    describe 'Xcode project' do
      describe 'detects FastlaneCore::Project' do
        it 'with no :project or :package_path given', requires_xcodebuild: true do
          # Mocks input from detect_projects
          project = FastlaneCore::Project.new({
            project: "./scan/examples/standard/app.xcodeproj"
          })

          expect(FastlaneCore::Project).to receive(:detect_projects)
          expect(FastlaneCore::Project).to receive(:new).and_return(project)

          options = {}
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        end

        it 'with :project given', requires_xcodebuild: true do
          expect(FastlaneCore::Project).to receive(:detect_projects)
          expect(FastlaneCore::Project).to receive(:new).and_call_original

          options = { project: "./scan/examples/standard/app.xcodeproj" }
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        end
      end
    end

    describe 'SPM package' do
      describe 'does not attempt to detect FastlaneCore::Project' do
        it 'with :package_path given', requires_xcodebuild: true do
          expect(FastlaneCore::Project).to_not(receive(:detect_projects))

          options = { package_path: "./scan/examples/package/" }
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        end
      end

      it 'resolves a relative :derived_data_path from the current directory, not the package directory' do
        options = { package_path: "./scan/examples/package/", derived_data_path: "./dd" }
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)

        expect(Scan.config[:derived_data_path]).to eq(File.join(Dir.pwd, "dd"))
      end
    end

    describe 'test without building' do
      describe 'does not attempt to detect FastlaneCore::Project' do
        it 'with :test_without_building true and :xctestrun given', requires_xcodebuild: true do
          options = {
            test_without_building: true,
            xctestrun: "./scan/examples/standard/DerivedData/Build/testplan.xctestrun",
            destination: "platform=macOS"
          }

          expect(FastlaneCore::Project).to_not(receive(:detect_projects))

          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        end
      end

      describe 'does not attempt to detect FastlaneCore::Project for an .xctestrun alone' do
        it 'with :xctestrun and :destination given', requires_xcodebuild: true do
          options = {
            xctestrun: "./scan/examples/standard/DerivedData/Build/testplan.xctestrun",
            destination: "platform=macOS"
          }

          expect(FastlaneCore::Project).to_not(receive(:detect_projects))

          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
          expect(Scan.project).to be_nil
        end
      end

      describe 'an .xctestrun alone without a destination' do
        it 'fails early', requires_xcodebuild: true do
          options = { xctestrun: "./scan/examples/standard/DerivedData/Build/testplan.xctestrun" }

          expect do
            Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
          end.to raise_error(FastlaneCore::Interface::FastlaneError, /Pass `destination`/)
        end
      end

      describe 'keeps the project given with :xctestrun' do
        it 'with :xctestrun and :project given', requires_xcodebuild: true do
          options = {
            xctestrun: "./scan/examples/standard/DerivedData/Build/testplan.xctestrun",
            project: "./scan/examples/standard/app.xcodeproj"
          }

          expect(FastlaneCore::Project).to receive(:detect_projects).and_call_original

          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
          expect(Scan.project.path).to eq(File.expand_path("./scan/examples/standard/app.xcodeproj"))
        end
      end

      describe 'detects FastlaneCore::Project' do
        before do
          # Mocks input from detect_projects
          @project = FastlaneCore::Project.new({
            project: "./scan/examples/standard/app.xcodeproj"
          })
        end

        it 'with :test_without_building true and no :xctestrun given', requires_xcodebuild: true do
          options = {
            test_without_building: true
          }

          expect(FastlaneCore::Project).to receive(:detect_projects)
          expect(FastlaneCore::Project).to receive(:new).and_return(@project)

          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        end

        it 'with :test_without_building false', requires_xcodebuild: true do
          options = {
            test_without_building: false
          }

          expect(FastlaneCore::Project).to receive(:detect_projects)
          expect(FastlaneCore::Project).to receive(:new).and_return(@project)

          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        end
      end
    end

    describe 'Xcode config handling' do
      before do
        allow_any_instance_of(FastlaneCore::Project).to receive(:build_settings).and_call_original
        options = { project: "./scan/examples/standard/app.xcodeproj" }
        FileUtils.mkdir_p("./scan/examples/standard/app.xcodeproj/project.xcworkspace/xcuserdata/#{ENV['USER']}.xcuserdatad/")
        FileUtils.copy("./scan/examples/standard/WorkspaceSettings.xcsettings", "./scan/examples/standard/app.xcodeproj/project.xcworkspace/xcuserdata/#{ENV['USER']}.xcuserdatad/WorkspaceSettings.xcsettings")
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        @project = FastlaneCore::Project.new(Scan.config)
      end

      it "fetches the path from the Xcode config", requires_xcodebuild: true do
        derived_data = Scan.config[:derived_data_path]
        expect(derived_data).to match(File.expand_path("./scan/examples/standard/"))
      end
    end

    describe 'the build settings faked in the other examples' do
      it 'match what the installed Xcode answers', requires_xcodebuild: true do
        expect_build_settings_to_match_xcode(SCAN_BUILD_SETTINGS)
      end
    end

    describe "#default_os_version" do
      before do
        allow(Scan::DetectValues).to receive(:default_os_version).and_call_original
        Scan::DetectValues.clear_cache
      end

      it 'informs users of unknown platform name' do
        expect do
          Scan::DetectValues.default_os_version('test')
        end.to raise_error(FastlaneCore::Interface::FastlaneCrash, "Unknown platform: test")
      end

      it 'answers from the installed Xcode and runtimes', requires_xcodebuild: true do
        sdks = JSON.parse(`xcodebuild -showsdks -json`)
        sdk_version = sdks.find { |sdk| sdk['platform'] == 'iphonesimulator' }['productVersion']
        runtimes = JSON.parse(`xcrun simctl list -j runtimes`)['runtimes']
        runtime_versions = runtimes.select { |runtime| runtime['platform'] == 'iOS' }.map { |runtime| runtime['version'] }

        expect([sdk_version, *runtime_versions].map { |version| Gem::Version.new(version) }).to include(Scan::DetectValues.default_os_version('iOS'))
      end

      it 'returns an error if `xcrun simctl runtime -h` is broken' do
        help_output = 'garbage'
        allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

        expect do
          Scan::DetectValues.default_os_version('iOS')
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it 'returns an error if `xcodebuild -showsdks -json` is broken' do
        help_output = 'Usage: simctl runtime <operation> <arguments> match list'
        allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

        sdks_output = 'unexpected output'
        status = double('status', "success?": true)
        allow(Open3).to receive(:capture2).with('xcodebuild -showsdks -json').and_return([sdks_output, status])

        expect do
          Scan::DetectValues.default_os_version('iOS')
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it 'returns an error if `xcodebuild -showsdks -json` exits unsuccessfully' do
        help_output = 'Usage: simctl runtime <operation> <arguments> match list'
        allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

        sdks_output = File.read('./scan/spec/fixtures/XcodebuildSdksOutput15')
        status = double('status', "success?": false)
        allow(Open3).to receive(:capture2).with('xcodebuild -showsdks -json').and_return([sdks_output, status])

        expect do
          Scan::DetectValues.default_os_version('iOS')
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it 'returns an error if `xcrun simctl runtime match list -j` is broken' do
        help_output = 'Usage: simctl runtime <operation> <arguments> match list'
        allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

        sdks_output = File.read('./scan/spec/fixtures/XcodebuildSdksOutput15')
        status = double('status', "success?": true)
        allow(Open3).to receive(:capture2).with('xcodebuild -showsdks -json').and_return([sdks_output, status])

        runtime_output = 'unexpected output'
        allow(Open3).to receive(:capture2).with('xcrun simctl runtime match list -j').and_return([runtime_output, status])

        expect do
          Scan::DetectValues.default_os_version('iOS')
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it 'returns an error if `xcrun simctl runtime match list -j` exits unsuccessfully' do
        help_output = 'Usage: simctl runtime <operation> <arguments> match list'
        allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

        sdks_output = File.read('./scan/spec/fixtures/XcodebuildSdksOutput15')
        success_status = double('status', "success?": true)
        allow(Open3).to receive(:capture2).with('xcodebuild -showsdks -json').and_return([sdks_output, success_status])

        fail_status = double('fail_status', "success?": false)
        runtime_output = File.read('./scan/spec/fixtures/XcrunSimctlRuntimeMatchListOutput15')
        allow(Open3).to receive(:capture2).with('xcrun simctl runtime match list -j').and_return([runtime_output, fail_status])

        expect do
          Scan::DetectValues.default_os_version('iOS')
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      build_os_versions = { "21J353" => "17.0", "21R355" => "10.0", "21A342" => "17.0.1" }
      actual_os_versions = { "tvOS" => "17.0", "watchOS" => "10.0", "iOS" => "17.0.1" }
      %w[iOS tvOS watchOS].each do |os_type|
        it "retrieves the correct runtime build for #{os_type}" do
          help_output = 'Usage: simctl runtime <operation> <arguments> match list'
          allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

          sdks_output = File.read('./scan/spec/fixtures/XcodebuildSdksOutput15')
          status = double('status', "success?": true)
          allow(Open3).to receive(:capture2).with('xcodebuild -showsdks -json').and_return([sdks_output, status])

          runtime_output = File.read('./scan/spec/fixtures/XcrunSimctlRuntimeMatchListOutput15')
          allow(Open3).to receive(:capture2).with('xcrun simctl runtime match list -j').and_return([runtime_output, status])

          allow(FastlaneCore::DeviceManager).to receive(:runtime_build_os_versions).and_return(build_os_versions)

          expect(Scan::DetectValues.default_os_version(os_type)).to eq(Gem::Version.new(actual_os_versions[os_type]))
        end
      end

      it 'falls back to SDK version when runtime build is not found in installed runtimes' do
        help_output = 'Usage: simctl runtime <operation> <arguments> match list'
        allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

        sdks_output = File.read('./scan/spec/fixtures/XcodebuildSdksOutput15')
        status = double('status', "success?": true)
        allow(Open3).to receive(:capture2).with('xcodebuild -showsdks -json').and_return([sdks_output, status])

        runtime_output = File.read('./scan/spec/fixtures/XcrunSimctlRuntimeMatchListOutput15')
        allow(Open3).to receive(:capture2).with('xcrun simctl runtime match list -j').and_return([runtime_output, status])

        # Return a hash that does NOT contain the chosenRuntimeBuild "21A342" for iOS
        missing_build_versions = { "XXXXXX" => "16.0" }
        allow(FastlaneCore::DeviceManager).to receive(:runtime_build_os_versions).and_return(missing_build_versions)

        expect(FastlaneCore::UI).to receive(:important).with(/Runtime build '21A342' not found.*falling back to SDK version '17.0'/)

        # Should fall back to SDK version 17.0 instead of crashing
        expect(Scan::DetectValues.default_os_version('iOS')).to eq(Gem::Version.new('17.0'))
      end

      it 'caches the fallback value on subsequent calls' do
        help_output = 'Usage: simctl runtime <operation> <arguments> match list'
        allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

        sdks_output = File.read('./scan/spec/fixtures/XcodebuildSdksOutput15')
        status = double('status', "success?": true)
        allow(Open3).to receive(:capture2).with('xcodebuild -showsdks -json').and_return([sdks_output, status])

        runtime_output = File.read('./scan/spec/fixtures/XcrunSimctlRuntimeMatchListOutput15')
        allow(Open3).to receive(:capture2).with('xcrun simctl runtime match list -j').and_return([runtime_output, status])

        missing_build_versions = {}
        allow(FastlaneCore::DeviceManager).to receive(:runtime_build_os_versions).and_return(missing_build_versions)
        allow(FastlaneCore::UI).to receive(:important)

        first_result = Scan::DetectValues.default_os_version('iOS')
        second_result = Scan::DetectValues.default_os_version('iOS')

        expect(first_result).to eq(second_result)
        # capture3 should only be called once due to memoization
        expect(Open3).to have_received(:capture3).with('xcrun simctl runtime -h').once
      end

      it 'caches successful lookups on subsequent calls' do
        help_output = 'Usage: simctl runtime <operation> <arguments> match list'
        allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

        sdks_output = File.read('./scan/spec/fixtures/XcodebuildSdksOutput15')
        status = double('status', "success?": true)
        allow(Open3).to receive(:capture2).with('xcodebuild -showsdks -json').and_return([sdks_output, status])

        runtime_output = File.read('./scan/spec/fixtures/XcrunSimctlRuntimeMatchListOutput15')
        allow(Open3).to receive(:capture2).with('xcrun simctl runtime match list -j').and_return([runtime_output, status])

        allow(FastlaneCore::DeviceManager).to receive(:runtime_build_os_versions).and_return(build_os_versions)

        first_result = Scan::DetectValues.default_os_version('iOS')
        second_result = Scan::DetectValues.default_os_version('iOS')

        expect(first_result).to eq(Gem::Version.new('17.0.1'))
        expect(first_result).to eq(second_result)
        # capture3 should only be called once due to memoization
        expect(Open3).to have_received(:capture3).with('xcrun simctl runtime -h').once
      end

      it 'uses productVersion over sdkVersion when they differ (Xcode 26 mismatch)' do
        help_output = 'Usage: simctl runtime <operation> <arguments> match list'
        allow(Open3).to receive(:capture3).with('xcrun simctl runtime -h').and_return([nil, help_output, nil])

        # Xcode 26: sdkVersion is "26.4" but productVersion is "26.4.1"
        sdks_output = File.read('./scan/spec/fixtures/XcodebuildSdksOutput26')
        status = double('status', "success?": true)
        allow(Open3).to receive(:capture2).with('xcodebuild -showsdks -json').and_return([sdks_output, status])

        # simctl uses "26.4.1" (matching productVersion, not sdkVersion)
        runtime_output = File.read('./scan/spec/fixtures/XcrunSimctlRuntimeMatchListOutput26')
        allow(Open3).to receive(:capture2).with('xcrun simctl runtime match list -j').and_return([runtime_output, status])

        xcode26_build_os_versions = { "26A5000a" => "26.4.1" }
        allow(FastlaneCore::DeviceManager).to receive(:runtime_build_os_versions).and_return(xcode26_build_os_versions)

        expect(Scan::DetectValues.default_os_version('iOS')).to eq(Gem::Version.new('26.4.1'))
      end
    end

    describe "#detect_simulator" do
      before do
        # Both Scan.config and Scan.project are module level, and
        # detect_values.rb:30 assigns Scan.project while detecting values, so a
        # project built by an earlier example in this file outlives it. These
        # examples are about simulator selection and do not care about the
        # deployment target, but resolving one reads Scan.config and then shells
        # out to xcodebuild against whatever project was left behind. Start from
        # a known state. See fastlane#30184.
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options,
                                                          { project: "./scan/examples/standard/app.xcodeproj" })
        Scan.project = nil
        allow(FastlaneCore::DeviceManager).to receive(:simulators).and_call_original
      end

      it 'returns simulators for requested devices', requires_xcodebuild: true do
        simctl_list_devices_output = double('xcrun simctl list devices', read: File.read("./scan/spec/fixtures/XcrunSimctlListDevicesOutput15"))
        allow(Open3).to receive(:popen3).with("xcrun simctl list devices").and_yield(nil, simctl_list_devices_output, nil, nil)

        allow(Scan::DetectValues).to receive(:default_os_version).with('iOS').and_return(Gem::Version.new('17.0'))
        allow(Scan::DetectValues).to receive(:default_os_version).with('tvOS').and_return(Gem::Version.new('17.0'))
        allow(Scan::DetectValues).to receive(:default_os_version).with('watchOS').and_return(Gem::Version.new('10.0'))

        devices = ['iPhone 14 Pro Max', 'Apple TV 4K (3rd generation)', 'Apple Watch Ultra (49mm)']
        simulators = Scan::DetectValues.detect_simulator(devices, '', '', '', nil)

        expect(simulators.count).to eq(3)
        expect(simulators[0]).to have_attributes(
          name: "iPhone 14 Pro Max", os_type: "iOS", os_version: "17.0"
        )
        expect(simulators[1]).to have_attributes(
          name: "Apple TV 4K (3rd generation)", os_type: "tvOS", os_version: "17.0"
        )
        expect(simulators[2]).to have_attributes(
          name: "Apple Watch Ultra (49mm)", os_type: "watchOS", os_version: "10.0"
        )
      end

      it 'filters out simulators newer than what the current Xcode SDK supports', requires_xcodebuild: true do
        simctl_list_devices_output = double('xcrun simctl list devices', read: File.read("./scan/spec/fixtures/XcrunSimctlListDevicesOutput14"))
        allow(Open3).to receive(:popen3).with("xcrun simctl list devices").and_yield(nil, simctl_list_devices_output, nil, nil)

        allow(Scan::DetectValues).to receive(:default_os_version).with('iOS').and_return(Gem::Version.new('16.4'))
        allow(Scan::DetectValues).to receive(:default_os_version).with('tvOS').and_return(Gem::Version.new('16.4'))
        allow(Scan::DetectValues).to receive(:default_os_version).with('watchOS').and_return(Gem::Version.new('9.4'))

        devices = ['iPhone 14 Pro Max', 'iPad Pro (12.9-inch) (6th generation) (16.1)', 'Apple TV 4K (3rd generation)', 'Apple Watch Ultra (49mm)']
        simulators = Scan::DetectValues.detect_simulator(devices, '', '', '', nil)

        expect(simulators.count).to eq(4)
        expect(simulators[0]).to have_attributes(
          name: "iPhone 14 Pro Max", os_type: "iOS", os_version: "16.4"
        )
        expect(simulators[1]).to have_attributes(
          name: "iPad Pro (12.9-inch) (6th generation)", os_type: "iOS", os_version: "16.1"
        )
        expect(simulators[2]).to have_attributes(
          name: "Apple TV 4K (3rd generation)", os_type: "tvOS", os_version: "16.4"
        )
        expect(simulators[3]).to have_attributes(
          name: "Apple Watch Ultra (49mm)", os_type: "watchOS", os_version: "9.4"
        )
      end

      context 'with several simulators of the same name and version' do
        let(:simulators) do
          [
            FastlaneCore::DeviceManager::Device.new(name: "iPad Air", udid: "A", os_type: "iOS", os_version: "17.0", state: "Shutdown", is_simulator: true),
            FastlaneCore::DeviceManager::Device.new(name: "iPhone 11", udid: "B", os_type: "iOS", os_version: "17.0", state: "Shutdown", is_simulator: true),
            FastlaneCore::DeviceManager::Device.new(name: "iPhone 11", udid: "C", os_type: "iOS", os_version: "17.0", state: "Shutdown", is_simulator: true)
          ]
        end

        before do
          # Stub before setting Scan.config: setting it detects the devices, and CI on Linux and Windows has no xcrun
          allow(FastlaneCore::DeviceManager).to receive(:simulators).and_return(simulators)
          allow(Scan::DetectValues).to receive(:get_deployment_target_version).and_return("13.0")
          allow(Scan::DetectValues).to receive(:default_os_version).and_return(Gem::Version.new('17.0'))
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, { project: "./scan/examples/standard/app.xcodeproj" })
          Scan.project = nil
        end

        it 'picks one simulator with the requested name and version' do
          result = Scan::DetectValues.detect_simulator(["iPhone 11 (17.0)"], 'iOS', '', '', nil)
          expect(result.map(&:udid)).to eq(["B"])
        end

        it 'picks one simulator with the requested name' do
          result = Scan::DetectValues.detect_simulator(["iPhone 11"], 'iOS', '', '', nil)
          expect(result.map(&:name)).to eq(["iPhone 11"])
        end
      end
    end

    describe "#detect_destination" do
      it "ios", requires_xcodebuild: true do
        options = { project: "./scan/examples/standard/app.xcodeproj" }
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        expect(Scan.config[:destination].first).to match(/platform=iOS/)
      end

      context "catalyst" do
        it "ios", requires_xcodebuild: true do
          options = { project: "./scan/examples/standard/app.xcodeproj" }
          expect_any_instance_of(FastlaneCore::Project).not_to receive(:supports_mac_catalyst?)
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
          expect(Scan.config[:destination].first).to match(/platform=iOS/)
        end

        it "mac", requires_xcodebuild: true do
          options = { project: "./scan/examples/standard/app.xcodeproj", catalyst_platform: "macos" }
          expect_any_instance_of(FastlaneCore::Project).to receive(:supports_mac_catalyst?).and_return(true)
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
          expect(Scan.config[:destination].first).to match(/platform=macOS,variant=Mac Catalyst/)
        end
      end

      context ":run_rosetta_simulator" do
        it "adds arch=x86_64 if true", requires_xcodebuild: true do
          options = { project: "./scan/examples/standard/app.xcodeproj", run_rosetta_simulator: true }
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
          expect(Scan.config[:destination].first).to match(/platform=iOS/)
          expect(Scan.config[:destination].first).to match(/,arch=x86_64/)
        end

        it "does not add arch=x86_64 if false", requires_xcodebuild: true do
          options = { project: "./scan/examples/standard/app.xcodeproj", run_rosetta_simulator: false }
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
          expect(Scan.config[:destination].first).to match(/platform=iOS/)
          expect(Scan.config[:destination].first).to_not(match(/,arch=x86_64/))
        end

        it "does not add arch=x86_64 by default", requires_xcodebuild: true do
          options = { project: "./scan/examples/standard/app.xcodeproj" }
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
          expect(Scan.config[:destination].first).to match(/platform=iOS/)
          expect(Scan.config[:destination].first).to_not(match(/,arch=x86_64/))
        end
      end

      # Several `run_tests` calls in one lane share the Scan module
      context "after an earlier run in the same process picked a simulator", requires_xcode: true do
        let(:simulator) { FastlaneCore::DeviceManager::Device.new(name: "iPhone 15", udid: "00000000-0000-0000-0000-000000000015", os_type: "iOS", os_version: "17.0", state: "Shutdown", is_simulator: true) }

        before do
          allow(FastlaneCore::DeviceManager).to receive(:simulators).and_return([simulator])

          # The deployment target and derived data path are given, so no build settings are read
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, {
            project: "./scan/examples/standard/app.xcodeproj",
            device: "iPhone 15",
            deployment_target_version: "17.0",
            derived_data_path: Dir.mktmpdir
          })
          expect(Scan.devices).to eq([simulator])
        end

        it "tests a macOS project on the Mac, not on that simulator" do
          allow_any_instance_of(FastlaneCore::Project).to receive_messages(ios?: false, tvos?: false, mac_app?: true)

          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, {
            project: "./scan/examples/standard/app.xcodeproj",
            derived_data_path: Dir.mktmpdir
          })

          expect(Scan.devices).to be_nil
          expect(Scan.config[:destination]).to eq(["platform=macOS"])
        end

        it "doesn't use that run's project or simulator for a Swift package" do
          Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, { package_path: "./scan/examples/package/" })

          expect(Scan.project).to be_nil
          expect(Scan.devices).to be_nil
          expect(Scan.config[:destination]).to be_nil
        end
      end
    end

    describe "validation" do
      before(:each) do
        allow(Fastlane::Helper::XcodebuildFormatterHelper).to receive(:xcbeautify_installed?).and_return(false)
      end

      it "advises of problems with multiple output_types and a custom_report_file_name", requires_xcodebuild: true do
        options = {
          project: "./scan/examples/standard/app.xcodeproj",
          # use default output types
          custom_report_file_name: 'report.xml'
        }
        expect(FastlaneCore::UI).to receive(:user_error!).with("Using a :custom_report_file_name with multiple :output_types (html,junit) will lead to unexpected results. Use :output_files instead.")
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
      end

      it "does not advise of a problem with one output_type and a custom_report_file_name", requires_xcodebuild: true do
        options = {
          project: "./scan/examples/standard/app.xcodeproj",
          output_types: 'junit',
          custom_report_file_name: 'report.xml'
        }
        expect(FastlaneCore::UI).not_to(receive(:user_error!))
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
      end
    end

    describe "value coercion" do
      it "coerces only_testing to be an array", requires_xcodebuild: true do
        options = {
          project: "./scan/examples/standard/app.xcodeproj",
          only_testing: "Bundle/SuiteA"
        }
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        expect(Scan.config[:only_testing]).to eq(["Bundle/SuiteA"])
      end

      it "coerces skip_testing to be an array", requires_xcodebuild: true do
        options = {
          project: "./scan/examples/standard/app.xcodeproj",
          skip_testing: "Bundle/SuiteA,Bundle/SuiteB"
        }
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        expect(Scan.config[:skip_testing]).to eq(["Bundle/SuiteA", "Bundle/SuiteB"])
      end

      it "leaves skip_testing as an array", requires_xcodebuild: true do
        options = {
          project: "./scan/examples/standard/app.xcodeproj",
          skip_testing: ["Bundle/SuiteA", "Bundle/SuiteB"]
        }
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        expect(Scan.config[:skip_testing]).to eq(["Bundle/SuiteA", "Bundle/SuiteB"])
      end

      it "coerces only_test_configurations to be an array", requires_xcodebuild: true do
        options = {
          project: "./scan/examples/standard/app.xcodeproj",
          only_test_configurations: "ConfigurationA"
        }
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        expect(Scan.config[:only_test_configurations]).to eq(["ConfigurationA"])
      end

      it "coerces skip_test_configurations to be an array", requires_xcodebuild: true do
        options = {
          project: "./scan/examples/standard/app.xcodeproj",
          skip_test_configurations: "ConfigurationA,ConfigurationB"
        }
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        expect(Scan.config[:skip_test_configurations]).to eq(["ConfigurationA", "ConfigurationB"])
      end

      it "leaves skip_test_configurations as an array", requires_xcodebuild: true do
        options = {
          project: "./scan/examples/standard/app.xcodeproj",
          skip_test_configurations: ["ConfigurationA", "ConfigurationB"]
        }
        Scan.config = FastlaneCore::Configuration.create(Scan::Options.available_options, options)
        expect(Scan.config[:skip_test_configurations]).to eq(["ConfigurationA", "ConfigurationB"])
      end
    end

    describe "device selection from :destination" do
      def make_sim(name, udid, os_version)
        FastlaneCore::DeviceManager::Device.new(name: name, udid: udid, os_type: 'iOS', os_version: os_version, state: 'Shutdown', is_simulator: true)
      end

      let(:sim_old) { make_sim('iPhone 17', 'AAAAAAAA-0000-0000-0000-000000000000', '18.4') }
      let(:sim_new) { make_sim('iPhone 17', 'BBBBBBBB-0000-0000-0000-000000000000', '26.1') }
      let(:sim_other) { make_sim('iPhone 16 Pro', 'CCCCCCCC-0000-0000-0000-000000000000', '18.4') }

      def detect_with(options)
        Scan.config = FastlaneCore::Configuration.create(
          Scan::Options.available_options,
          { project: "./scan/examples/standard/app.xcodeproj", scheme: "app", deployment_target_version: "9.0" }.merge(options)
        )
        Scan.devices
      end

      before do
        allow(FastlaneCore::DeviceManager).to receive(:simulators).and_return([sim_other, sim_old, sim_new])
        allow(Scan::DetectValues).to receive(:default_os_version).and_return(Gem::Version.new('26.1'))
      end

      it "uses the simulator from destination alone", requires_xcodebuild: true do
        devices = detect_with(destination: "platform=iOS Simulator,name=iPhone 17,OS=18.4")
        expect(devices).to eq([sim_old])
      end

      it "uses the highest OS when destination has a name without OS", requires_xcodebuild: true do
        devices = detect_with(destination: "platform=iOS Simulator,name=iPhone 17")
        expect(devices).to eq([sim_new])
      end

      it "selects by UDID when destination has an id, even if the name exists on several runtimes", requires_xcodebuild: true do
        devices = detect_with(destination: "platform=iOS Simulator,id=#{sim_old.udid}")
        expect(devices).to eq([sim_old])
      end

      it "prefers id over name when both are present", requires_xcodebuild: true do
        devices = detect_with(destination: "platform=iOS Simulator,name=iPhone 16 Pro,id=#{sim_old.udid}")
        expect(devices).to eq([sim_old])
      end

      it "treats a non-numeric OS like no OS", requires_xcodebuild: true do
        expect(FastlaneCore::UI).not_to(receive(:test_failure!))
        devices = detect_with(destination: "platform=iOS Simulator,name=iPhone 17,OS=latest", ensure_devices_found: true)
        expect(devices).to eq([sim_new])
      end

      it "ignores destinations that are not simulators", requires_xcodebuild: true do
        expect(FastlaneCore::UI).not_to(receive(:important))
        devices = detect_with(device: "iPhone 16 Pro", destination: "platform=iOS,name=iPhone 17")
        expect(devices).to eq([sim_other])
      end

      it "skips destination parts without '='", requires_xcodebuild: true do
        devices = detect_with(destination: "platform=iOS Simulator,name=iPhone 17,OS=18.4,foo")
        expect(devices).to eq([sim_old])
      end

      it "fails for an unknown id when ensure_devices_found is set", requires_xcodebuild: true do
        expect(FastlaneCore::UI).to receive(:test_failure!).with(/UDID 'UNKNOWN'/).and_raise(FastlaneCore::Interface::FastlaneTestFailure.new("x"))
        expect do
          detect_with(destination: "platform=iOS Simulator,id=UNKNOWN", ensure_devices_found: true)
        end.to raise_error(FastlaneCore::Interface::FastlaneTestFailure)
      end

      it "uses device alone", requires_xcodebuild: true do
        devices = detect_with(device: "iPhone 16 Pro")
        expect(devices).to eq([sim_other])
      end

      it "prefers device over destination and warns", requires_xcodebuild: true do
        expect(FastlaneCore::UI).to receive(:important).with(/Both `device\(s\)` and `destination` provided/)
        devices = detect_with(device: "iPhone 16 Pro", destination: "platform=iOS Simulator,name=iPhone 17,OS=18.4")
        expect(devices).to eq([sim_other])
      end

      it "does not warn when both are provided but destination is not a simulator", requires_xcodebuild: true do
        expect(FastlaneCore::UI).not_to(receive(:important))
        detect_with(device: "iPhone 16 Pro", destination: "platform=macOS")
      end

      it "falls back to the default simulator when neither is provided", requires_xcodebuild: true do
        devices = detect_with({})
        expect(devices.count).to eq(1)
      end

      context "on a host with no simulators" do
        before do
          allow(FastlaneCore::DeviceManager).to receive(:simulators).and_return([])
        end

        it "tests on a device destination", requires_xcodebuild: true do
          expect(detect_with(destination: "platform=iOS,id=00008110-0000000000000000")).to be_nil
          expect(Scan.config[:destination]).to eq("platform=iOS,id=00008110-0000000000000000")
        end

        it "builds for a generic device destination", requires_xcodebuild: true do
          expect(detect_with(destination: "generic/platform=iOS", build_for_testing: true)).to be_nil
        end

        it "still needs a simulator for a generic simulator destination", requires_xcodebuild: true do
          expect do
            detect_with(destination: "generic/platform=iOS Simulator")
          end.to raise_error(FastlaneCore::Interface::FastlaneError, /No simulators found/)
        end

        it "says the simulator options are ignored", requires_xcodebuild: true do
          expect(FastlaneCore::UI).to receive(:important).with("Ignoring `reset_simulator`: `destination` has no simulator")
          detect_with(destination: "platform=iOS,id=00008110-0000000000000000", reset_simulator: true)
        end
      end
    end
  end
end

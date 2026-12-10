describe Gym do
  before do
    fake_out_build_settings(GYM_BUILD_SETTINGS)
  end

  before(:all) do
    options = { project: "./gym/examples/multipleSchemes/Example.xcodeproj" }
    @config = FastlaneCore::Configuration.create(Gym::Options.available_options, options)
    @project = FastlaneCore::Project.new(@config)

    @output = %(
2015-12-15 13:00:57.177 xcodebuild[81544:4350404] [MT] IDEDistribution: -[IDEDistributionLogging _createLoggingBundleAtPath:]: Created bundle at path '/var/folders/88/l77k840955j0x55fkb3m6cdr0000gn/T/EventLink_2015-12-15_13-00-57.177.xcdistributionlogs'.
2015-12-15 13:00:57.318 xcodebuild[81544:4350404] [MT] IDEDistribution: Failed to generate distribution items with error: Error Domain=DVTMachOErrorDomain Code=0 "Found an unexpected Mach-O header code: 0x72613c21" UserInfo={NSLocalizedDescription=Found an unexpected Mach-O header code: 0x72613c21, NSLocalizedRecoverySuggestion=}
2015-12-15 13:00:57.318 xcodebuild[81544:4350404] [MT] IDEDistribution: Step failed: <IDEDistributionSigningAssetsStep: 0x7f9d94cb55a0>: Error Domain=DVTMachOErrorDomain Code=0 "Found an unexpected Mach-O header code: 0x72613c21" UserInfo={NSLocalizedDescription=Found an unexpected Mach-O header code: 0x72613c21, NSLocalizedRecoverySuggestion=}
%)
  end

  describe Gym::ErrorHandler, requires_xcode: true do
    context "when naming the build log has to read the build settings" do
      # When only exporting with `output_name` given, nothing has read them before the export fails
      let(:project) { FastlaneCore::Project.new(project: "./gym/examples/multipleSchemes/Example.xcodeproj", scheme: "Example") }

      before do
        allow(Gym).to receive(:config).and_return(FastlaneCore::Configuration.create(Gym::Options.available_options, { scheme: "Example", output_name: "App", buildlog_path: Dir.mktmpdir }))
        allow(Gym).to receive(:project).and_return(project)
        allow(project).to receive(:build_settings).and_raise(FastlaneCore::Interface::FastlaneDependencyCausedException, "xcodebuild -showBuildSettings timed out")
      end

      it "still reports the package failure when fetching them times out" do
        expect(UI).to receive(:build_failure!).with("Error packaging up the application", error_info: @output)
        Gym::ErrorHandler.handle_package_error(@output)
      end
    end

    context "when the SDK can't be read from the build settings" do
      let(:project) { FastlaneCore::Project.new(project: "./gym/examples/multipleSchemes/Example.xcodeproj", disallow_xcodebuild_settings_lookup: true) }

      before do
        allow(Gym).to receive(:config).and_return(FastlaneCore::Configuration.create(Gym::Options.available_options, {}))
        allow(Gym).to receive(:project).and_return(project)
        allow(Gym::BuildCommandGenerator).to receive(:xcodebuild_log_path).and_return("missing.log")
        expect(FastlaneCore::Project).not_to receive(:run_command)
      end

      it "still reports the build failure when fetching build settings is disallowed" do
        expect(UI).to receive(:build_failure!).with("Error building the application - see the log above", error_info: @output)
        Gym::ErrorHandler.handle_build_error(@output)
      end

      it "still reports the package failure when fetching build settings is disallowed" do
        expect(UI).to receive(:build_failure!).with("Error packaging up the application", error_info: @output)
        Gym::ErrorHandler.handle_package_error(@output)
      end

      it "still reports the build failure when fetching build settings times out" do
        allow(project).to receive(:build_settings).and_raise(FastlaneCore::Interface::FastlaneDependencyCausedException, "xcodebuild -showBuildSettings timed out")

        expect(UI).to receive(:build_failure!).with("Error building the application - see the log above", error_info: @output)
        Gym::ErrorHandler.handle_build_error(@output)
      end
    end
  end

  describe Gym::ErrorHandler, requires_xcodebuild: true do
    before(:each) { Gym.config = @config }

    def mock_gym_path(content)
      log_path = "log_path"
      allow(File).to receive(:exist?).and_call_original
      expect(File).to receive(:exist?).with(log_path).and_return(true)
      allow(Gym::BuildCommandGenerator).to receive(:xcodebuild_log_path).and_return(log_path)
      expect(File).to receive(:read).with(log_path).and_return(content)
    end

    it "raises build error with error_info" do
      mock_gym_path(@output)
      expect(UI).to receive(:build_failure!).with("Error building the application - see the log above", error_info: @output)
      Gym::ErrorHandler.handle_build_error(@output)
    end

    it "raises package error with error_info" do
      mock_gym_path(@output)
      expect(UI).to receive(:build_failure!).with("Error packaging up the application", error_info: @output)
      Gym::ErrorHandler.handle_package_error(@output)
    end

    it "prints the last few lines of the raw output, as `xcpretty` doesn't render all error messages correctly" do
      code_signing_output = @output + %(
SetMode u+w,go-w,a+rX /Users/fkrause/Library/Developer/Xcode/DerivedData/Themoji-aanbocksacwzrydzjzjvnfrcqibb/Build/Intermediates.noindex/ArchiveIntermediates/Themoji/IntermediateBuildFilesPath/UninstalledProducts/iphoneos/Pods_Themoji.framework
    cd /Users/fkrause/Developer/hacking/themoji/Pods
    /bin/chmod -RH u+w,go-w,a+rX /Users/fkrause/Library/Developer/Xcode/DerivedData/Themoji-aanbocksacwzrydzjzjvnfrcqibb/Build/Intermediates.noindex/ArchiveIntermediates/Themoji/IntermediateBuildFilesPath/UninstalledProducts/iphoneos/Pods_Themoji.framework

=== BUILD TARGET Themoji OF PROJECT Themoji WITH CONFIGURATION Release ===

Check dependencies
No profile for team 'N8X438SEU2' matching 'match AppStore me.themoji.app.beta' found:  Xcode couldn't find any provisioning profiles matching 'N8X438SEU2/match AppStore me.themoji.app.beta'. Install the profile (by dragging and dropping it onto Xcode's dock item) or select a different one in the General tab of the target editor.
Code signing is required for product type 'Application' in SDK 'iOS 11.0'
)
      mock_gym_path(code_signing_output)
      expect(UI).to receive(:build_failure!).with("Error building the application - see the log above", error_info: code_signing_output)
      expect(UI).to receive(:command_output).with("No profile for team 'N8X438SEU2' matching 'match AppStore me.themoji.app.beta' found:  Xcode couldn't find any provisioning profiles matching 'N8X438SEU2/match AppStore me.themoji.app.beta'. " \
        "Install the profile (by dragging and dropping it onto Xcode's dock item) or select a different one in the General tab of the target editor.")
      expect(UI).to receive(:command_output).with("Code signing is required for product type 'Application' in SDK 'iOS 11.0'")
      expect(UI).to receive(:command_output).at_least(:once) # as this is called multiple times before

      Gym::ErrorHandler.handle_build_error(code_signing_output)
    end

    it "prints the error even if it's not in the last 5 lines" do
      buried_error_output = "error: buried here\n" + (1..10).map { |i| "warning #{i}" }.join("\n")
      mock_gym_path(buried_error_output)

      expect(UI).to receive(:command_output).with("error: buried here")
      expect(UI).to receive(:command_output).at_least(5).times
      expect(UI).to receive(:build_failure!)

      Gym::ErrorHandler.handle_build_error(buried_error_output)
    end

    it "prints mismatch between the export_method and the selected profiles only once" do
      mock_gym_path(@output)
      expect(UI).to receive(:build_failure!).with("Error building the application - see the log above", error_info: @output)

      Gym.config[:export_method] = 'app-store-connect'
      Gym.config[:export_options][:provisioningProfiles] = {
        'com.sample.app' => 'In House Ad Hoc'
      }

      expect(UI).to receive(:error).with(/There seems to be a mismatch between/).once
      allow(UI).to receive(:error)

      Gym::ErrorHandler.handle_build_error(@output)
    end

    it "does not print mismatch for an Xcode 16 export method and a profile named after its old name" do
      mock_gym_path(@output)
      expect(UI).to receive(:build_failure!).with("Error building the application - see the log above", error_info: @output)

      Gym.config[:export_method] = 'release-testing'
      Gym.config[:export_options][:provisioningProfiles] = {
        'com.sample.app' => 'match AdHoc com.sample.app'
      }

      expect(UI).to receive(:error).with(/There seems to be a mismatch between/).never
      allow(UI).to receive(:error)

      Gym::ErrorHandler.handle_build_error(@output)
    end

    it "warns about the Xcode 16 export method debugging as about development" do
      mock_gym_path(@output)
      expect(UI).to receive(:build_failure!).with("Error building the application - see the log above", error_info: @output)

      Gym.config[:export_method] = 'debugging'

      expect(UI).to receive(:error).with("Your `export_method` in gym is defined as `debugging`")
      allow(UI).to receive(:error)

      Gym::ErrorHandler.handle_build_error(@output)
    end

    it "does not print mismatch if the export_method and the selected profiles matched" do
      mock_gym_path(@output)
      expect(UI).to receive(:build_failure!).with("Error building the application - see the log above", error_info: @output)

      Gym.config[:export_method] = 'enterprise'
      Gym.config[:export_options][:provisioningProfiles] = {
        'com.sample.app' => 'In House Ad Hoc' # `enterprise` take precedence over `ad-hoc`
      }

      expect(UI).to receive(:error).with(/There seems to be a mismatch between/).never
      allow(UI).to receive(:error)

      Gym::ErrorHandler.handle_build_error(@output)
    end
  end
end

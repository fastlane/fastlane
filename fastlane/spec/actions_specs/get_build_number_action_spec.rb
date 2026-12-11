describe Fastlane do
  describe Fastlane::FastFile do
    describe "Get Build Number Integration" do
      require 'shellwords'

      it "gets the build number of the Xcode project" do
        Fastlane::FastFile.new.parse("lane :test do
          get_build_number(xcodeproj: '.xcproject')
        end").runner.execute(:test)

        expect(Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::BUILD_NUMBER]).to match(/cd .* && agvtool what-version -terse/)
      end

      it "raises an exception when user passes workspace" do
        expect do
          Fastlane::FastFile.new.parse("lane :test do
            get_build_number(xcodeproj: 'project.xcworkspace')
          end").runner.execute(:test)
        end.to raise_error("Please pass the path to the project, not the workspace")
      end
    end
  end

  it "rejects an empty project path" do
    option = Fastlane::Actions::GetBuildNumberAction.available_options.find { |item| item.key == :xcodeproj }
    expect { option.verify!("") }.to raise_error(FastlaneCore::Interface::FastlaneError, "The path is empty")
  end

  it "accepts a project with spaces under the home directory" do
    Dir.mktmpdir do |home|
      FastlaneSpec::Env.with_env_values("HOME" => home) do
        FileUtils.mkdir(File.join(home, "My App.xcodeproj"))
        option = Fastlane::Actions::GetBuildNumberAction.available_options.find { |item| item.key == :xcodeproj }
        expect { option.verify!("~/My App.xcodeproj") }.not_to raise_error
      end
    end
  end
end

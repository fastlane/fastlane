describe Fastlane do
  describe Fastlane::FastFile do
    describe "apteligent" do
      it "raises an error if no dsym source has been found" do
        expect do
          ENV['DSYM_OUTPUT_PATH'] = nil
          ENV['DSYM_ZIP_PATH'] = nil
          Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::DSYM_OUTPUT_PATH] = nil
          Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::DSYM_ZIP_PATH] = nil

          Fastlane::Actions::ApteligentAction.dsym_path(params: nil)
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it "mandatory options are used correctly" do
        ENV['DSYM_OUTPUT_PATH'] = nil
        ENV['DSYM_ZIP_PATH'] = nil
        Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::DSYM_OUTPUT_PATH] = nil
        Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::DSYM_ZIP_PATH] = nil

        dsym_path = File.expand_path('./fastlane/spec/fixtures/dSYM/Themoji.dSYM.zip')
        result = Fastlane::FastFile.new.parse("lane :test do
          apteligent(dsym: '#{dsym_path}',app_id: '123',api_key: 'abc')
        end").runner.execute(:test)

        expect(result).to include("https://api.crittercism.com/api_beta/dsym/123")
        expect(result).to include("-F dsym=@#{dsym_path.shellescape}")
        expect(result).to include("-F key=abc")
      end

      it "is deprecated because the service was retired" do
        expect(Fastlane::Actions.is_deprecated?(Fastlane::Actions::ApteligentAction)).to eq(true)
        expect(Fastlane::Actions::ApteligentAction.deprecated_notes).to include("stopped selling Apteligent")
      end
    end
  end

  it "rejects an empty dSYM path before checking the working directory" do
    expect { Fastlane::Actions::ApteligentAction.dsym_path(dsym: "") }.to raise_error(FastlaneCore::Interface::FastlaneError, "The path is empty")
  end

  it "resolves a dSYM with spaces before building the upload form" do
    Dir.mktmpdir do |home|
      FastlaneSpec::Env.with_env_values("HOME" => home) do
        path = File.join(home, "My App.dSYM.zip")
        FileUtils.touch(path)
        options = Fastlane::Actions::ApteligentAction.upload_options(dsym: "~/My App.dSYM.zip", api_key: "example")
        expect(Shellwords.split(options.join(" "))).to include("dsym=@#{path}")
      end
    end
  end
end

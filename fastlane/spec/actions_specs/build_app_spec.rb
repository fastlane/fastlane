describe Fastlane do
  describe Fastlane::FastFile do
    describe "build_app" do
      let(:manager) { instance_double(Gym::Manager, build_time: 42.5) }

      before do
        require 'gym'
        allow(Gym::Manager).to receive(:new).and_return(manager)
      end

      it "puts the build time in the lane context" do
        expect(manager).to receive(:work).and_return("/tmp/App.app")
        allow(Gym::BuildCommandGenerator).to receive(:archive_path).and_return("/tmp/App.xcarchive")

        Fastlane::Actions::BuildAppAction.run({})

        expect(Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::GYM_BUILD_TIME]).to eq(42.5)
      end

      it "keeps the profile named after the old name of an Xcode 16 export method over the match one" do
        allow(manager).to receive(:work).and_return(nil)
        Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::MATCH_PROVISIONING_PROFILE_MAPPING] = { "com.example.app" => "match AppStore com.example.app" }
        values = { skip_archive: true, export_method: "release-testing", export_options: { provisioningProfiles: { "com.example.app" => "match AdHoc com.example.app" } } }

        Fastlane::Actions::BuildAppAction.run(values)

        expect(values[:export_options][:provisioningProfiles]).to eq({ "com.example.app": "match AdHoc com.example.app" })
      end

      it "puts the build time in the lane context when gym only builds (skip_archive)" do
        expect(manager).to receive(:work).and_return(nil)

        Fastlane::Actions::BuildAppAction.run({ skip_archive: true })

        expect(Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::GYM_BUILD_TIME]).to eq(42.5)
      end
    end
  end
end

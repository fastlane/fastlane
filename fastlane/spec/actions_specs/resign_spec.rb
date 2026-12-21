describe Fastlane do
  describe Fastlane::FastFile do
    describe "resign" do
      it "passes info_plist_commands to sigh" do
        Dir.mktmpdir do |dir|
          ipa = File.join(dir, "App.ipa")
          profile = File.join(dir, "App.mobileprovision")
          FileUtils.touch([ipa, profile])
          expect(Sigh::Resign).to receive(:resign).with(ipa, "Identity", profile, nil, nil, nil, nil, nil, nil, nil, nil, nil, ["Delete :A", "Set :B c"]).and_return(true)

          Fastlane::FastFile.new.parse("lane :test do
            resign(ipa: '#{ipa}', signing_identity: 'Identity', provisioning_profile: '#{profile}', info_plist_commands: ['Delete :A', 'Set :B c'])
          end").runner.execute(:test)
        end
      end
    end
  end
end

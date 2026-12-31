describe Fastlane do
  describe Fastlane::FastFile do
    describe "get_managed_play_store_publishing_rights" do
      let(:json_key_path) { File.expand_path("./fastlane/spec/fixtures/google_play/google_play.json") }
      let(:json_key_data) { File.open(json_key_path, 'rb').read }
      let(:json_key_client_email) { JSON.parse(json_key_data)['client_email'] }

      describe "without options" do
        before { allow(UI).to receive(:interactive?).and_return(true) }

        it "could not find file" do
          expect(UI).to receive(:important).with("To not be asked about this value, you can specify it using 'json_key'")
          expect(UI).to receive(:input).with(anything).and_return("not_a_file")
          expect(UI).to receive(:user_error!).with(/Could not find service account json file at path*/).and_raise("boom")

          expect do
            Fastlane::FastFile.new.parse("lane :test do
              get_managed_play_store_publishing_rights()
            end").runner.execute(:test)
          end.to raise_error("boom")
        end

        it "found file" do
          expect(UI).to receive(:important).with("To not be asked about this value, you can specify it using 'json_key'").once
          expect(UI).to receive(:input).with(anything).and_return(json_key_path)
          expect(UI).to receive(:important).with("https://play.google.com/apps/publish/delegatePrivateApp?service_account=#{json_key_client_email}&continueUrl=https://fastlane.github.io/managed_google_play-callback/callback.html")

          Fastlane::FastFile.new.parse("lane :test do
            get_managed_play_store_publishing_rights()
          end").runner.execute(:test)
        end
      end

      describe "without options in non-interactive mode" do
        it "names both options" do
          allow(UI).to receive(:interactive?).and_return(false)

          expect do
            Fastlane::FastFile.new.parse("lane :test do
              get_managed_play_store_publishing_rights()
            end").runner.execute(:test)
          end.to raise_error(FastlaneCore::Interface::FastlaneError, /:json_key or :json_key_data/)
        end
      end

      describe "with options" do
        it "with :json_key" do
          expect(UI).to receive(:important).with("https://play.google.com/apps/publish/delegatePrivateApp?service_account=#{json_key_client_email}&continueUrl=https://fastlane.github.io/managed_google_play-callback/callback.html")

          Fastlane::FastFile.new.parse("lane :test do
            get_managed_play_store_publishing_rights(
              json_key: '#{json_key_path}'
            )
          end").runner.execute(:test)
        end

        it "closes the :json_key file" do
          Dir.mktmpdir do |dir|
            path = File.join(dir, "key.json")
            FileUtils.cp(json_key_path, path)
            Fastlane::FastFile.new.parse("lane :test do
              get_managed_play_store_publishing_rights(json_key: '#{path}')
            end").runner.execute(:test)

            expect(ObjectSpace.each_object(File).reject(&:closed?).map(&:path)).not_to include(path)
          end
        end

        it "with :json_key_data" do
          expect(UI).to receive(:important).with("https://play.google.com/apps/publish/delegatePrivateApp?service_account=#{json_key_client_email}&continueUrl=https://fastlane.github.io/managed_google_play-callback/callback.html")

          Fastlane::FastFile.new.parse("lane :test do
            get_managed_play_store_publishing_rights(
              json_key_data: '#{json_key_data}'
            )
          end").runner.execute(:test)
        end
      end
    end
  end
end

require 'artifactory'

describe Fastlane do
  describe Fastlane::FastFile do
    describe "artifactory" do
      it "Call the artifactory plugin with 'username' and 'password' " do
        result = Fastlane::FastFile.new.parse("lane :test do
            artifactory(username:'username', password: 'password', endpoint: 'artifactory.example.com', file: 'file.txt', repo: '/file.txt')
          end").runner.execute(:test)

        expect(result).to be true
      end

      it "Call the artifactory plugin with 'api_key' " do
        result = Fastlane::FastFile.new.parse("lane :test do
            artifactory(api_key:'MY_API_KEY', endpoint: 'artifactory.example.com', file: 'file.txt', repo: '/file.txt')
          end").runner.execute(:test)

        expect(result).to be true
      end

      it "Require 'username' or 'api_key' parameter" do
        expect do
          Fastlane::FastFile.new.parse("lane :test do
              artifactory(endpoint: 'artifactory.example.com', file: 'file.txt', repo: '/file.txt')
          end").runner.execute(:test)
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it "Require 'password' if 'username' is provided" do
        expect do
          Fastlane::FastFile.new.parse("lane :test do
              artifactory(username:'username', endpoint: 'artifactory.example.com', file: 'file.txt', repo: '/file.txt')
            end").runner.execute(:test)
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it "Require 'username' if 'password' is provided" do
        expect do
          Fastlane::FastFile.new.parse("lane :test do
              artifactory(username:'username', endpoint: 'artifactory.example.com', file: 'file.txt', repo: '/file.txt')
          end").runner.execute(:test)
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it "Passes the connection options to the client" do
        expected = { username: 'username', password: 'password', endpoint: 'artifactory.example.com' }
        expect(Artifactory::Client).to receive(:new).with(hash_including(expected)).twice

        options = expected.merge(file: 'file.txt', repo: 'repo', repo_path: '/file.txt')
        config = FastlaneCore::Configuration.create(Fastlane::Actions::ArtifactoryAction.available_options, options)

        Fastlane::Actions::ArtifactoryAction.connect_to_artifactory(config)
        # A custom action may call the action with a plain hash
        Fastlane::Actions::ArtifactoryAction.connect_to_artifactory(options)
      end
    end
  end
end

describe Fastlane do
  describe Fastlane::FastFile do
    describe "get_github_release" do
      before do
        stub_request(:get, "https://api.github.com/repos/fastlane/fastlane/releases").
          with(headers: { 'Host' => 'api.github.com' }).
          to_return(status: 200, body: File.read("./fastlane/spec/fixtures/requests/github_releases.json"), headers: {})
        stub_request(:get, %r{\Ahttps://api\.github\.com/repos/fastlane/fastlane/releases/tags/}).
          to_return(status: 404, body: { message: "Not Found" }.to_json, headers: {})
      end

      it "correctly fetches all the data from GitHub" do
        result = Fastlane::FastFile.new.parse("lane :test do
          get_github_release(url: 'fastlane/fastlane', version: '1.8.0')
        end").runner.execute(:test)

        expect(result['author']['login']).to eq("KrauseFx")
        expect(result['name']).to eq("1.8.0 Switch Lanes & Pass Parameters")
        expect(result['tag_name']).to eq('1.8.0')
      end

      it "finds a release that isn't on the first page of the list" do
        stub_request(:get, "https://api.github.com/repos/fastlane/fastlane/releases/tags/ios%2F1.0.0").
          to_return(status: 200, body: { tag_name: "ios/1.0.0" }.to_json, headers: {})

        result = Fastlane::FastFile.new.parse("lane :test do
          get_github_release(url: 'fastlane/fastlane', version: 'ios/1.0.0')
        end").runner.execute(:test)

        expect(result['tag_name']).to eq('ios/1.0.0')
        expect(Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::GET_GITHUB_RELEASE_INFO]).to eq(result)
        expect(a_request(:get, "https://api.github.com/repos/fastlane/fastlane/releases")).not_to have_been_made
      end

      it "returns nil if release can't be found" do
        result = Fastlane::FastFile.new.parse("lane :test do
          get_github_release(url: 'fastlane/fastlane', version: 'notExistent')
        end").runner.execute(:test)

        expect(result).to eq(nil)
      end
    end
  end
end

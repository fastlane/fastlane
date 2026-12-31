describe Fastlane do
  describe Fastlane::FastFile do
    describe "commit_github_file" do
      let(:response_body) { File.read("./fastlane/spec/fixtures/requests/github_create_file_response.json") }

      context 'successful' do
        before do
          stub_request(:put, "https://api.github.com/repos/fastlane/fastlane/contents/test/assets/TEST_FILE.md").
            with(body: "{\"path\":\"/test/assets/TEST_FILE.md\",\"message\":\"Add my new file\",\"content\":\"dGVzdA==\\n\",\"branch\":\"master\"}",
              headers: {
                'Authorization' => 'Basic MTIzNDVhYmNkZQ==',
                'Host' => 'api.github.com',
                'User-Agent' => 'fastlane-github_api'
              }).
            to_return(status: 200, body: response_body, headers: {})
        end

        it 'correctly submits to github' do
          current_dir = Dir.pwd
          path = "test/assets/TEST_FILE.md"
          file = "#{current_dir}/fastlane/#{path}"
          content = 'test'
          allow(File).to receive(:exist?).with(file).and_return(true).at_least(:once)
          allow(File).to receive(:exist?).and_return(:default)
          allow(File).to receive(:read).and_call_original
          allow(File).to receive(:read).with(file).and_return(content)

          result = Fastlane::FastFile.new.parse("
            lane :test do
              commit_github_file(
                api_token: '12345abcde',
                repository_name: 'fastlane/fastlane',
                message: 'Add my new file',
                path: '#{path}'
              )
            end
          ").runner.execute(:test)

          expect(result['content']['url']).to eq('https://api.github.com/repos/fastlane/fastlane/contents/TEST_FILE.md?ref=test-branch')
          expect(result['commit']['sha']).to eq('faa361b0c282fca74e2170bcb4ac3ec577fd2922')
        end
      end

      it 'closes the file' do
        stub_request(:put, %r{\Ahttps://api\.github\.com/repos/fastlane/fastlane/contents/}).to_return(status: 200, body: response_body)

        Dir.mktmpdir do |dir|
          path = File.join(dir, 'TEST_FILE.md')
          File.write(path, 'test')
          Fastlane::FastFile.new.parse("lane :test do
            commit_github_file(api_token: '12345abcde', repository_name: 'fastlane/fastlane', message: 'Add my new file', path: '#{path}')
          end").runner.execute(:test)

          expect(ObjectSpace.each_object(File).reject(&:closed?).map(&:path)).not_to include(path)
        end
      end
    end
  end
end

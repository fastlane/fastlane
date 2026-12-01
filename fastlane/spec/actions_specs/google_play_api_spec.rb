describe Fastlane do
  describe Fastlane::FastFile do
    describe "google_play_api" do
      let(:api) { "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.example" }
      let(:json) { { 'Content-Type' => 'application/json' } }
      let(:key) { File.expand_path("supply/spec/fixtures/sample-service-account.json") }

      before do
        stub_request(:post, "https://www.googleapis.com/oauth2/v4/token")
          .to_return(status: 200, body: '{"access_token":"a-token","expires_in":3600}', headers: json)
      end

      it "returns the parsed response" do
        stub_request(:get, "#{api}/edits/1/tracks")
          .with(headers: { 'Authorization' => 'Bearer a-token' })
          .to_return(status: 200, body: '{"tracks":[{"track":"internal"}]}', headers: json)

        result = Fastlane::FastFile.new.parse("lane :test do
          google_play_api(path: '/androidpublisher/v3/applications/com.example/edits/1/tracks', json_key: '#{key}')
        end").runner.execute(:test)

        expect(result).to eq({ status: 200, body: '{"tracks":[{"track":"internal"}]}', json: { 'tracks' => [{ 'track' => 'internal' }] } })
      end

      it "sends a Hash body as JSON" do
        stub = stub_request(:put, "#{api}/edits/1/tracks/beta")
               .with(body: '{"track":"beta","releases":[]}', headers: { 'Content-Type' => 'application/json' })
               .to_return(status: 200, body: '{"track":"beta"}', headers: json)

        Fastlane::FastFile.new.parse("lane :test do
          google_play_api(http_method: 'PUT', path: '/androidpublisher/v3/applications/com.example/edits/1/tracks/beta',
                          body: { track: 'beta', releases: [] }, json_key: '#{key}')
        end").runner.execute(:test)

        expect(stub).to have_been_requested
      end

      it "fails the lane with Google's error" do
        stub_request(:get, "#{api}/edits/9").to_return(status: 404, body: '{"error":{"code":404,"message":"No edit with id 9."}}', headers: json)

        expect do
          Fastlane::FastFile.new.parse("lane :test do
            google_play_api(path: '/androidpublisher/v3/applications/com.example/edits/9', json_key: '#{key}')
          end").runner.execute(:test)
        end.to raise_error(FastlaneCore::Interface::FastlaneError, /No edit with id 9/)
      end

      it "passes an error status to its error handler instead of failing" do
        stub_request(:get, "#{api}/edits/9").to_return(status: 404, body: '{"error":{"code":404,"message":"No edit with id 9."}}', headers: json)
        handled = nil
        Fastlane::Actions::GooglePlayApiAction.run(
          FastlaneCore::Configuration.create(Fastlane::Actions::GooglePlayApiAction.available_options,
                                             path: '/androidpublisher/v3/applications/com.example/edits/9', json_key: key,
                                             error_handlers: { 404 => proc { |result| handled = result } })
        )

        expect(handled[:status]).to eq(404)
        expect(handled[:json]['error']['message']).to eq('No edit with id 9.')
      end

      it "passes an error status inside an edit to its error handler, and deletes the edit" do
        stub_request(:post, "#{api}/edits").to_return(status: 200, body: '{"id":"42"}', headers: json)
        stub_request(:get, "#{api}/edits/42/tracks/beta").to_return(status: 404, body: '{"error":{"message":"No track."}}', headers: json)
        close = stub_request(:delete, "#{api}/edits/42").to_return(status: 204, body: '')
        handled = nil
        Fastlane::Actions::GooglePlayApiAction.run(
          FastlaneCore::Configuration.create(Fastlane::Actions::GooglePlayApiAction.available_options,
                                             path: '/androidpublisher/v3/applications/com.example/edits/{edit}/tracks/beta', edit: true, json_key: key,
                                             error_handlers: { 404 => proc { |result| handled = result } })
        )

        expect(handled[:status]).to eq(404)
        expect(close).to have_been_requested.once
      end

      it "passes a failure to open the edit to its error handler" do
        stub_request(:post, "#{api}/edits").to_return(status: 403, body: '{"error":{"message":"No access."}}', headers: json)
        handled = nil
        Fastlane::Actions::GooglePlayApiAction.run(
          FastlaneCore::Configuration.create(Fastlane::Actions::GooglePlayApiAction.available_options,
                                             path: '/androidpublisher/v3/applications/com.example/edits/{edit}/tracks/beta', edit: true, json_key: key,
                                             error_handlers: { 403 => proc { |result| handled = result } })
        )

        expect(handled[:status]).to eq(403)
      end

      describe "with a block" do
        let(:open) { stub_request(:post, "#{api}/edits").to_return(status: 200, body: '{"id":"42"}', headers: json) }
        let(:close) { stub_request(:delete, "#{api}/edits/42").to_return(status: 204, body: '') }

        def lane(body)
          Fastlane::FastFile.new.parse("lane :test do
            google_play_api(path: '/androidpublisher/v3/applications/com.example/edits/{edit}', edit: true, json_key: '#{key}') do |edit|
              #{body}
            end
          end").runner.execute(:test)
        end

        it "sends the block's requests in one edit, deletes it, and returns the block's value" do
          open
          close
          stub_request(:get, "#{api}/edits/42/tracks/production").to_return(status: 200, body: '{"releases":[{"status":"completed"}]}', headers: json)
          stub_request(:get, "#{api}/edits/42/listings").to_return(status: 200, body: '{"listings":[]}', headers: json)
          validate = stub_request(:post, "#{api}/edits/42:validate").to_return(status: 200, body: '{"id":"42"}', headers: json)

          result = lane('[edit.get("tracks/production")["releases"], edit.get("listings")["listings"], edit.post(":validate")["id"]]')

          expect(result).to eq([[{ "status" => "completed" }], [], "42"])
          expect(validate).to have_been_requested.once
          expect(open).to have_been_requested.once
          expect(close).to have_been_requested.once
          expect(a_request(:post, "https://www.googleapis.com/oauth2/v4/token")).to have_been_made.once
        end

        it "deletes the edit when a request in the block fails" do
          open
          close
          stub_request(:get, "#{api}/edits/42/tracks/production").to_return(status: 404, body: '{"error":{"message":"No track."}}', headers: json)

          expect { lane('edit.get("tracks/production")') }.to raise_error(FastlaneCore::Interface::FastlaneError, /No track/)
          expect(close).to have_been_requested.once
        end

        it "fails without calling the block when the edit cannot be opened" do
          stub_request(:post, "#{api}/edits").to_return(status: 403, body: '{"error":{"message":"No access."}}', headers: json)

          expect { lane('UI.user_error!("block called")') }.to raise_error(FastlaneCore::Interface::FastlaneError, "Google Api Error: 403 - No access.")
        end

        it "needs edit: true and a path ending in /edits/{edit}" do
          expect do
            Fastlane::FastFile.new.parse("lane :test do
              google_play_api(path: '/androidpublisher/v3/applications/com.example/edits/{edit}/tracks', edit: true, json_key: '#{key}') { |edit| }
            end").runner.execute(:test)
          end.to raise_error(FastlaneCore::Interface::FastlaneError, %r{path ending in /edits/\{edit\}})
          expect(a_request(:post, "#{api}/edits")).not_to have_been_made
        end
      end

      it "returns an empty body as an empty string and json" do
        stub_request(:delete, "#{api}/edits/9").to_return(status: 204, body: '')

        result = Fastlane::FastFile.new.parse("lane :test do
          google_play_api(http_method: 'DELETE', path: '/androidpublisher/v3/applications/com.example/edits/9', json_key: '#{key}')
        end").runner.execute(:test)

        expect(result).to eq({ status: 204, body: '', json: {} })
      end
    end
  end
end

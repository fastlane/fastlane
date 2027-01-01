require 'fastlane-sirp'

describe Spaceship::TunesClient do
  include_examples "common spaceship login", true

  before do
    # Prevent loading from file saved ssession
    allow_any_instance_of(Spaceship::Client).to receive(:load_session_from_file).and_return(false)
  end

  describe '#login' do
    it 'raises an exception if authentication failed' do
      expect do
        subject.login('bad-username', 'bad-password')
      end.to raise_exception(Spaceship::Client::InvalidUserCredentialsError, "Invalid username and password combination. Used 'bad-username' as the username.")
    end

    it 'names the cached API key when App Store Connect refuses the session after signing in' do
      Dir.mktmpdir do |dir|
        cache = File.join(dir, "spaceship_itc_service_key.txt")
        File.write(cache, "e0abc")
        allow_any_instance_of(Spaceship::Client).to receive(:itc_service_key_path).and_return(cache)
        stub_request(:head, "https://appstoreconnect.apple.com/logout").to_timeout
        stub_request(:get, "https://appstoreconnect.apple.com/olympus/v1/session").to_return(status: 401)

        expect do
          subject.login('spaceship@krausefx.com', 'so_secret')
        end.to raise_exception(Spaceship::UnauthorizedAccessError, /came from the cache at .* and may be stale/)
      end
    end
  end

  describe 'when Apple refuses the sign-in' do
    # signin/complete bodies: the 401 recorded against Apple on 2026-10-01, the 403s reported in #14387 (2019)
    def stub_sign_in(status, body, content_type: 'application/json')
      stub_request(:post, "https://idmsa.apple.com/appleauth/auth/signin/complete?isRememberMeEnabled=false").
        to_return(status: status, body: body, headers: { 'Content-Type' => content_type })
    end

    it 'reports a wrong password as invalid credentials' do
      sign_in = stub_sign_in(401, TunesStubbing.itc_read_fixture_file('signin_wrong_password.json'))

      expect do
        subject.login('spaceship@krausefx.com', 'so_secret')
      end.to raise_exception(Spaceship::InvalidUserCredentialsError, "Invalid username and password combination. Used 'spaceship@krausefx.com' as the username.")
      expect(sign_in).to have_been_requested.once
    end

    {
      'signin_refused_locked.json' => "This Apple ID has been locked for security reasons. Visit iForgot to reset your account (https://iforgot.apple.com). (-20209)",
      'signin_refused_20751.json' => "Your Apple ID or password was incorrect. (-20751)"
    }.each do |fixture, apple_says|
      it "shows what Apple answered in #{fixture}, and does not send the sign-in again" do
        sign_in = stub_sign_in(403, TunesStubbing.itc_read_fixture_file(fixture))

        expect do
          subject.login('spaceship@krausefx.com', 'so_secret')
        end.to raise_exception(Spaceship::UnexpectedResponse) { |error|
          expect(error.preferred_error_info).to eq(["Apple provided the following error info:", apple_says])
        }
        expect(sign_in).to have_been_requested.once
      end
    end

    it 'still retries a 403 that says nothing' do
      sign_in = stub_sign_in(403, "<html>Access Denied</html>", content_type: 'text/html')

      expect do
        subject.login('spaceship@krausefx.com', 'so_secret')
      end.to raise_exception(Spaceship::AccessForbiddenError)
      expect(sign_in).to have_been_requested.times(5)
    end
  end

  describe 'client' do
    it 'exposes the session cookie' do
      begin
        subject.login('bad-username', 'bad-password')
      rescue Spaceship::Client::InvalidUserCredentialsError
        expect(subject.cookie).to eq('session=invalid')
      end
    end
  end

  describe 'exception if Apple ID & Privacy not acknowledged' do
    subject { Spaceship::Tunes.client }
    let(:username) { 'spaceship@krausefx.com' }
    let(:password) { 'so_secret' }

    before(:each) do
      # Don't need to test hashcash here
      allow_any_instance_of(Spaceship::Client).to receive(:fetch_hashcash)

      # These examples count requests, and one of the requests used to be
      # Client#itc_service_key fetching the widget key. That method caches to a
      # fixed path in /tmp, so the count depended on whether the file happened
      # to exist: cold, the fetch ran and the count was two; warm, it did not
      # and the third stubbed request was never reached, so nothing was raised.
      # spaceship/spec/spec_helper.rb used to delete the file around every
      # example to force it cold, which works in one process and races in
      # several. Answer the key directly so the count is the same
      # either way. See fastlane#30184.
      allow_any_instance_of(Spaceship::Client).to receive(:itc_service_key).and_return("e0abc")
    end

    it 'has authType is sa' do
      expect_any_instance_of(Spaceship::Client).to receive(:request).once.and_call_original

      response_second = double
      allow(response_second).to receive(:status).and_return(412)
      allow(response_second).to receive(:body).and_return({ "authType" => "sa" })
      expect_any_instance_of(Spaceship::Client).to receive(:request).once.and_return(response_second)

      expect do
        Spaceship::Tunes.login(username, password)
      end.to raise_exception(Spaceship::AppleIDAndPrivacyAcknowledgementNeeded, "Need to acknowledge to Apple's Apple ID and Privacy statement. Please manually log into https://appleid.apple.com (or https://appstoreconnect.apple.com) to acknowledge the statement. " \
                             "Your account might also be asked to upgrade to 2FA. Set SPACESHIP_SKIP_2FA_UPGRADE=1 for fastlane to automatically bypass 2FA upgrade if possible.")
    end

    it 'has authType of hsa' do
      expect_any_instance_of(Spaceship::Client).to receive(:request).once.and_call_original

      response_second = double
      allow(response_second).to receive(:status).and_return(412)
      allow(response_second).to receive(:body).and_return({ "authType" => "hsa" })
      expect_any_instance_of(Spaceship::Client).to receive(:request).once.and_return(response_second)

      expect do
        Spaceship::Tunes.login(username, password)
      end.to raise_exception(Spaceship::AppleIDAndPrivacyAcknowledgementNeeded, "Need to acknowledge to Apple's Apple ID and Privacy statement. Please manually log into https://appleid.apple.com (or https://appstoreconnect.apple.com) to acknowledge the statement. " \
                             "Your account might also be asked to upgrade to 2FA. Set SPACESHIP_SKIP_2FA_UPGRADE=1 for fastlane to automatically bypass 2FA upgrade if possible.")
    end

    it 'has authType of non-sa' do
      expect_any_instance_of(Spaceship::Client).to receive(:request).once.and_call_original

      response_second = double
      allow(response_second).to receive(:status).and_return(412)
      allow(response_second).to receive(:body).and_return({ "authType" => "hsa" })
      expect_any_instance_of(Spaceship::Client).to receive(:request).once.and_return(response_second)

      expect do
        Spaceship::Tunes.login(username, password)
      end.to raise_exception(Spaceship::AppleIDAndPrivacyAcknowledgementNeeded, "Need to acknowledge to Apple's Apple ID and Privacy statement. Please manually log into https://appleid.apple.com (or https://appstoreconnect.apple.com) to acknowledge the statement. " \
                             "Your account might also be asked to upgrade to 2FA. Set SPACESHIP_SKIP_2FA_UPGRADE=1 for fastlane to automatically bypass 2FA upgrade if possible.")
    end

    it 'has authType of hsa2' do
      expect_any_instance_of(Spaceship::Client).to receive(:request).once.and_call_original

      response_second = double
      allow(response_second).to receive(:status).and_return(412)
      allow(response_second).to receive(:body).and_return({ "authType" => "hsa2" })
      expect_any_instance_of(Spaceship::Client).to receive(:request).once.and_return(response_second)

      expect do
        Spaceship::Tunes.login(username, password)
      end.to raise_exception(Spaceship::AppleIDAndPrivacyAcknowledgementNeeded, "Need to acknowledge to Apple's Apple ID and Privacy statement. Please manually log into https://appleid.apple.com (or https://appstoreconnect.apple.com) to acknowledge the statement. " \
                             "Your account might also be asked to upgrade to 2FA. Set SPACESHIP_SKIP_2FA_UPGRADE=1 for fastlane to automatically bypass 2FA upgrade if possible.")
    end
  end

  describe "Logged in" do
    subject { Spaceship::Tunes.client }
    let(:username) { 'spaceship@krausefx.com' }
    let(:password) { 'so_secret' }

    before do
      Spaceship::Tunes.login(username, password)
    end

    it 'stores the username' do
      expect(subject.user).to eq('spaceship@krausefx.com')
    end

    it "#hostname" do
      expect(subject.class.hostname).to eq('https://appstoreconnect.apple.com/WebObjects/iTunesConnect.woa/')
    end

    describe "#handle_itc_response" do
      it "raises an exception if something goes wrong" do
        data = JSON.parse(TunesStubbing.itc_read_fixture_file('update_app_version_failed.json'))['data']
        expect do
          subject.handle_itc_response(data)
        end.to raise_error("[German]: The App Name you entered has already been used. [English]: The App Name you entered has already been used. You must provide an address line. There are errors on the page and for 2 of your localizations.")
      end

      it "does nothing if everything works as expected and returns the original data" do
        data = JSON.parse(TunesStubbing.itc_read_fixture_file('update_app_version_success.json'))['data']
        expect(subject.handle_itc_response(data)).to eq(data)
      end

      it "identifies try again later responses" do
        data = JSON.parse(TunesStubbing.itc_read_fixture_file('update_app_version_temporarily_unable.json'))['data']
        expect do
          subject.handle_itc_response(data)
        end.to raise_error(Spaceship::TunesClient::ITunesConnectTemporaryError, "We're temporarily unable to save your changes. Please try again later.")
      end
    end

    describe "when a legacy endpoint answers with an error status" do
      let(:app_url) { "https://appstoreconnect.apple.com/WebObjects/iTunesConnect.woa/ra/apps/898536088" }
      let(:not_found_page) { "<html><head><title>404 Not Found</title></head><body><h1>Not Found</h1></body></html>" }
      let(:server_error_page) { "<html><body><h1>Internal Server Error</h1></body></html>" }

      def stub_page(method, url, status, body)
        stub_request(method, url).to_return(status: status, body: body, headers: { 'Content-Type' => 'text/html' })
      end

      it "names the request when the build history of an app is gone" do
        url = "#{app_url}/buildHistory?platform=ios"
        stub_page(:get, url, 404, not_found_page)

        expect do
          subject.all_build_trains(app_id: "898536088")
        end.to raise_error(Spaceship::UnexpectedResponse, "App Store Connect returned 404 for GET #{url}: #{not_found_page}")
      end

      it "names the request when the build history of a train is gone" do
        url = "#{app_url}/trains/1.0/buildHistory?platform=ios"
        stub_page(:get, url, 404, not_found_page)

        expect do
          subject.all_builds_for_train(app_id: "898536088", train: "1.0")
        end.to raise_error(Spaceship::UnexpectedResponse, "App Store Connect returned 404 for GET #{url}: #{not_found_page}")
      end

      it "does not report a failed update as done, and does not send it again" do
        update = stub_page(:post, "#{app_url}/details", 500, server_error_page)

        expect do
          subject.update_app_details!("898536088", {})
        end.to raise_error(Spaceship::UnexpectedResponse, "App Store Connect returned 500 for POST #{app_url}/details: #{server_error_page}")
        expect(update).to have_been_requested.once
      end

      it "raises when the error has no body" do
        url = "#{app_url}/iaps/1194457865"
        stub_page(:delete, url, 404, "")

        expect do
          subject.delete_iap!(app_id: "898536088", purchase_id: "1194457865")
        end.to raise_error(Spaceship::UnexpectedResponse, /returned 404 for DELETE #{Regexp.escape(url)}/)
      end

      it "still lets #build_trains retry an internal server error, wherever the page says so" do
        long_page = "<html><head><style>#{' ' * 2000}</style></head><body><h1>Internal Server Error</h1></body></html>"
        trains = stub_page(:get, "#{app_url}/trains/?testingType=internal", 500, long_page)

        expect do
          subject.build_trains("898536088", "internal")
        end.to raise_error(Spaceship::UnexpectedResponse, /\ATemporary App Store Connect error: App Store Connect returned 500 for GET/)
        expect(trains).to have_been_requested.times(5)
      end

      it "keeps the message of an error sent as JSON" do
        error = { "data" => nil, "messages" => { "error" => ["The app name is already in use."] } }
        stub_request(:post, "#{app_url}/details").to_return(status: 400, body: error.to_json, headers: { 'Content-Type' => 'application/json' })

        expect do
          subject.update_app_details!("898536088", {})
        end.to raise_error(Spaceship::TunesClient::ITunesConnectError, "The app name is already in use.")
      end

      it "leaves the error pages of other services to the caller" do
        url = "https://appstoreconnect.apple.com/olympus/v1/session"
        stub_page(:get, url, 404, not_found_page)

        expect(subject.request(:get, url).status).to eq(404)
      end

      it "still accepts a success without a body" do
        stub_page(:post, "#{app_url}/details", 200, "")

        expect(subject.update_app_details!("898536088", {})).to eq(nil)
      end
    end

    describe "associated to multiple teams" do
      let(:user_details_data) do
        {
          'availableProviders' => [
            { 'name' => 'Tom', 'providerId' => 1234, 'contentProviderPublicId' => '1111-2222-3333-4444' },
            { 'name' => 'Harry', 'providerId' => 5678, 'contentProviderPublicId' => '2222-3333-4444-5555' }
          ],
          'provider' => { 'providerId' => 1234 }
        }
      end

      it "#team_id picks team indicated by the sessionToken if select_team not called" do
        allow(subject).to receive(:user_details_data).and_return(user_details_data)
        expect(subject.team_id).to eq(1234)
      end

      it "returns team_id from legitimate team_name parameter" do
        allow(subject).to receive(:user_details_data).and_return(user_details_data)
        expect(subject.select_team(team_name: 'Harry')).to eq('5678')
      end

      it "returns team_id from team_name when the App Store Connect name has spaces around it" do
        user_details_data['availableProviders'][1]['name'] = ' Harry '
        allow(subject).to receive(:user_details_data).and_return(user_details_data)
        expect(subject.select_team(team_name: 'Harry')).to eq('5678')
      end

      it "returns team_id from environment variable" do
        stub_const('ENV', { 'FASTLANE_ITC_TEAM_NAME' => 'Harry' })
        allow(subject).to receive(:user_details_data).and_return(user_details_data)
        expect(subject.select_team).to eq('5678')
      end
    end

    describe "in-app-purchase methods" do
      before do
        stub_request(:post, "https://appstoreconnect.apple.com/WebObjects/iTunesConnect.woa/ra/apps/123/iaps/abc/submission")
          .and_return(status: 200, body: TunesStubbing.itc_read_fixture_file("iap_submission.json"), headers: { "Content-Type" => "application/json" })
      end

      it "submits an in-app-purchase for review" do
        response = subject.submit_iap!(app_id: "123", purchase_id: "abc")
        # the response does not include any data when it is successful.
        expect(response).to eq(nil)
      end
    end

    describe "iOS app bundle methods" do
      before do
        stub_request(:get, "https://appstoreconnect.apple.com/WebObjects/iTunesConnect.woa/ra/appbundles/metadetail/1234567890")
          .and_return(status: 200, body: TunesStubbing.itc_read_fixture_file("bundle_details.json"), headers: { "Content-Type" => "application/json" })
      end

      it "requests iOS app bundle details" do
        response = subject.bundle_details(1_234_567_890)
        expect(response["adamId"]).to eq(1_234_567_890)
        expect(response["details"][0]["name"]).to eq("Fancy Bundle")
      end
    end
  end

  describe "CI" do
    it "crashes when running in non-interactive shell" do
      expect(FastlaneCore::Helper).to receive(:ci?).and_return(true)
      provider = { 'contentProvider' => { 'name' => 'Tom', 'contentProviderId' => 1234 } }
      allow(subject).to receive(:teams).and_return([provider, provider]) # pass it twice, to call the team selection
      expect { subject.select_team }.to raise_error("Multiple App Store Connect Teams found; unable to choose, terminal not interactive!")
    end
  end
end

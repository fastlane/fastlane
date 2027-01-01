require 'supply/api_runner'
require 'tmpdir'

describe Supply::ApiRunner do
  let(:api) { "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.example" }
  let(:json) { { 'Content-Type' => 'application/json' } }

  def run(**args)
    Supply::ApiRunner.new(json_key: fixture_file("sample-service-account.json"), **args).run
  end

  before do
    stub_request(:post, "https://www.googleapis.com/oauth2/v4/token")
      .to_return(status: 200, body: '{"access_token":"a-token","expires_in":3600}', headers: json)
  end

  it 'prints the response body of a GET with the service account token' do
    stub = stub_request(:get, "#{api}/edits/1/tracks")
           .with(headers: { 'Authorization' => 'Bearer a-token' })
           .to_return(status: 200, body: '{"tracks":[{"track":"internal"}]}', headers: json)

    output = run(method: 'get', path: '/androidpublisher/v3/applications/com.example/edits/1/tracks')

    expect(stub).to have_been_requested
    expect(JSON.parse(output)).to eq({ 'tracks' => [{ 'track' => 'internal' }] })
  end

  it 'merges pages that use pageToken and nextPageToken' do
    stub_request(:get, "#{api}/subscriptions").to_return(status: 200, body: '{"subscriptions":[{"productId":"a"}],"nextPageToken":"p2"}', headers: json)
    stub_request(:get, "#{api}/subscriptions?pageToken=p2").to_return(status: 200, body: '{"subscriptions":[{"productId":"b"}]}', headers: json)

    result = JSON.parse(run(method: 'GET', path: '/androidpublisher/v3/applications/com.example/subscriptions', paginate: true))

    expect(result).to eq({ 'subscriptions' => [{ 'productId' => 'a' }, { 'productId' => 'b' }] })
  end

  it 'merges pages that use token and tokenPagination' do
    stub_request(:get, "#{api}/reviews?maxResults=1").to_return(status: 200, body: '{"reviews":[{"reviewId":"1"}],"tokenPagination":{"nextPageToken":"t2"}}', headers: json)
    stub_request(:get, "#{api}/reviews?maxResults=1&token=t2").to_return(status: 200, body: '{"reviews":[{"reviewId":"2"}],"tokenPagination":{}}', headers: json)

    result = JSON.parse(run(method: 'GET', path: '/androidpublisher/v3/applications/com.example/reviews?maxResults=1', paginate: true))

    expect(result).to eq({ 'reviews' => [{ 'reviewId' => '1' }, { 'reviewId' => '2' }] })
  end

  it 'sends a JSON body read from @file' do
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'track.json')
      File.write(path, '{"track":"beta","releases":[]}')
      stub = stub_request(:put, "#{api}/edits/1/tracks/beta")
             .with(body: '{"track":"beta","releases":[]}', headers: { 'Content-Type' => 'application/json' })
             .to_return(status: 200, body: '{"track":"beta"}', headers: json)

      run(method: 'PUT', path: '/androidpublisher/v3/applications/com.example/edits/1/tracks/beta', body: "@#{path}")

      expect(stub).to have_been_requested
    end
  end

  it 'sends a POST without a body' do
    stub = stub_request(:post, "#{api}/edits").to_return(status: 200, body: '{"id":"1"}', headers: json)

    expect(JSON.parse(run(method: 'POST', path: '/androidpublisher/v3/applications/com.example/edits'))).to eq({ 'id' => '1' })
    expect(stub).to have_been_requested
  end

  it 'refuses a DELETE without --yes, and sends it with --yes' do
    stub = stub_request(:delete, "#{api}/edits/1").to_return(status: 204, body: '')

    expect { run(method: 'DELETE', path: '/androidpublisher/v3/applications/com.example/edits/1') }.to raise_error(FastlaneCore::Interface::FastlaneError, /--yes/)
    expect(stub).not_to have_been_requested

    expect(run(method: 'DELETE', path: '/androidpublisher/v3/applications/com.example/edits/1', yes: true)).to be_nil
    expect(stub).to have_been_requested
  end

  it "reports Google's error as a user error" do
    stub_request(:get, "#{api}/edits/9").to_return(status: 404, body: '{"error":{"code":404,"message":"No edit with id 9."}}', headers: json)

    expect { run(method: 'GET', path: '/androidpublisher/v3/applications/com.example/edits/9') }.to raise_error(FastlaneCore::Interface::FastlaneError, /No edit with id 9/)
  end

  describe 'with edit' do
    let(:path) { '/androidpublisher/v3/applications/com.example/edits/{edit}/tracks/production' }
    let!(:open) { stub_request(:post, "#{api}/edits").to_return(status: 200, body: '{"id":"42","expiryTimeSeconds":"1"}', headers: json) }
    let!(:close) { stub_request(:delete, "#{api}/edits/42").to_return(status: 204, body: '') }

    it 'sends the request inside a new edit, then deletes the edit' do
      read = stub_request(:get, "#{api}/edits/42/tracks/production").to_return(status: 200, body: '{"track":"production","releases":[]}', headers: json)

      expect(JSON.parse(run(method: 'GET', path: path, edit: true))).to eq({ 'track' => 'production', 'releases' => [] })
      expect(open).to have_been_requested.once
      expect(read).to have_been_requested.once
      expect(close).to have_been_requested.once
    end

    it 'deletes the edit when the request returns an error status' do
      stub_request(:get, "#{api}/edits/42/tracks/production").to_return(status: 404, body: '{"error":{"message":"No track."}}', headers: json)

      expect { run(method: 'GET', path: path, edit: true) }.to raise_error(FastlaneCore::Interface::FastlaneError, /No track/)
      expect(close).to have_been_requested.once
    end

    it 'deletes the edit when the request is interrupted' do
      allow_any_instance_of(Supply::ApiRunner).to receive(:send_pages).and_raise(Interrupt)

      expect { run(method: 'GET', path: path, edit: true) }.to raise_error(Interrupt)
      expect(close).to have_been_requested.once
    end

    it 'returns the response and warns when the edit cannot be deleted' do
      stub_request(:get, "#{api}/edits/42/tracks/production").to_return(status: 200, body: '{"track":"production"}', headers: json)
      stub_request(:delete, "#{api}/edits/42").to_return(status: 404, body: '{"error":{"message":"No edit with id 42."}}', headers: json)

      expect(FastlaneCore::UI).to receive(:important).with(/Could not delete edit 42: .*No edit with id 42/)
      expect(JSON.parse(run(method: 'GET', path: path, edit: true))).to eq({ 'track' => 'production' })
    end

    it 'returns the response and warns when deleting the edit raises' do
      stub_request(:get, "#{api}/edits/42/tracks/production").to_return(status: 200, body: '{"track":"production"}', headers: json)
      stub_request(:delete, "#{api}/edits/42").to_raise(ArgumentError.new("connection lost"))

      expect(FastlaneCore::UI).to receive(:important).with(/Could not delete edit 42: connection lost/)
      expect(JSON.parse(run(method: 'GET', path: path, edit: true))).to eq({ 'track' => 'production' })
    end

    it 'returns the error when the edit cannot be opened, without sending the request' do
      stub_request(:post, "#{api}/edits").to_return(status: 403, body: '{"error":{"message":"No access."}}', headers: json)
      read = stub_request(:get, %r{/tracks/production})

      expect { run(method: 'GET', path: path, edit: true) }.to raise_error(FastlaneCore::Interface::FastlaneError, "Google Api Error: 403 - No access.")
      expect(read).not_to have_been_requested
      expect(close).not_to have_been_requested
    end

    it 'needs {edit} in the path, and {edit} needs edit' do
      expect { run(method: 'GET', path: '/androidpublisher/v3/applications/com.example/reviews', edit: true) }.to raise_error(FastlaneCore::Interface::FastlaneError, /needs \{edit\} in the path/)
      expect { run(method: 'GET', path: path) }.to raise_error(FastlaneCore::Interface::FastlaneError, /needs --edit/)
      expect(open).not_to have_been_requested
    end
  end

  it 'returns a rate limit error without retrying' do
    stub = stub_request(:get, "#{api}/reviews")
           .to_return(status: 403, body: '{"error":{"message":"Slow down.","errors":[{"reason":"rateLimitExceeded"}]}}', headers: json)

    expect { run(method: 'GET', path: '/androidpublisher/v3/applications/com.example/reviews') }.to raise_error(FastlaneCore::Interface::FastlaneError, "Google Api Error: 403 - Slow down.")
    expect(stub).to have_been_requested.once
  end

  describe 'quota project' do
    let(:path) { '/androidpublisher/v3/applications/com.example/reviews' }
    let(:credentials) { JSON.parse(File.read(fixture_file("sample-authorized-user.json"))).merge('quota_project_id' => 'credentials-project') }

    before do
      # authorized_user credentials without a project id run `gcloud config config-helper`, which writes to ~/.config/gcloud.
      allow(Google::Auth::CredentialsLoader).to receive(:load_gcloud_project_id).and_return(nil)
      stub_request(:post, "https://oauth2.googleapis.com/token")
        .to_return(status: 200, body: '{"access_token":"a-token","token_type":"Bearer","expires_in":3600}', headers: json)
    end

    # The quota project header of the request sent with these credentials.
    def quota_project_sent(credentials, env: nil, default_credentials: true)
      sent = nil
      stub_request(:get, "#{api}/reviews").to_return do |request|
        sent = request.headers['X-Goog-User-Project']
        { status: 200, body: '{}', headers: json }
      end
      Dir.mktmpdir do |dir|
        file = File.join(dir, 'credentials.json')
        File.write(file, credentials.to_json)
        env_values = { 'GOOGLE_CLOUD_QUOTA_PROJECT' => env, 'GOOGLE_APPLICATION_CREDENTIALS' => default_credentials ? file : nil, 'SUPPLY_JSON_KEY' => nil, 'SUPPLY_JSON_KEY_DATA' => nil }
        FastlaneSpec::Env.with_env_values(env_values) do
          Supply::ApiRunner.new(method: 'GET', path: path, json_key: default_credentials ? nil : file).run
        end
      end
      return sent
    end

    it 'is the one in the Application Default Credentials' do
      expect(quota_project_sent(credentials)).to eq('credentials-project')
    end

    it 'is the one in the json_key' do
      expect(quota_project_sent(credentials, default_credentials: false)).to eq('credentials-project')
    end

    it 'is GOOGLE_CLOUD_QUOTA_PROJECT when the Application Default Credentials have none' do
      expect(quota_project_sent(credentials.reject { |key| key == 'quota_project_id' }, env: 'env-project')).to eq('env-project')
    end

    it 'is GOOGLE_CLOUD_QUOTA_PROJECT over the one in the Application Default Credentials' do
      expect(quota_project_sent(credentials, env: 'env-project')).to eq('env-project')
    end

    it 'ignores an empty GOOGLE_CLOUD_QUOTA_PROJECT' do
      expect(quota_project_sent(credentials, env: '')).to eq('credentials-project')
    end

    it 'ignores GOOGLE_CLOUD_QUOTA_PROJECT with a json_key' do
      expect(quota_project_sent(credentials, env: 'env-project', default_credentials: false)).to eq('credentials-project')
    end

    it 'is not sent when there is none' do
      expect(quota_project_sent(credentials.reject { |key| key == 'quota_project_id' })).to be_nil
    end
  end

  it 'rejects invalid input before sending a request' do
    expect { run(method: 'HEAD', path: '/androidpublisher/v3/x') }.to raise_error(FastlaneCore::Interface::FastlaneError, /Unsupported method/)
    expect { run(method: 'GET', path: '/androidpublisher/v3/x', body: '{}') }.to raise_error(FastlaneCore::Interface::FastlaneError, /GET takes no --body/)
    expect { run(method: 'POST', path: '/androidpublisher/v3/x', paginate: true) }.to raise_error(FastlaneCore::Interface::FastlaneError, /--paginate only applies to GET/)
    expect { run(method: 'POST', path: '/androidpublisher/v3/x', body: '{') }.to raise_error(FastlaneCore::Interface::FastlaneError, /not valid JSON/)
    expect { run(method: 'GET', path: 'https://example.com/androidpublisher/v3/x') }.to raise_error(FastlaneCore::Interface::FastlaneError, /not a full URL/)
  end
end

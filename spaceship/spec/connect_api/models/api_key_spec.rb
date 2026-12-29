describe Spaceship::ConnectAPI::ApiKey do
  let(:mock_tunes_client) { double('tunes_client') }
  let(:username) { 'spaceship@krausefx.com' }
  let(:password) { 'so_secret' }

  let(:api_keys_url) { "https://appstoreconnect.apple.com/iris/v1/apiKeys" }
  let(:json_headers) { { 'Content-Type' => 'application/json' } }

  before do
    allow(mock_tunes_client).to receive(:team_id).and_return("123")
    allow(mock_tunes_client).to receive(:select_team)
    allow(mock_tunes_client).to receive(:csrf_tokens)
    allow(Spaceship::TunesClient).to receive(:login).and_return(mock_tunes_client)
    Spaceship::ConnectAPI.login(username, password, use_portal: false, use_tunes: true)
  end

  describe '.all' do
    it 'returns the active and the revoked keys' do
      ConnectAPIStubbing::Tunes.stub_get_api_keys

      active, revoked = Spaceship::ConnectAPI::ApiKey.all

      expect(active).to be_an_instance_of(Spaceship::ConnectAPI::ApiKey)
      expect(active.id).to eq("123456789-key")
      expect(active.nickname).to eq("Release automation")
      expect(active.roles).to eq(["APP_MANAGER"])
      expect(active.all_apps_visible).to be(true)
      expect(active.key_type).to eq("PUBLIC_API")
      expect(active.is_active).to be(true)
      expect(revoked.id).to eq("987654321-key")
      expect(revoked.is_active).to be(false)
      expect(revoked.revoking_date).to eq("2024-01-02T03:04:05Z")
    end

    it 'reads all the pages' do
      next_url = "#{api_keys_url}?cursor=next&limit=1"
      page = ->(id, links) { { status: 200, body: { data: [{ type: "apiKeys", id: id, attributes: {} }], links: links }.to_json, headers: json_headers } }
      stub_request(:get, "#{api_keys_url}?limit=1&sort=-isActive").to_return(page.call("first", { next: next_url }))
      stub_request(:get, next_url).to_return(page.call("second", {}))

      expect(Spaceship::ConnectAPI::ApiKey.all(limit: 1, sort: "-isActive").map(&:id)).to eq(["first", "second"])
    end
  end

  describe '.create' do
    def stub_create(data = {})
      body = { data: { type: "apiKeys", id: "123456789-key", attributes: { nickname: "Release automation", canDownload: true, privateKey: "not-a-key" } } }.merge(data)
      stub_request(:post, api_keys_url).to_return(status: 201, body: body.to_json, headers: json_headers)
    end

    def create_request_with(roles)
      stub_create.with(body: {
        data: {
          type: "apiKeys",
          attributes: { nickname: "Release automation", roles: roles, allAppsVisible: true, keyType: "PUBLIC_API" }
        }
      })
    end

    it 'creates a team key with the given roles' do
      request = create_request_with(["DEVELOPER", "SALES"])

      api_key = Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: ["DEVELOPER", "SALES"])

      expect(request).to have_been_requested.once
      expect(api_key).to be_an_instance_of(Spaceship::ConnectAPI::ApiKey)
      expect(api_key.id).to eq("123456789-key")
      expect(api_key.can_download).to be(true)
      expect(api_key.inspect + api_key.to_json).not_to include("not-a-key")
    end

    it 'returns the key when Apple sends types that have no model with it' do
      data = { type: "other", id: "123456789-key", relationships: { provider: { data: { type: "contentProviders", id: "1" } } } }
      stub_create(data: data, included: [{ type: "contentProviders", id: "1" }])

      expect(Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: ["SALES"]).id).to eq("123456789-key")
    end

    it 'takes a single role' do
      request = create_request_with(["APP_MANAGER"])

      Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: Spaceship::ConnectAPI::User::UserRole::APP_MANAGER)
      expect(request).to have_been_requested.once
    end

    [nil, []].each do |roles|
      it "refuses #{roles.inspect} as roles without a request" do
        request = stub_create

        expect { Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: roles) }.to raise_error(ArgumentError, /at least one role/)
        expect(request).not_to have_been_requested
      end
    end

    it 'has no default roles' do
      expect { Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation") }.to raise_error(ArgumentError, /roles/)
    end

    it 'does not create a second key after a timeout' do
      request = stub_request(:post, api_keys_url).to_raise(Net::ReadTimeout)

      expect { Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: ["APP_MANAGER"]) }.to raise_error(Faraday::TimeoutError)
      expect(request).to have_been_requested.once
    end

    [500, 502, 503, 504].each do |status|
      it "does not create a second key after a #{status}" do
        request = stub_request(:post, api_keys_url).to_return(status: status, body: { errors: [{ status: status.to_s, title: "Server error" }] }.to_json, headers: json_headers)

        expect { Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: ["APP_MANAGER"]) }.to raise_error(StandardError)
        expect(request).to have_been_requested.once
      end
    end

    {
      'cut off JSON' => ['{"data":', 'application/json'],
      'JSON without data' => ['{}', 'application/json'],
      'JSON without an id' => ['{"data":{"type":"apiKeys","attributes":{}}}', 'application/json'],
      'a list' => ['{"data":[]}', 'application/json'],
      'text' => ['Created', 'text/plain'],
      'nothing' => ['', 'application/json']
    }.each do |description, (body, content_type)|
      it "says that the key may exist when Apple answers with #{description}" do
        request = stub_request(:post, api_keys_url).to_return(status: 201, body: body, headers: { 'Content-Type' => content_type })

        expect { Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: ["APP_MANAGER"]) }.
          to raise_error(Spaceship::UnexpectedResponse, /may have created the API key 'Release automation'.*ApiKey\.all/)
        expect(request).to have_been_requested.once
      end
    end

    it 'raises the error of Apple as is' do
      errors = [{ status: "409", title: "The request cannot be fulfilled", detail: "Unknown role" }]
      stub_request(:post, api_keys_url).to_return(status: 409, body: { errors: errors }.to_json, headers: json_headers)

      expect { Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: ["OTHER"]) }.
        to raise_error(Spaceship::UnexpectedResponse, "The request cannot be fulfilled - Unknown role")
    end

    it 'can read a 403 without a body' do
      stub_request(:post, api_keys_url).to_return(status: 403, body: "", headers: json_headers)

      expect { Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: ["APP_MANAGER"]) }.to raise_error(Spaceship::AccessForbiddenError)
    end

    it 'sends a request that Apple refused with a 403 again, as other single-try requests' do
      request = stub_request(:post, api_keys_url).to_return(status: 403, body: { errors: [{ title: "Forbidden" }] }.to_json, headers: json_headers)

      expect { Spaceship::ConnectAPI::ApiKey.create(nickname: "Release automation", roles: ["APP_MANAGER"]) }.to raise_error(Spaceship::AccessForbiddenError)
      expect(request).to have_been_requested.times(5)
    end
  end

  describe '#download' do
    let(:api_key) { Spaceship::ConnectAPI::ApiKey.new("123456789-key", {}) }
    let(:download_url) { "#{api_keys_url}/123456789-key?fields%5BapiKeys%5D=privateKey" }

    # Generated here, so that the repository holds nothing that looks like a private key
    let(:private_key) { OpenSSL::PKey::EC.generate('prime256v1').private_to_pem }
    let(:encoded_private_key) { Base64.strict_encode64(private_key) }
    let(:body) { { data: { type: "apiKeys", id: "123456789-key", attributes: { privateKey: encoded_private_key } } }.to_json }

    let(:not_found) do
      errors = [{ status: "404", code: "NOT_FOUND", title: "The specified resource does not exist", detail: "There is no resource of type 'apiKeys' with id '123456789-key'" }]
      { status: 404, body: { errors: errors }.to_json, headers: json_headers }
    end

    let(:log) { StringIO.new }

    before do
      logger = Logger.new(log)
      allow_any_instance_of(Spaceship::ConnectAPI::Tunes::Client).to receive(:logger).and_return(logger)
      allow(Spaceship::Globals).to receive(:verbose?).and_return(true)
      allow(Kernel).to receive(:sleep)
    end

    # Any line of the key, encoded or not, in what is logged, printed or raised
    def expect_download_error_without_key(message)
      error = nil
      output = capture_stds do
        api_key.download
      rescue StandardError => ex
        error = ex
      end.join

      expect(error).to be_an_instance_of(Spaceship::UnexpectedResponse)
      expect(error.message).to match(message)
      expect(error.cause).to be_nil
      parts = private_key.lines.map(&:chomp) + [private_key, encoded_private_key, Base64.encode64(encoded_private_key)].flat_map { |text| text.scan(/.{16}/) }
      expect([error.full_message, error.inspect, error.error_info.inspect, log.string, output].join).not_to include(*parts)
    end

    it 'returns the content of the .p8 file' do
      request = stub_request(:get, download_url).to_return(status: 200, body: body, headers: json_headers)

      expect(api_key.download).to eq(private_key)
      expect(request).to have_been_requested.once
      expect { Spaceship::ConnectAPI::Token.create(key_id: api_key.id, issuer_id: "issuer", key: private_key) }.not_to raise_error
    end

    it 'keeps the private key out of the log, the output and the model' do
      stub_request(:get, download_url).to_return(status: 200, body: body, headers: json_headers)

      expect { api_key.download }.not_to output.to_stdout
      expect(log.string).to match(%r{<< GET v1/apiKeys/123456789-key: 200 \[body not logged\]$})
      expect(log.string).not_to include(encoded_private_key[0, 16])
      expect(api_key.inspect + api_key.to_json).not_to include(encoded_private_key[0, 16], "PRIVATE KEY")
    end

    it 'waits until Apple finds a new key' do
      request = stub_request(:get, download_url).to_return(not_found, not_found, { status: 200, body: body, headers: json_headers })
      expect(Kernel).to receive(:sleep).with(1).ordered
      expect(Kernel).to receive(:sleep).with(2).ordered

      expect(api_key.download).to eq(private_key)
      expect(request).to have_been_requested.times(3)
    end

    it 'gives up when Apple does not find the key' do
      request = stub_request(:get, download_url).to_return(not_found)
      expect(Kernel).to receive(:sleep).exactly(5).times

      expect { api_key.download }.to raise_error(Spaceship::UnexpectedResponse, /no resource of type 'apiKeys'/)
      expect(request).to have_been_requested.times(6)
    end

    it 'raises any other error of Apple as is, without another try' do
      errors = [{ status: "409", title: "The request cannot be fulfilled", detail: "The field 'privateKey' is gone" }]
      request = stub_request(:get, download_url).to_return(status: 409, body: { errors: errors }.to_json, headers: json_headers)
      expect(Kernel).not_to receive(:sleep)

      expect { api_key.download }.to raise_error(Spaceship::UnexpectedResponse, /'privateKey' is gone/)
      expect(request).to have_been_requested.once
    end

    it 'does not ask again after a timeout' do
      request = stub_request(:get, download_url).to_raise(Net::ReadTimeout)

      expect { api_key.download }.to raise_error(Spaceship::UnexpectedResponse, /Faraday::TimeoutError.*may not send it again/)
      expect(request).to have_been_requested.once
    end

    # Apple refused a 403 or a 429, so the private key was not given out
    { 401 => 1, 403 => 5, 429 => 13, 500 => 1, 502 => 1, 503 => 1, 504 => 1 }.each do |status, requests|
      it "sends #{requests} request(s) when Apple answers with a #{status}" do
        request = stub_request(:get, download_url).to_return(status: status, body: "<html></html>", headers: { 'Content-Type' => 'text/html' })

        expect { api_key.download }.to raise_error(Spaceship::UnexpectedResponse, /status #{status}/)
        expect(request).to have_been_requested.times(requests)
      end
    end

    it 'returns the private key when Apple refused the first request' do
      stub_request(:get, download_url).to_return({ status: 403, body: "", headers: json_headers }, { status: 429, body: "" }, { status: 200, body: body, headers: json_headers })

      expect(api_key.download).to eq(private_key)
    end

    # The key in a place, a form or a status that nobody expects
    {
      'as plain PEM' => ->(key) { [key, 'application/x-pem-file'] },
      'as plain Base64' => ->(key) { [Base64.strict_encode64(key), 'text/plain'] },
      'in JSON sent as text' => ->(key) { [{ data: { attributes: { privateKey: Base64.strict_encode64(key) } } }.to_json, 'text/plain'] },
      'in cut off JSON' => ->(key) { [%({"data":"#{Base64.strict_encode64(key)}), 'application/json'] },
      'in an error field' => ->(key) { [{ error: key }.to_json, 'application/json'] },
      'as PEM with short lines in the detail of an error' => ->(key) { [{ errors: [{ title: 'Conflict', detail: key.gsub(%r{[A-Za-z0-9+/=]{16}}, "\\0\n") }] }.to_json, 'application/json'] },
      'as Base64 in the detail of an error' => ->(key) { [{ errors: [{ title: 'Conflict', detail: "It is #{Base64.encode64(key)}" }] }.to_json, 'application/json'] },
      'as Base64 in the title of an error' => ->(key) { [{ errors: [{ title: Base64.urlsafe_encode64(key) }] }.to_json, 'application/json'] },
      'in errors that are no list' => ->(key) { [{ errors: key }.to_json, 'application/json'] }
    }.each do |description, response|
      { 200 => /may not send it again/, 409 => /\(status 409\)\. A body is not shown, because it can hold a secret\z/ }.each do |status, message|
        it "does not log, print or raise a private key #{description} (#{status})" do
          response_body, content_type = response.call(private_key)
          stub_request(:get, download_url).to_return(status: status, body: response_body, headers: { 'Content-Type' => content_type })

          expect_download_error_without_key(message)
        end
      end
    end

    it 'does not log a private key when it asks again after a 403' do
      stub_request(:get, download_url).to_return(status: 403, body: { errors: [{ title: "Forbidden", detail: private_key }] }.to_json, headers: json_headers)

      expect_download_error_without_key(/status 403/)
      expect(log.string).to include("Retrying")
    end

    it 'does not say that the key may be gone when the request was never sent' do
      stub_request(:get, download_url).to_raise(Errno::ECONNREFUSED)

      expect_download_error_without_key(/\(Faraday::ConnectionFailed\)\. A body is not shown, because it can hold a secret\z/)
    end

    it 'names the status when Apple says nothing readable' do
      [{ status: 200, body: private_key }, { status: 409, body: body, headers: json_headers }, { status: 409, body: { errors: [{ status: "409" }] }.to_json, headers: json_headers }].each do |response|
        stub_request(:get, download_url).to_return(response)

        expect_download_error_without_key(/status #{response[:status]}/)
      end
    end

    it 'raises an error of Apple that comes with a 200' do
      stub_request(:get, download_url).to_return(status: 200, body: JSON.parse(body).merge(errors: [{ title: "Not an Admin" }]).to_json, headers: json_headers)

      expect_download_error_without_key(/\ANot an Admin\z/)
    end

    it 'sends the headers of other requests' do
      request = stub_request(:get, download_url).with(headers: { 'X-Csrf-Itc' => '[asc-ui]', 'User-Agent' => Spaceship::Client::USER_AGENT }).to_return(status: 200, body: body, headers: json_headers)

      api_key.download
      expect(request).to have_been_requested.once
    end

    it 'keeps the other errors of Apple when one holds a private key' do
      errors = [{ title: "Conflict", detail: private_key }, { title: "Forbidden", detail: "Not an Admin" }]
      stub_request(:get, download_url).to_return(status: 409, body: { errors: errors }.to_json, headers: json_headers)

      expect_download_error_without_key(/\AForbidden - Not an Admin\z/)
    end

    it 'does not quote a line that is not HTTP' do
      stub_request(:get, download_url).to_raise(Net::HTTPBadResponse.new(encoded_private_key))

      expect_download_error_without_key(/may not send it again/)
    end

    context 'when the response has no usable key' do
      def stub_private_key(value, id: "123456789-key")
        stub_request(:get, download_url).to_return(status: 200, body: { data: { type: "apiKeys", id: id, attributes: { privateKey: value } } }.to_json, headers: json_headers)
      end

      [nil, "", 1, Base64.strict_encode64("something else")].each do |value|
        it "raises for #{value.inspect}" do
          stub_private_key(value)

          expect_download_error_without_key(/may not send it again/)
        end
      end

      it 'raises for a key that is cut off' do
        stub_private_key(Base64.strict_encode64(private_key.lines.values_at(0, 1, -1).join))

        expect_download_error_without_key(/may not send it again/)
      end

      it 'raises for a public key' do
        stub_private_key(Base64.strict_encode64(OpenSSL::PKey::EC.new(private_key).public_to_pem))

        expect_download_error_without_key(/may not send it again/)
      end

      it 'raises for the key of another id' do
        stub_private_key(encoded_private_key, id: "987654321-key")

        expect_download_error_without_key(/may not send it again/)
      end

      it 'raises for an empty response' do
        stub_request(:get, download_url).to_return(status: 204, body: "")

        expect_download_error_without_key(/may not send it again/)
      end
    end
  end

  describe '#fetch_issuer_id' do
    let(:api_key) { Spaceship::ConnectAPI::ApiKey.new("123456789-key", {}) }

    def stub_provider(data)
      stub_request(:get, "#{api_keys_url}/123456789-key?include=provider").
        to_return(status: 200, body: { data: { type: "apiKeys", id: "123456789-key" }.merge(data) }.to_json, headers: json_headers)
    end

    it 'returns the id of the related provider' do
      ConnectAPIStubbing::Tunes.stub_get_api_key

      expect(api_key.fetch_issuer_id).to eq("12345678-1234-1234-1234-123456789012")
    end

    it 'prefers the provider in the attributes' do
      stub_provider(attributes: { provider: { id: "from-attributes" } }, relationships: { provider: { data: { id: "from-relationships" } } })

      expect(api_key.fetch_issuer_id).to eq("from-attributes")
    end

    it 'skips an empty id in the attributes' do
      stub_provider(attributes: { provider: { id: "" } }, relationships: { provider: { data: { id: "from-relationships" } } })

      expect(api_key.fetch_issuer_id).to eq("from-relationships")
    end

    it 'raises when there is no provider' do
      stub_provider(attributes: {}, relationships: { provider: { data: nil } })

      expect { api_key.fetch_issuer_id }.to raise_error(Spaceship::UnexpectedResponse, /issuer id of the API key 123456789-key/)
    end
  end

  describe '#revoke!' do
    it 'makes the key inactive' do
      request = stub_request(:patch, "#{api_keys_url}/123456789-key").
                with(body: { data: { type: "apiKeys", id: "123456789-key", attributes: { isActive: false } } }).
                to_return(status: 200, body: { data: { type: "apiKeys", id: "123456789-key" } }.to_json, headers: json_headers)

      # irb and pry would print the session that a response holds
      expect(Spaceship::ConnectAPI::ApiKey.new("123456789-key", {}).revoke!).to be_nil
      expect(request).to have_been_requested.once
    end
  end
end

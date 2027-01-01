describe Spaceship::ConnectAPI::TraderStatus do
  let(:account_id) { "12345678-1234-1234-1234-123456789012" }
  let(:url) { "https://appstoreconnect.apple.com/v1/accounts/#{account_id}/sellerInfo" }
  let(:client) { Spaceship::ConnectAPI::Tunes::Client.new(cookie: HTTP::CookieJar.new, current_team_id: "4321") }
  let(:answer) { JSON.parse(ConnectAPIStubbing::Tunes.read_fixture_file('seller_info.json')) }
  let(:log) { StringIO.new }

  before do
    client.logger = Logger.new(log)
    allow(client).to receive(:user_details_data).and_return({ "provider" => { "providerId" => 4321, "publicProviderId" => account_id } })
  end

  def stub_seller_info(body: answer.to_json, status: 200, content_type: 'application/json')
    stub_request(:get, url).to_return(status: status, body: body, headers: { 'Content-Type' => content_type })
  end

  def get
    described_class.get(client: client)
  end

  # The error, after checking that it has no cause, none of the seller's data and not the account ID
  def error_of_get(type)
    get
    raise "No error"
  rescue type => error
    expect([error.message, error.inspect].join).not_to match(/private|#{account_id}/i)
    expect(error.cause).to be_nil
    error
  end

  it 'returns what the team declared' do
    stub_seller_info

    expect(get.trader_declaration).to eq("TRADER")
    expect(get.sellers.map(&:to_a)).to eq([["VERIFIED", true], ["PENDING_VERIFY", nil]])
  end

  it 'uses the client of the login by default' do
    stub_seller_info
    allow(Spaceship::ConnectAPI).to receive(:client).and_return(client)

    expect(described_class.get.trader_declaration).to eq("TRADER")
  end

  it 'sends the request of the website' do
    stub_seller_info
    client.csrf_tokens = { 'csrf' => 'a-token' }

    get

    expect(a_request(:get, url).with(headers: {
      'Accept' => 'application/json',
      'X-Requested-With' => 'XMLHttpRequest',
      'Origin' => 'https://appstoreconnect.apple.com',
      'Referer' => 'https://appstoreconnect.apple.com/',
      'csrf' => 'a-token'
    })).to have_been_made.once
  end

  it 'keeps the csrf token of the response' do
    stub_request(:get, url).to_return(status: 200, body: answer.to_json, headers: { 'Content-Type' => 'application/json', 'csrf' => 'new' })

    get

    expect(client.csrf_tokens).to eq({ 'csrf' => 'new' })
  end

  it 'has none of the personal data' do
    stub_seller_info

    expect(client.fetch_trader_status.body).to eq({
      "accountId" => answer["accountId"],
      "traderDeclaration" => "TRADER",
      "sellerInfo" => [{ "verificationStatus" => "VERIFIED", "isEuCovered" => true }, { "verificationStatus" => "PENDING_VERIFY" }]
    })
    expect(get.inspect).to include("VERIFIED")
    expect(get.inspect).not_to match(/private|\+1000/i)
  end

  it 'does not log the response' do
    stub_seller_info

    get

    expect(log.string).to include("<< GET #{url}: 200 [body not logged]")
    expect(log.string).not_to match(/private/i)
  end

  it 'returns nil when Apple returns an empty declaration' do
    stub_seller_info(body: { traderDeclaration: nil, sellerInfo: nil }.to_json)

    expect(get.trader_declaration).to be_nil
    expect(get.sellers).to eq([])
  end

  it 'fails when Apple returns no declaration, or one that is not a text' do
    [answer.except("traderDeclaration"), answer.merge("traderDeclaration" => { "name" => "Private Name" })].each do |body|
      stub_seller_info(body: body.to_json)
      expect(error_of_get(Spaceship::UnexpectedResponse).message).to eq("Apple's response has no trader declaration")
    end
  end

  it 'fails when the status of a seller is an object, without showing it' do
    ["verificationStatus", "isEuCovered"].each do |key|
      stub_seller_info(body: { traderDeclaration: "TRADER", sellerInfo: [{ key => { name: "Private Name" } }] }.to_json)
      expect(error_of_get(Spaceship::UnexpectedResponse).message).to eq("Apple's response has an unknown verification status")
    end
  end

  it 'fails when the sellers are missing or not objects, instead of returning none' do
    [answer.except("sellerInfo"), answer.merge("sellerInfo" => "Private Name"), answer.merge("sellerInfo" => ["Private Name"])].each do |body|
      stub_seller_info(body: body.to_json)
      expect(error_of_get(Spaceship::UnexpectedResponse).message).to include("Could not read the sellers")
    end
  end

  it 'returns nil when a seller has no status' do
    stub_seller_info(body: { traderDeclaration: "TRADER", sellerInfo: { isEuCovered: false } }.to_json)

    expect(get.sellers.map(&:to_a)).to eq([[nil, false]])
  end

  it 'accepts a response that does not name the account' do
    stub_seller_info(body: answer.except("accountId").to_json)

    expect(get.trader_declaration).to eq("TRADER")
  end

  it 'refuses the status of another account' do
    stub_seller_info(body: answer.merge("accountId" => "another").to_json)

    expect(error_of_get(Spaceship::UnexpectedResponse).message).to include("another account")
  end

  it 'compares the account id without its case' do
    allow(client).to receive(:user_details_data).and_return({ "provider" => { "publicProviderId" => "ABC" } })
    stub_request(:get, url.sub(account_id, "ABC")).to_return(status: 200, body: answer.merge("accountId" => "abc").to_json, headers: { 'Content-Type' => 'application/json' })

    expect(get.trader_declaration).to eq("TRADER")
  end

  it 'refuses an App Store Connect API key' do
    allow(client).to receive(:web_session?).and_return(false)

    expect { get }.to raise_error(Spaceship::ConnectAPI::Tunes::ComplianceFormNotSupportedError, /The trader status can only be reached when logged in with an Apple ID/)
  end

  it 'refuses a session without a team' do
    allow(client).to receive(:user_details_data).and_return({ "provider" => nil })

    expect { get }.to raise_error(Spaceship::ConnectAPI::Tunes::ComplianceFormNotSupportedError, /publicProviderId/)
  end

  describe 'errors' do
    after do
      expect(log.string).not_to match(/private/i)
    end

    it 'does not quote a response that is not valid JSON' do
      stub_seller_info(body: 'Private Name')

      expect(error_of_get(Spaceship::InternalServerError).message).to include("Could not read the response")
    end

    it 'does not quote a response that is not JSON' do
      stub_seller_info(body: '<p>Private Name</p>', content_type: 'text/html')

      expect(error_of_get(Spaceship::UnexpectedResponse).message).to include("(status 200)")
    end

    it 'does not quote the errors of Apple' do
      stub_seller_info(body: answer.merge(errors: [{ title: "Private Name" }]).to_json)

      expect(error_of_get(Spaceship::UnexpectedResponse).message).to include("(status 200)")
    end

    {
      401 => Spaceship::UnauthorizedAccessError,
      403 => Spaceship::AccessForbiddenError,
      404 => Spaceship::UnexpectedResponse,
      500 => Spaceship::InternalServerError
    }.each do |status, type|
      it "does not quote the response with status #{status}" do
        stub_seller_info(status: status)

        error_of_get(type)
      end
    end

    it 'tries again after a server error' do
      stub_request(:get, url).to_return({ status: 500, body: "" }, { status: 200, body: answer.to_json, headers: { 'Content-Type' => 'application/json' } })

      expect(get.trader_declaration).to eq("TRADER")
    end
  end
end

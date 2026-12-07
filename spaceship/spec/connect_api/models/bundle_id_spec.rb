describe Spaceship::ConnectAPI::BundleId do
  let(:mock_portal_client) { double('portal_client') }
  let(:username) { 'spaceship@krausefx.com' }
  let(:password) { 'so_secret' }

  before do
    allow(mock_portal_client).to receive(:team_id).and_return("123")
    allow(mock_portal_client).to receive(:select_team)
    allow(mock_portal_client).to receive(:csrf_tokens)
    allow(Spaceship::PortalClient).to receive(:login).and_return(mock_portal_client)
    Spaceship::ConnectAPI.login(username, password, use_portal: true, use_tunes: false)
  end

  describe '#client' do
    it '#get_bundle_ids' do
      response = Spaceship::ConnectAPI.get_bundle_ids
      expect(response).to be_an_instance_of(Spaceship::ConnectAPI::Response)

      expect(response.count).to eq(2)
      response.each do |model|
        expect(model).to be_an_instance_of(Spaceship::ConnectAPI::BundleId)
      end

      model = response.first
      expect(model.identifier).to eq("com.joshholtz.FastlaneApp")
      expect(model.name).to eq("Fastlane App")
      expect(model.seedId).to eq("972KS36P2U")
      expect(model.platform).to eq("IOS")
    end
  end

  describe '#update_capability' do
    let(:bundle_id) { Spaceship::ConnectAPI.get_bundle_id(bundle_id_id: '123456789').first }

    # Session clients 409 on the direct capability endpoint, so they use the legacy bundleIds PATCH.
    context 'authenticated via a web session (no API key)' do
      it 'enables a capability via the legacy bundleIds PATCH, not the direct capability endpoints' do
        stub_request(:patch, "https://developer.apple.com/services-account/v1/bundleIds/123456789").
          with(body: { "data" => { "type" => "bundleIds", "id" => "123456789", "attributes" => { "permissions" => { "edit" => true, "delete" => true }, "seedId" => "972KS36P2U", "teamId" => "123" },
            "relationships" => { "bundleIdCapabilities" => { "data" => [{ "type" => "bundleIdCapabilities", "attributes" => { "enabled" => true, "settings" => [] }, "relationships" => { "capability" => { "data" => { "type" => "capabilities", "id" => "APP_GROUPS" } } } }] } } } }).
          to_return(status: 200, body: ConnectAPIStubbing::Provisioning.read_fixture_file('bundle_id_capabilities_app_groups.json'), headers: { 'Content-Type' => 'application/vnd.api+json' })

        result = bundle_id.update_capability(Spaceship::ConnectAPI::BundleIdCapability::Type::APP_GROUPS, enabled: true)

        expect(result.capability_type).to eq("APP_GROUPS")
        expect(WebMock).not_to have_requested(:post, "https://developer.apple.com/services-account/v1/bundleIdCapabilities")
      end

      it 'disables a capability via the legacy bundleIds PATCH' do
        stub_request(:patch, "https://developer.apple.com/services-account/v1/bundleIds/123456789").
          with(body: { "data" => { "type" => "bundleIds", "id" => "123456789", "attributes" => { "permissions" => { "edit" => true, "delete" => true }, "seedId" => "972KS36P2U", "teamId" => "123" },
            "relationships" => { "bundleIdCapabilities" => { "data" => [{ "type" => "bundleIdCapabilities", "attributes" => { "enabled" => false, "settings" => [] }, "relationships" => { "capability" => { "data" => { "type" => "capabilities", "id" => "APP_GROUPS" } } } }] } } } }).
          to_return(status: 200, body: ConnectAPIStubbing::Provisioning.read_fixture_file('bundle_id_capabilities_empty.json'), headers: { 'Content-Type' => 'application/vnd.api+json' })

        result = bundle_id.update_capability(Spaceship::ConnectAPI::BundleIdCapability::Type::APP_GROUPS, enabled: false)

        expect(result).to be_nil
      end
    end

    context 'authenticated with an App Store Connect API key' do
      before do
        token = Spaceship::ConnectAPI::Token.from_json_file(File.expand_path("../fixtures/asc_key.json", __dir__))
        Spaceship::ConnectAPI.token = token
        stub_request(:get, "https://api.appstoreconnect.apple.com/v1/bundleIds/123456789").
          to_return(status: 200, body: ConnectAPIStubbing::Provisioning.read_fixture_file('bundle_id.json'), headers: { 'Content-Type' => 'application/vnd.api+json' })
      end

      after do
        Spaceship::ConnectAPI.token = nil
      end

      it 'creates the capability when enabling one that does not exist yet' do
        # Checked against Apple's own published schema, not just against this stub - see
        # asc_contract_helper.rb. A body shape Apple's API itself would reject must fail here
        # even if the stub below is (wrongly) written to expect that same shape.
        attributes = { "capabilityType" => "APP_GROUPS", "settings" => [] }
        expect(attributes.keys - ASCContractHelper.allowed_attribute_keys("BundleIdCapabilityCreateRequest")).to eq([])

        stub_request(:get, "https://api.appstoreconnect.apple.com/v1/bundleIds/123456789/bundleIdCapabilities").
          to_return(status: 200, body: ConnectAPIStubbing::Provisioning.read_fixture_file('bundle_id_capabilities_empty.json'), headers: { 'Content-Type' => 'application/vnd.api+json' })
        stub_request(:post, "https://api.appstoreconnect.apple.com/v1/bundleIdCapabilities").
          with(body: { "data" => { "attributes" => attributes, "type" => "bundleIdCapabilities", "relationships" => { "bundleId" => { "data" => { "type" => "bundleIds", "id" => "123456789" } } } } }).
          to_return(status: 200, body: ConnectAPIStubbing::Provisioning.read_fixture_file('bundle_id_capability_create.json'), headers: { 'Content-Type' => 'application/vnd.api+json' })

        result = bundle_id.update_capability(Spaceship::ConnectAPI::BundleIdCapability::Type::APP_GROUPS, enabled: true)

        expect(result).to be_an_instance_of(Spaceship::ConnectAPI::BundleIdCapability)
      end

      it 'patches the existing capability instead of creating a duplicate when already enabled' do
        # Checked against Apple's own published schema, not just against this stub - see
        # asc_contract_helper.rb. This is the exact check that would have caught the
        # "unknown attribute - 'enabled' is not an attribute on the resource 'bundleIdCapabilities'"
        # bug: the old stub here expected `"enabled" => true`, which this contract rejects.
        attributes = { "settings" => [] }
        expect(attributes.keys - ASCContractHelper.allowed_attribute_keys("BundleIdCapabilityUpdateRequest")).to eq([])

        stub_request(:get, "https://api.appstoreconnect.apple.com/v1/bundleIds/123456789/bundleIdCapabilities").
          to_return(status: 200, body: ConnectAPIStubbing::Provisioning.read_fixture_file('bundle_id_capabilities_app_groups.json'), headers: { 'Content-Type' => 'application/vnd.api+json' })
        stub_request(:patch, "https://api.appstoreconnect.apple.com/v1/bundleIdCapabilities/123456789_APP_GROUPS").
          with(body: { "data" => { "type" => "bundleIdCapabilities", "id" => "123456789_APP_GROUPS", "attributes" => attributes } }).
          to_return(status: 200, body: ConnectAPIStubbing::Provisioning.read_fixture_file('bundle_id_capability_create.json'), headers: { 'Content-Type' => 'application/vnd.api+json' })

        result = bundle_id.update_capability(Spaceship::ConnectAPI::BundleIdCapability::Type::APP_GROUPS, enabled: true)

        expect(result.capability_type).to eq("APP_GROUPS")
        expect(WebMock).not_to have_requested(:post, "https://api.appstoreconnect.apple.com/v1/bundleIdCapabilities")
        expect(WebMock).to have_requested(:patch, "https://api.appstoreconnect.apple.com/v1/bundleIdCapabilities/123456789_APP_GROUPS")
      end

      it 'deletes the capability when disabling one that exists' do
        stub_request(:get, "https://api.appstoreconnect.apple.com/v1/bundleIds/123456789/bundleIdCapabilities").
          to_return(status: 200, body: ConnectAPIStubbing::Provisioning.read_fixture_file('bundle_id_capabilities_app_groups.json'), headers: { 'Content-Type' => 'application/vnd.api+json' })
        stub_request(:delete, "https://api.appstoreconnect.apple.com/v1/bundleIdCapabilities/123456789_APP_GROUPS").
          to_return(status: 204)

        result = bundle_id.update_capability(Spaceship::ConnectAPI::BundleIdCapability::Type::APP_GROUPS, enabled: false)

        expect(result).to be_nil
        expect(WebMock).to have_requested(:delete, "https://api.appstoreconnect.apple.com/v1/bundleIdCapabilities/123456789_APP_GROUPS")
      end
    end
  end

  describe '.all' do
    let(:client) { double('client') }
    let(:response) { double('response', all_pages: []) }

    it 'passes limit and sort to get_bundle_ids' do
      expect(client).to receive(:get_bundle_ids).with(
        filter: {},
        includes: nil,
        fields: nil,
        limit: 10,
        sort: "name"
      ).and_return(response)

      Spaceship::ConnectAPI::BundleId.all(client: client, limit: 10, sort: "name")
    end

    it 'defaults limit to MAX_OBJECTS_PER_PAGE_LIMIT' do
      expect(client).to receive(:get_bundle_ids).with(
        hash_including(limit: Spaceship::ConnectAPI::MAX_OBJECTS_PER_PAGE_LIMIT, sort: nil)
      ).and_return(response)

      Spaceship::ConnectAPI::BundleId.all(client: client)
    end
  end
end

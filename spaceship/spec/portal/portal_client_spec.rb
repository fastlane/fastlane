require_relative '../mock_servers'
require 'fastlane-sirp'

describe Spaceship::Client do
  # Skip tunes login and login with portal
  include_examples "common spaceship login", true
  before {
    Spaceship.login
  }
  subject { Spaceship.client }

  describe '#login' do
    it 'sets the session cookies' do
      response = subject.login(username, password)
      expect(subject.cookie).to eq("myacinfo=abcdef")
    end

    it 'raises an exception if authentication failed' do
      expect do
        subject.login('bad-username', 'bad-password')
      end.to raise_exception(Spaceship::Client::InvalidUserCredentialsError)
    end
  end

  context 'authenticated' do
    before { subject.login(username, password) }
    describe '#teams' do
      let(:teams) { subject.teams }
      it 'returns the list of available teams' do
        expect(teams).to be_instance_of(Array)
        expect(teams.first.keys).to eq(["status", "teamId", "type", "extendedTeamAttributes", "teamAgent", "memberships", "currentTeamMember", "name"])
      end
    end

    describe '#team_id' do
      it 'returns the default team_id' do
        expect(subject.team_id).to eq('XXXXXXXXXX')
      end

      it "set custom Team ID" do
        allow_any_instance_of(Spaceship::PortalClient).to receive(:teams).and_return([
                                                                                       { 'teamId' => 'XXXXXXXXXX', 'currentTeamMember' => { 'teamMemberId' => '' } },
                                                                                       { 'teamId' => 'ABCDEF', 'currentTeamMember' => { 'teamMemberId' => '' } }
                                                                                     ])

        team_id = "ABCDEF"
        subject.select_team(team_id: team_id)
        expect(subject.team_id).to eq(team_id)
      end

      it "shows a warning when user is in multiple teams and didn't call select_team" do
        PortalStubbing.adp_stub_multiple_teams
        expect(subject.team_id).to eq("InvalidTeamNameOnlySpaces") # the last team
      end
    end

    describe '#team_name' do
      it 'returns the default team_name' do
        expect(subject.team_name).to eq('SpaceShip')
      end

      it "returns team_name from selected team_id" do
        allow_any_instance_of(Spaceship::PortalClient).to receive(:teams).and_return([
                                                                                       { 'teamId' => 'XXXXXXXXXX', 'name' => 'SpaceShip', 'currentTeamMember' => { 'teamMemberId' => '' } },
                                                                                       { 'teamId' => 'ABCDEF', 'name' => 'PirateShip', 'currentTeamMember' => { 'teamMemberId' => '' } }
                                                                                     ])

        team_id = "ABCDEF"
        subject.select_team(team_id: team_id)
        expect(subject.team_id).to eq(team_id)
        expect(subject.team_name).to eq('PirateShip')
      end

      it "return nil if no teams" do
        allow_any_instance_of(Spaceship::PortalClient).to receive(:teams).and_return([])
        expect(subject.team_name).to eq(nil)
      end
    end

    describe "csrf_tokens" do
      it "uses the stored token for all upcoming requests" do
        # Temporary stub a request to require the csrf_tokens
        stub_request(:post, 'https://developer.apple.com/services-account/QH65B2/account/ios/device/listDevices.action').
          with(body: { teamId: 'XXXXXXXXXX', pageSize: "10", pageNumber: "1", sort: 'name=asc', includeRemovedDevices: "false" }, headers: { 'csrf' => 'top_secret', 'csrf_ts' => '123123' }).
          to_return(status: 200, body: PortalStubbing.adp_read_fixture_file('listDevices.action.json'), headers: { 'Content-Type' => 'application/json' })

        # Hard code the tokens
        allow(subject).to receive(:csrf_tokens).and_return({ csrf: 'top_secret', csrf_ts: '123123' })
        allow(subject).to receive(:page_size).and_return(10) # to have a separate stubbing

        expect(subject.devices.count).to eq(4)
      end
    end

    describe '#apps' do
      let(:apps) { subject.apps }
      it 'returns a list of apps' do
        expect(apps).to be_instance_of(Array)
        expect(apps.first.keys).to eq(["appIdId", "name", "appIdPlatform", "prefix", "identifier", "isWildCard", "isDuplicate", "features", "enabledFeatures", "isDevPushEnabled", "isProdPushEnabled", "associatedApplicationGroupsCount", "associatedCloudContainersCount", "associatedIdentifiersCount"])
      end
    end

    describe '#app_groups' do
      let(:app_groups) { subject.app_groups }
      it 'returns a list of apps' do
        expect(app_groups).to be_instance_of(Array)
        expect(app_groups.first.keys).to eq(["name", "prefix", "identifier", "status", "applicationGroup"])
      end
    end

    describe "#team_information" do
      it 'returns all available information' do
        s = subject.team_information
        expect(s['status']).to eq('active')
        expect(s['type']).to eq('Company/Organization')
        expect(s['name']).to eq('SpaceShip')
      end
    end

    describe "#in_house?" do
      it 'returns false for normal accounts' do
        expect(subject.in_house?).to eq(false)
      end

      it 'returns true for enterprise accounts' do
        PortalStubbing.adp_stub_multiple_teams

        subject.team_id = 'SecondTeam'
        expect(subject.in_house?).to eq(true)
      end
    end

    describe '#valid_name_for' do
      it 'does not modify input when it already contains only valid characters' do
        input = 'Development App 123'
        expect(subject.send(:valid_name_for, input)).to eq(input)
      end

      it 'sanitizes invalid characters and appends md5 hash when input changed' do
        input = 'Development App. λ@&*"'
        expected = 'Development App  ' + Digest::MD5.hexdigest(input)
        expect(subject.send(:valid_name_for, input)).to eq(expected)
      end
    end

    describe '#create_app' do
      it 'should make a request create an explicit app id' do
        response = subject.create_app!(:explicit, 'Production App', 'tools.fastlane.spaceship.some-explicit-app')
        expect(response['isWildCard']).to eq(false)
        expect(response['name']).to eq('Production App')
        expect(response['identifier']).to eq('tools.fastlane.spaceship.some-explicit-app')
      end

      it 'should make a request create a wildcard app id' do
        response = subject.create_app!(:wildcard, 'Development App', 'tools.fastlane.spaceship.*')
        expect(response['isWildCard']).to eq(true)
        expect(response['name']).to eq('Development App')
        expect(response['identifier']).to eq('tools.fastlane.spaceship.*')
      end

      it 'does not modify input when it already contains only valid characters' do
        response = subject.create_app!(:explicit, 'pp Test 1ed9e25c93ac7142ff9df53e7f80e84c', 'tools.fastlane.spaceship.some-explicit-app')
        expect(response['isWildCard']).to eq(false)
        expect(response['name']).to eq('pp Test 1ed9e25c93ac7142ff9df53e7f80e84c')
        expect(response['identifier']).to eq('tools.fastlane.spaceship.some-explicit-app')
      end

      it 'should make a request create an explicit app id with push feature' do
        payload = {}
        payload[Spaceship.app_service.push_notification.on.service_id] = Spaceship.app_service.push_notification.on
        response = subject.create_app!(:explicit, 'Production App', 'tools.fastlane.spaceship.some-explicit-app', enable_services: payload)
        expect(response['enabledFeatures']).to(include("push"))
        expect(response['identifier']).to eq('tools.fastlane.spaceship.some-explicit-app')
      end
    end

    describe '#delete_app!' do
      it 'should make a request to delete the app' do
        response = subject.delete_app!('LXD24VUE49')
        expect(response['resultCode']).to eq(0)
      end
    end

    describe '#create_app_group' do
      it 'should make a request create an app group' do
        response = subject.create_app_group!('Production App Group', 'group.tools.fastlane.spaceship')
        expect(response['name']).to eq('Production App Group')
        expect(response['identifier']).to eq('group.tools.fastlane')
      end
    end

    describe '#delete_app_group' do
      it 'should make a request to delete the app group' do
        response = subject.delete_app_group!('2GKKV64NUG')
        expect(response['resultCode']).to eq(0)
      end
    end

    describe "#paging" do
      it "default page size is correct" do
        expect(subject.page_size).to eq(500)
      end

      it "Properly pages if required with support for a custom page size" do
        allow(subject).to receive(:page_size).and_return(8)

        expect(subject.devices.count).to eq(9)
        expect(subject.devices.last['name']).to eq("The last phone")
      end
    end

    describe '#devices' do
      let(:devices) { subject.devices }
      it 'returns a list of device hashes' do
        expect(devices).to be_instance_of(Array)
        expect(devices.first.keys).to eq(["deviceId", "name", "deviceNumber", "devicePlatform", "status", "model", "deviceClass"])
      end
    end

    describe '#certificates' do
      let(:certificates) { subject.certificates(["5QPB9NHCEI"]) }
      it 'returns a list of certificates hashes' do
        expect(certificates).to be_instance_of(Array)
        expect(certificates.first.keys).to eq(
          %w(certRequestId name statusString dateRequestedString dateRequested
             dateCreated expirationDate expirationDateString ownerType ownerName
             ownerId canDownload canRevoke certificateId certificateStatusCode
             certRequestStatusCode certificateTypeDisplayId serialNum typeString)
        )
      end
    end

    describe "#create_device" do
      it "works as expected when the name is free" do
        device = subject.create_device!("Demo Device", "7f6c8dc83d77134b5a3a1c53f1202b395b04482b")
        expect(device['name']).to eq("Demo Device")
        expect(device['deviceNumber']).to eq("7f6c8dc83d77134b5a3a1c53f1202b395b04482b")
        expect(device['devicePlatform']).to eq('ios')
        expect(device['status']).to eq('c')
      end
    end

    describe '#provisioning_profiles' do
      it 'makes a call to the developer portal API' do
        profiles = subject.provisioning_profiles
        expect(profiles).to be_instance_of(Array)
        expect(profiles.sample.keys).to include("provisioningProfileId",
                                                "name",
                                                "status",
                                                "type",
                                                "distributionMethod",
                                                "proProPlatform",
                                                "version",
                                                "dateExpire",
                                                "managingApp",
                                                "deviceIds",
                                                "certificateIds")
        expect(a_request(:post, 'https://developer.apple.com/services-account/QH65B2/account/ios/profile/listProvisioningProfiles.action')).to have_been_made
      end
    end

    describe '#provisioning_profiles_via_xcode_api' do
      it 'makes a call to the developer portal API' do
        profiles = subject.provisioning_profiles_via_xcode_api
        expect(profiles).to be_instance_of(Array)
        expect(profiles.sample.keys).to include("provisioningProfileId",
                                                "name",
                                                "status",
                                                "type",
                                                "distributionMethod",
                                                "proProPlatform",
                                                "version",
                                                "dateExpire",
                                                # "managingApp", not all profiles have it
                                                "deviceIds",
                                                "appId",
                                                "certificateIds")
        expect(a_request(:post, /developerservices2\.apple\.com/)).to have_been_made
      end
    end

    describe "#create_provisioning_profile" do
      it "works when the name is free" do
        response = subject.create_provisioning_profile!("net.sunapps.106 limited", "limited", 'R9YNDTPLJX', ['C8DL7464RQ'], ['C8DLAAAARQ'])
        expect(response.keys).to include('name', 'status', 'type', 'appId', 'deviceIds')
        expect(response['distributionMethod']).to eq('limited')
      end

      it "works when the name is already taken" do
        error_text = 'Multiple profiles found with the name &#x27;Test Name 3&#x27;.  Please remove the duplicate profiles and try again.\nThere are no current certificates on this team matching the provided certificate IDs.' # not ", as this would convert the \n
        expect do
          response = subject.create_provisioning_profile!("taken", "limited", 'R9YNDTPLJX', ['C8DL7464RQ'], ['C8DLAAAARQ'])
        end.to raise_error(Spaceship::Client::UnexpectedResponse, error_text)
      end

      it "works when subplatform is null and mac is false" do
        response = subject.create_provisioning_profile!("net.sunapps.106 limited", "limited", 'R9YNDTPLJX', ['C8DL7464RQ'], ['C8DLAAAARQ'], mac: false, sub_platform: nil)
        expect(response.keys).to include('name', 'status', 'type', 'appId', 'deviceIds')
        expect(response['distributionMethod']).to eq('limited')
      end

      it "works when template name is specified" do
        template_name = 'Subscription Service iOS (dist)'
        response = subject.create_provisioning_profile!("net.sunapps.106 limited", "limited", 'R9YNDTPLJX', ['C8DL7464RQ'], [], mac: false, sub_platform: nil, template_name: template_name)
        expect(response.keys).to include('name', 'status', 'type', 'appId', 'deviceIds', 'template')
        expect(response['template']['purposeDisplayName']).to eq(template_name)
      end
    end

    describe '#delete_provisioning_profile!' do
      it 'makes a request to delete a provisioning profile' do
        response = subject.delete_provisioning_profile!('2MAY7NPHRU')
        expect(response['resultCode']).to eq(0)
      end
    end

    describe '#repair_provisioning_profile!' do
      let(:api_root) { 'https://developer.apple.com/services-account/QH65B2/account/' }
      let(:response_headers) { { 'Content-Type' => 'application/json' } }
      let(:repair_params) do
        {
          teamId: 'XXXXXXXXXX',
          provisioningProfileId: 'PP00000006',
          provisioningProfileName: 'Le Profile Name',
          appIdId: '2UMR2S6P4L',
          distributionType: 'store',
          certificateIds: 'XC5PH8D47H,C8DL7464RQ',
          deviceIds: 'AAAAAAAAAA'
        }
      end

      def stub_repair(platform: 'ios', **request)
        stub_request(:post, api_root + "#{platform}/profile/regenProvisioningProfile.action").
          with(**request).
          to_return(status: 200, body: PortalStubbing.adp_read_fixture_file('repair_profile_success.json'), headers: response_headers)
      end

      def repair_profile(device_ids: ['AAAAAAAAAA'], **options)
        subject.repair_provisioning_profile!('PP00000006', 'Le Profile Name', 'store', '2UMR2S6P4L', ['XC5PH8D47H', 'C8DL7464RQ'], device_ids, **options)
      end

      { false => 'ios', true => 'mac' }.each do |mac, platform|
        it "sends the profile's details on #{platform}, and returns the repaired profile" do
          stub_repair(platform: platform, body: repair_params)

          profile = repair_profile(mac: mac)

          expect(profile['provisioningProfileId']).to eq('68M4242AAA')
          expect(profile['name']).to eq('Le Profile Name')
        end
      end

      it 'sends the sub platform and the template when they are given' do
        repair = stub_repair(body: repair_params.merge(subPlatform: 'tvOS', template: 'Subscription Service (dist)'))

        repair_profile(sub_platform: 'tvOS', template_name: 'Subscription Service (dist)')

        expect(repair).to have_been_requested
      end

      it 'sends every device' do
        # Not a hash: WebMock would only compare the last of the repeated deviceIds
        repair = stub_repair(body: /deviceIds=AAAAAAAAAA&deviceIds=BBBBBBBBBB/)

        repair_profile(device_ids: ['AAAAAAAAAA', 'BBBBBBBBBB'])

        expect(repair).to have_been_requested
      end

      it 'fetches a new CSRF token, even when one is cached' do
        profiles = PortalStubbing.adp_read_fixture_file('listProvisioningProfiles.action.json')
        stub_request(:post, api_root + 'ios/profile/listProvisioningProfiles.action').
          to_return(status: 200, body: profiles, headers: response_headers.merge('csrf' => 'cached_token')).then.
          to_return(status: 200, body: profiles, headers: response_headers.merge('csrf' => 'new_token'))
        repair = stub_repair(headers: { 'csrf' => 'new_token' })

        subject.provisioning_profiles
        repair_profile

        expect(repair).to have_been_requested
      end
    end

    describe '#create_certificate' do
      let(:csr) { PortalStubbing.adp_read_fixture_file('certificateSigningRequest.certSigningRequest') }
      it 'makes a request to create a certificate' do
        response = subject.create_certificate!('BKLRAVXMGM', csr, '2HNR359G63')
        expect(response.keys).to include('certificateId', 'certificateType', 'statusString', 'expirationDate', 'certificate')
      end
    end

    describe '#revoke_certificate' do
      it 'makes a revoke request and returns the revoked certificate' do
        response = subject.revoke_certificate!('XC5PH8DAAA', 'R58UK2EAAA')
        expect(response.first.keys).to include('certificateId', 'certificateType', 'certificate')
      end
    end

    describe '#fetch_program_license_agreement_messages' do
      it 'makes a request to fetch all Program License Agreement warnings from Olympus' do
        # Stub the GET request that the method will make
        PortalStubbing.adp_stub_fetch_program_license_agreement_messages

        response = subject.fetch_program_license_agreement_messages

        # The method should make a GET request to this URL:
        expect(a_request(:get, 'https://appstoreconnect.apple.com/olympus/v1/contractMessages')).to have_been_made

        # The method should just return the "message" key's value(s) in an array.

        expected_first_message = "<b>Review the updated Paid Applications \
Schedule.</b><br />In order to update your existing apps, create \
new in-app purchases, and submit new apps to the App Store, the \
user with the Legal role (Team Agent) must review and accept the \
Paid Applications Schedule (Schedule 2 to the Apple Developer \
Program License Agreement) in the Agreements, Tax, and Banking \
module.<br /><br /> To accept this agreement, they must have \
already accepted the latest version of the Apple Developer \
Program License Agreement in their <a href=\"\
http://developer.apple.com/membercenter/index.action\">account on \
the developer website<a/>.<br />"

        expect(response.first).to eq(expected_first_message)
      end
    end

    describe '#describe_teams' do
      it 'returns the description of the available teams' do
        response = subject.describe_teams
        teams = response['teams']
        expect(teams).to be_instance_of(Array)
        teams.each do |team|
          program = team['program']
          expect(program['dateExpires']).to be_instance_of(Integer)
          expect(['active', 'expired']).to include(program['status'])
        end
      end
    end

  end

  describe 'keys api' do
    let(:api_root) { 'https://developer.apple.com/services-account/QH65B2/account/auth/key' }
    before do
      MockAPI::DeveloperPortalServer.post('/services-account/QH65B2/account/auth/key/:action') do
        {
          keys: []
        }
      end

      MockAPI::DeveloperPortalServer.post('/services-account/QH65B2/account/auth/key/v2/create') do
        {
          keys: []
        }
      end
    end

    describe '#list_keys' do
      it 'lists keys' do
        subject.list_keys
        expect(WebMock).to have_requested(:post, api_root + '/list')
      end
    end

    describe '#get_key' do
      it 'gets a key' do
        subject.get_key(id: '123')
        expect(WebMock).to have_requested(:post, api_root + '/get')
      end
    end

    describe '#download_key' do
      it 'downloads a key' do
        MockAPI::DeveloperPortalServer.get('/services-account/QH65B2/account/auth/key/download') do
          '----- BEGIN PRIVATE KEY -----'
        end
        subject.download_key(id: '123')
        expect(WebMock).to have_requested(:get, api_root + '/download?keyId=123&teamId=XXXXXXXXXX')
      end
    end

    describe '#create_key!' do
      it 'creates a key' do
        subject.create_key!(name: 'some name', service_configs: [])
        expect(WebMock).to have_requested(:post, api_root + '/v2/create')
      end

      it 'creates a key with APNS service' do
        apns_service_configs = {
          Spaceship::Portal::Key::APNS_ID => {
            identifiers: {},
            environment: "all",
            scope: "team"
          }
        }

        expected_params = {
          name: "Test Key",
          serviceConfigurationsRequests: [
            {
              serviceId: Spaceship::Portal::Key::APNS_ID,
              isNew: true,
              identifiers: {},
              environment: "all",
              scope: "team"
            }
          ],
          teamId: "XXXXXXXXXX"
        }

        subject.create_key!(name: "Test Key", service_configs: apns_service_configs)
        expect(WebMock).to have_requested(:post, api_root + '/v2/create').
          with(body: expected_params.to_json, headers: { 'Content-Type' => 'application/json' })
      end

      it 'creates a key with DEVICE_CHECK service' do
        device_check_service_configs = {
          Spaceship::Portal::Key::DEVICE_CHECK_ID => {
            identifiers: {}
          }
        }

        expected_params = {
          name: "Test Key",
          serviceConfigurationsRequests: [
            {
              serviceId: Spaceship::Portal::Key::DEVICE_CHECK_ID,
              isNew: true,
              identifiers: {}
            }
          ],
          teamId: "XXXXXXXXXX"
        }

        subject.create_key!(name: "Test Key", service_configs: device_check_service_configs)
        expect(WebMock).to have_requested(:post, api_root + '/v2/create').
          with(body: expected_params.to_json, headers: { 'Content-Type' => 'application/json' })
      end

      it 'creates a key with MUSIC_KIT service' do
        music_kit_service_configs = {
          Spaceship::Portal::Key::MUSIC_KIT_ID => {
            identifiers: {
              music: ["4H4P58CJTN"]
            }
          }
        }

        expected_params = {
          name: "Test Key",
          serviceConfigurationsRequests: [
            {
              serviceId: Spaceship::Portal::Key::MUSIC_KIT_ID,
              isNew: true,
              identifiers: {
                music: ["4H4P58CJTN"]
              }
            }
          ],
          teamId: "XXXXXXXXXX"
        }

        subject.create_key!(name: "Test Key", service_configs: music_kit_service_configs)
        expect(WebMock).to have_requested(:post, api_root + '/v2/create').
          with(body: expected_params.to_json, headers: { 'Content-Type' => 'application/json' })
      end
    end

    describe 'revoke_key!' do
      it 'revokes a key' do
        subject.revoke_key!(id: '123')
        expect(WebMock).to have_requested(:post, api_root + '/revoke')
      end
    end
  end

  describe 'website push api' do
    let(:response_headers) { { 'Content-Type' => 'application/json' } }

    { false => 'ios', true => 'mac' }.each do |mac, platform|
      context "on #{platform}" do
        let(:api_root) { "https://developer.apple.com/services-account/QH65B2/account/#{platform}/identifiers/" }

        describe '#create_website_push!' do
          it 'sends the name and identifier, and returns the created website push' do
            stub_request(:post, api_root + 'addWebsitePushId.action').
              with(body: { name: 'Fastlane Website Push', identifier: 'web.com.fastlane.example', teamId: 'XXXXXXXXXX' }).
              to_return(status: 200, body: PortalStubbing.adp_read_fixture_file('addWebsitePushId.action.json'), headers: response_headers)

            website_push = subject.create_website_push!('Fastlane Website Push', 'web.com.fastlane.example', mac: mac)

            expect(website_push['websitePushId']).to eq('AXUVGTHPF6')
            expect(website_push['identifier']).to eq('web.com.fastlane.example')
          end
        end

        describe '#delete_website_push!' do
          it 'sends the website push id' do
            stub_request(:post, api_root + 'deleteWebsitePushId.action').
              with(body: { websitePushId: 'R7878HDXC3', teamId: 'XXXXXXXXXX' }).
              to_return(status: 200, body: PortalStubbing.adp_read_fixture_file('deleteWebsitePushId.action.json'), headers: response_headers)

            response = subject.delete_website_push!('R7878HDXC3', mac: mac)

            expect(response['resultCode']).to eq(0)
          end
        end
      end
    end
  end

  describe 'merchant api' do
    let(:api_root) { 'https://developer.apple.com/services-account/QH65B2/account/ios/identifiers/' }
    let(:json_headers) { { 'Content-Type' => 'application/json', 'csrf' => 'merchant_token', 'csrf_ts' => '123123' } }
    let(:merchant) { { 'omcId' => 'LM3IY56BXC', 'name' => 'ExampleApp Production', 'identifier' => 'merchant.com.example.app.production' } }
    before do
      MockAPI::DeveloperPortalServer.post('/services-account/QH65B2/account/ios/identifiers/:action') do
        {
          identifierList: [],
          omcId: []
        }
      end

      stub_request(:post, %r{https://developer.apple.com/services-account/QH65B2/account/mac/identifiers/(listOMCs|addOMC|deleteOMC)\.action}).
        to_return(status: 404, body: { resultCode: 1003, resultString: 'Not Found', userString: 'Not Found', httpCode: 404 }.to_json, headers: json_headers)
    end

    describe '#merchants' do
      it 'lists merchants' do
        subject.merchants
        expect(WebMock).to have_requested(:post, api_root + 'listOMCs.action')
      end

      [false, true].each do |mac|
        it "lists and paginates merchants through the iOS endpoint with mac: #{mac}" do
          allow(subject).to receive(:page_size).and_return(1)
          stub_request(:post, api_root + 'listOMCs.action').
            with(body: { teamId: 'XXXXXXXXXX', pageNumber: '1', pageSize: '1', sort: 'name=asc' }).
            to_return(status: 200, body: { identifierList: [merchant] }.to_json, headers: json_headers)
          stub_request(:post, api_root + 'listOMCs.action').
            with(body: { teamId: 'XXXXXXXXXX', pageNumber: '2', pageSize: '1', sort: 'name=asc' }).
            to_return(status: 200, body: { identifierList: [] }.to_json, headers: json_headers)

          expect(subject.merchants(mac: mac)).to eq([merchant])
          expect(WebMock).to have_requested(:post, api_root + 'listOMCs.action').twice
        end
      end
    end

    describe '#create_merchant!' do
      it 'creates a merchant' do
        subject.create_merchant!('ExampleApp Production', 'merchant.com.example.app.production')
        expect(WebMock).to have_requested(:post, api_root + 'addOMC.action').with(body: { name: 'ExampleApp Production', identifier: 'merchant.com.example.app.production', teamId: 'XXXXXXXXXX' })
      end

      [false, true].each do |mac|
        it "creates a merchant through the iOS endpoint with mac: #{mac}" do
          stub_request(:post, api_root + 'listOMCs.action').
            to_return(status: 200, body: { identifierList: [] }.to_json, headers: json_headers)
          stub_request(:post, api_root + 'addOMC.action').
            with(body: { name: merchant['name'], identifier: merchant['identifier'], teamId: 'XXXXXXXXXX' }, headers: { 'csrf' => 'merchant_token' }).
            to_return(status: 200, body: { omcId: merchant }.to_json, headers: json_headers)

          expect(subject.create_merchant!(merchant['name'], merchant['identifier'], mac: mac)).to eq(merchant)
          expect(WebMock).to have_requested(:post, api_root + 'addOMC.action')
        end
      end
    end

    describe '#delete_merchant!' do
      it 'deletes a merchant' do
        subject.delete_merchant!('LM3IY56BXC')
        expect(WebMock).to have_requested(:post, api_root + 'deleteOMC.action').with(body: { omcId: 'LM3IY56BXC', teamId: 'XXXXXXXXXX' })
      end

      [false, true].each do |mac|
        it "deletes a merchant through the iOS endpoint with mac: #{mac}" do
          stub_request(:post, api_root + 'listOMCs.action').
            to_return(status: 200, body: { identifierList: [] }.to_json, headers: json_headers)
          stub_request(:post, api_root + 'deleteOMC.action').
            with(body: { omcId: merchant['omcId'], teamId: 'XXXXXXXXXX' }, headers: { 'csrf' => 'merchant_token' }).
            to_return(status: 200, body: { resultCode: 0 }.to_json, headers: json_headers)

          expect(subject.delete_merchant!(merchant['omcId'], mac: mac)).to eq('resultCode' => 0)
          expect(WebMock).to have_requested(:post, api_root + 'deleteOMC.action')
        end
      end
    end
  end

  describe 'merchant domain api' do
    let(:api_root) { 'https://developer.apple.com/services-account/QH65B2/account/ios/identifiers/' }
    let(:json_headers) { { 'Content-Type' => 'application/json' } }
    let(:domain_list) do
      {
        domainList: [{
          displayId: '5Y57MLHP2K',
          name: 'payments.example.com',
          status: 'pending',
          path: 'https://payments.example.com/.well-known/apple-developer-merchantid-domain-association.txt',
          canVerify: true
        }]
      }.to_json
    end
    let(:verification_file) { PortalStubbing.adp_read_fixture_file('downloadDomainVerificationFile.txt') }

    before do
      # the domain endpoints fetch their csrf token by listing the merchants first
      MockAPI::DeveloperPortalServer.post('/services-account/QH65B2/account/ios/identifiers/:action') do
        {
          identifierList: [],
          omcId: []
        }
      end

      stub_request(:post, api_root + 'listDomainsForMerchant').to_return(status: 200, body: domain_list, headers: json_headers)
      stub_request(:post, api_root + 'registerDomain').to_return(status: 200, body: domain_list, headers: json_headers)
      stub_request(:post, api_root + 'removeDomain').to_return(status: 200, body: '{}', headers: json_headers)
      stub_request(:post, api_root + 'verifyDomain').to_return(status: 200, body: '{}', headers: json_headers)
      stub_request(:get, /downloadDomainVerificationFile/).to_return(status: 200, body: verification_file)
    end

    describe 'with mac: true' do
      before do
        stub_request(:any, %r{https://developer.apple.com/services-account/QH65B2/account/mac/identifiers/(listDomainsForMerchant|registerDomain|removeDomain|verifyDomain|downloadDomainVerificationFile)}).
          to_return(status: 404, body: { resultCode: 1003, resultString: 'Not Found', userString: 'Not Found', httpCode: 404 }.to_json, headers: json_headers)
      end

      it 'lists the domains through the iOS endpoint' do
        expect(subject.merchant_domains('LM3IY56BXC', mac: true).count).to eq(1)
        expect(WebMock).to have_requested(:post, api_root + 'listDomainsForMerchant')
      end

      it 'registers a domain through the iOS endpoint' do
        expect(subject.create_merchant_domain!('LM3IY56BXC', 'payments.example.com', mac: true)['displayId']).to eq('5Y57MLHP2K')
        expect(WebMock).to have_requested(:post, api_root + 'registerDomain')
      end

      it 'deletes a domain through the iOS endpoint' do
        subject.delete_merchant_domain!('5Y57MLHP2K', 'LM3IY56BXC', mac: true)
        expect(WebMock).to have_requested(:post, api_root + 'removeDomain')
      end

      it 'verifies a domain through the iOS endpoint' do
        subject.merchant_domain_verify('5Y57MLHP2K', mac: true)
        expect(WebMock).to have_requested(:post, api_root + 'verifyDomain')
      end

      it 'downloads the domain association file through the iOS endpoint' do
        expect(subject.merchant_domain_get_verification_file('5Y57MLHP2K', mac: true)).to eq(verification_file)
        expect(WebMock).to have_requested(:get, api_root + 'downloadDomainVerificationFile?domainId=5Y57MLHP2K&teamId=XXXXXXXXXX')
      end
    end

    describe '#merchant_domains' do
      it 'lists the domains of a merchant' do
        domains = subject.merchant_domains('LM3IY56BXC')
        expect(WebMock).to have_requested(:post, api_root + 'listDomainsForMerchant').with(body: { merchantId: 'LM3IY56BXC', teamId: 'XXXXXXXXXX' })
        expect(domains.count).to eq(1)
        expect(domains.first['displayId']).to eq('5Y57MLHP2K')
      end
    end

    describe '#create_merchant_domain!' do
      it 'registers a domain and returns just the new domain' do
        domain = subject.create_merchant_domain!('LM3IY56BXC', 'payments.example.com')
        expect(WebMock).to have_requested(:post, api_root + 'registerDomain').with(body: { domainName: 'payments.example.com', merchantId: 'LM3IY56BXC', teamId: 'XXXXXXXXXX' })
        expect(domain['displayId']).to eq('5Y57MLHP2K')
      end
    end

    describe '#delete_merchant_domain!' do
      it 'deletes a domain' do
        subject.delete_merchant_domain!('5Y57MLHP2K', 'LM3IY56BXC')
        expect(WebMock).to have_requested(:post, api_root + 'removeDomain').with(body: { domainId: '5Y57MLHP2K', merchantId: 'LM3IY56BXC', teamId: 'XXXXXXXXXX' })
      end
    end

    describe '#merchant_domain_verify' do
      it 'asks Apple to verify a domain' do
        subject.merchant_domain_verify('5Y57MLHP2K')
        expect(WebMock).to have_requested(:post, api_root + 'verifyDomain').with(body: { domainId: '5Y57MLHP2K', teamId: 'XXXXXXXXXX' })
      end
    end

    describe '#merchant_domain_get_verification_file' do
      let(:error_text) { /^Couldn't download verification file, got this instead:/ }

      it 'downloads the domain association file' do
        file = subject.merchant_domain_get_verification_file('5Y57MLHP2K')
        expect(WebMock).to have_requested(:get, api_root + 'downloadDomainVerificationFile?domainId=5Y57MLHP2K&teamId=XXXXXXXXXX')
        expect(file).to eq(verification_file)
      end

      it 'decodes the file as url-safe base64' do
        # the file uses `-` and `_`, so decoding it as standard base64 silently
        # corrupts every byte that follows the first of them
        file = subject.merchant_domain_get_verification_file('5Y57MLHP2K')
        expect(Base64.urlsafe_decode64(file.delete("\r\n"))).to include('Apple Inc.')
        expect(Base64.decode64(file)).to_not(include('Apple Inc.'))
      end

      it "raises when the file isn't signed by Apple" do
        stub_request(:get, /downloadDomainVerificationFile/).to_return(status: 200, body: Base64.urlsafe_encode64('not a pkcs#7 blob'))

        expect do
          subject.merchant_domain_get_verification_file('5Y57MLHP2K')
        end.to raise_error(Spaceship::Client::UnexpectedResponse, error_text)
      end

      it "raises when the response isn't base64 at all" do
        stub_request(:get, /downloadDomainVerificationFile/).to_return(status: 200, body: PortalStubbing.adp_read_fixture_file('download_certificate_failure.html'))

        expect do
          subject.merchant_domain_get_verification_file('5Y57MLHP2K')
        end.to raise_error(Spaceship::Client::UnexpectedResponse, error_text)
      end

      it 'raises when Apple returns an error payload with a 200' do
        stub_request(:get, /downloadDomainVerificationFile/).to_return(status: 200, body: { resultCode: 1100, userString: 'You are not permitted to download this file.' }.to_json, headers: json_headers)

        expect do
          subject.merchant_domain_get_verification_file('5Y57MLHP2K')
        end.to raise_error(Spaceship::Client::UnexpectedResponse, error_text)
      end

      it 'raises when the download fails' do
        stub_request(:get, /downloadDomainVerificationFile/).to_return(status: 404, body: PortalStubbing.adp_read_fixture_file('download_certificate_failure.html'))

        expect do
          subject.merchant_domain_get_verification_file('5Y57MLHP2K')
        end.to raise_error(Spaceship::Client::UnexpectedResponse, error_text)
      end
    end
  end
end

require "produce/service"
require "produce/developer_center"

describe Produce::Service do
  let(:fake_token) { double("connect_api_token", in_house: false) }
  let(:api_key) { { key_id: "abc", issuer_id: "def", key: "fake" } }

  def config_with(overrides = {})
    Produce.config = FastlaneCore::Configuration.create(Produce::Options.available_options, {
      app_identifier: "com.example.app",
      username: "person@example.com",
      team_id: "TEAMID1234",
      team_name: "Example Team"
    }.merge(overrides))
  end

  describe "#available_services" do
    let(:fake_bundle_id) { double("service_bundle_id", name: "Example") }

    before do
      config_with
      allow_any_instance_of(Produce::Service).to receive(:bundle_id).and_return(fake_bundle_id)
    end

    it "fails with a clear message with an API key, without calling Apple" do
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
      expect(Spaceship::ConnectAPI::Capabilities).not_to receive(:all)

      expect do
        Produce::Service.available_services(nil, [])
      end.to raise_error(FastlaneCore::Interface::FastlaneError, %r{needs a username/password login session})
    end

    it "lists the capabilities with an Apple ID login" do
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      capabilities = [double("capability")]
      expect(Spaceship::ConnectAPI::Capabilities).to receive(:all).and_return(capabilities)

      expect(Produce::Service.available_services(nil, [])).to eq(capabilities)
    end
  end

  describe "#update (App Store Connect API key path)" do
    def options_with(services)
      option_class = Class.new
      option_class.attr_accessor(:__hash__)
      Produce::DeveloperCenter::ALLOWED_SERVICES.keys.each { |service| option_class.attr_accessor(service) }
      options = option_class.new
      options.__hash__ = {}
      services.each do |key, value|
        options.__hash__[key] = true
        options.send("#{key}=", value)
      end
      options
    end

    it "fails fast when a portal-unsupported capability is requested with an API key" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
      fake_bundle_id = double("service_bundle_id")
      allow_any_instance_of(Produce::Service).to receive(:bundle_id).and_return(fake_bundle_id)
      expect(fake_bundle_id).not_to receive(:update_capability)

      expect do
        Produce::Service.new.update(true, options_with(increased_memory_limit: "on"))
      end.to raise_error(FastlaneCore::Interface::FastlaneError, %r{not in the App Store Connect API \(spec 4\.6\.1\) and require a username/password login session})
    end

    it "fails fast for fonts, which the API doesn't accept either" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
      fake_bundle_id = double("service_bundle_id")
      allow_any_instance_of(Produce::Service).to receive(:bundle_id).and_return(fake_bundle_id)
      expect(fake_bundle_id).not_to receive(:update_capability)

      expect do
        Produce::Service.new.update(true, options_with(fonts: "on", push_notification: "on"))
      end.to raise_error(FastlaneCore::Interface::FastlaneError, /Cannot modify 'fonts'/)
    end

    it "lists as API-key unsupported exactly the services whose capability type is outside Apple's CapabilityType" do
      # The CapabilityType enum of the App Store Connect API (OpenAPI 4.6): the only types it accepts
      capability_types = %w(ICLOUD IN_APP_PURCHASE GAME_CENTER PUSH_NOTIFICATIONS WALLET INTER_APP_AUDIO MAPS ASSOCIATED_DOMAINS PERSONAL_VPN APP_GROUPS HEALTHKIT
                            HOMEKIT WIRELESS_ACCESSORY_CONFIGURATION APPLE_PAY DATA_PROTECTION SIRIKIT NETWORK_EXTENSIONS MULTIPATH HOT_SPOT NFC_TAG_READING CLASSKIT
                            AUTOFILL_CREDENTIAL_PROVIDER ACCESS_WIFI_INFORMATION NETWORK_CUSTOM_PROTOCOL COREMEDIA_HLS_LOW_LATENCY SYSTEM_EXTENSION_INSTALL
                            USER_MANAGEMENT APPLE_ID_AUTH)
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      fake_bundle_id = double("service_bundle_id")
      allow_any_instance_of(Produce::Service).to receive(:bundle_id).and_return(fake_bundle_id)
      sent = []
      allow(fake_bundle_id).to receive(:update_capability) { |type, **| sent << type }
      values = { data_protection: "complete", game_center: "ios", icloud: "xcode6_compatible" }

      outside = Produce::DeveloperCenter::ALLOWED_SERVICES.keys.select do |service|
        sent.clear
        Produce::Service.new.update(true, options_with(service => values.fetch(service, "on")))
        (sent - capability_types).any?
      end

      expect(Produce::DeveloperCenter::PORTAL_UNSUPPORTED_SERVICES).to match_array(outside)
    end

    it "fails fast for disabling too — the API rejects these types either way" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
      fake_bundle_id = double("service_bundle_id")
      allow_any_instance_of(Produce::Service).to receive(:bundle_id).and_return(fake_bundle_id)
      expect(fake_bundle_id).not_to receive(:update_capability)

      expect do
        Produce::Service.new.update(false, options_with(extended_virtual_address_space: "off"))
      end.to raise_error(FastlaneCore::Interface::FastlaneError, %r{require a username/password login session})
    end

    it "lets other capabilities through with an API key" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
      fake_bundle_id = double("service_bundle_id")
      allow_any_instance_of(Produce::Service).to receive(:bundle_id).and_return(fake_bundle_id)
      expect(fake_bundle_id).to receive(:update_capability).with(
        Spaceship::ConnectAPI::BundleIdCapability::Type::PUSH_NOTIFICATIONS, enabled: true
      )

      expect(Produce::Service.new.update(true, options_with(push_notification: "on"))).to eq(1)
    end

    it "lets portal-unsupported capabilities through with a session login" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      fake_bundle_id = double("service_bundle_id")
      allow_any_instance_of(Produce::Service).to receive(:bundle_id).and_return(fake_bundle_id)
      expect(fake_bundle_id).to receive(:update_capability).with(
        Spaceship::ConnectAPI::BundleIdCapability::Type::INCREASED_MEMORY_LIMIT, enabled: true
      )

      expect(Produce::Service.new.update(true, options_with(increased_memory_limit: "on"))).to eq(1)
    end

    it "sends the DriverKit capability IDs the Developer Portal accepts" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      fake_bundle_id = double("service_bundle_id")
      allow_any_instance_of(Produce::Service).to receive(:bundle_id).and_return(fake_bundle_id)
      sent = []
      allow(fake_bundle_id).to receive(:update_capability) { |type, **| sent << type }

      services = [:driver_kit, :driver_kit_endpoint_security, :driver_kit_family_hid_device, :driver_kit_family_networking,
                  :driver_kit_family_serial, :driver_kit_hid_event_service, :driver_kit_transport_hid]
      Produce::Service.new.update(true, options_with(services.to_h { |service| [service, "on"] }))

      expect(sent).to contain_exactly("DRIVERKIT_PUBLIC", "DRIVERKIT_ENDPOINT_SECURITY_PUB", "DRIVERKIT_FAMILY_HIDDEVICE_PUB",
                                      "DRIVERKIT_FAMILY_NETWORKING_PUB", "DRIVERKIT_FAMILY_SERIAL_PUB",
                                      "DRIVERKIT_FAMILY_HIDEVENTSERVICE_PUB", "DRIVERKIT_TRANSPORT_HID_PUB")
    end
  end

  describe "#bundle_id" do
    it "authenticates with the App Store Connect API key when configured" do
      config_with(api_key: api_key)
      allow(Spaceship::ConnectAPI::Token).to receive(:from).and_return(fake_token)
      expect(Spaceship::ConnectAPI).to receive(:client=)
      expect(Spaceship).not_to receive(:login)
      found_bundle_id = double("bundle_id")
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).with("com.example.app").and_return(found_bundle_id)

      result = Produce::Service.new.bundle_id

      expect(result).to eq(found_bundle_id)
    end

    it "falls back to session-based login when no API key is configured and no token exists" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      expect(Spaceship).to receive(:login).with("person@example.com", nil)
      expect(Spaceship).to receive(:select_team)
      found_bundle_id = double("bundle_id")
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).with("com.example.app").and_return(found_bundle_id)

      result = Produce::Service.new.bundle_id

      expect(result).to eq(found_bundle_id)
    end

    it "reuses a token already set by another lane instead of logging in again" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
      expect(Spaceship).not_to receive(:login)
      found_bundle_id = double("bundle_id")
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).with("com.example.app").and_return(found_bundle_id)

      result = Produce::Service.new.bundle_id

      expect(result).to eq(found_bundle_id)
    end

    it "does not crash when the active config has no :api_key option at all (e.g. modify_services)" do
      # Mirrors Fastlane::Actions::ModifyServicesAction.available_options, which never declares
      # :api_key/:api_key_path - Produce.config[:api_key] would raise before reaching the
      # session-login fallback.
      narrow_options = [
        FastlaneCore::ConfigItem.new(key: :username, description: "Username"),
        FastlaneCore::ConfigItem.new(key: :app_identifier, description: "App Identifier"),
        FastlaneCore::ConfigItem.new(key: :team_id, description: "Team ID", optional: true)
      ]
      Produce.config = FastlaneCore::Configuration.create(narrow_options, {
        username: "person@example.com",
        app_identifier: "com.example.app",
        team_id: "TEAMID1234"
      })
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      expect(Spaceship).to receive(:login).with("person@example.com", nil)
      expect(Spaceship).to receive(:select_team)
      found_bundle_id = double("bundle_id")
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).with("com.example.app").and_return(found_bundle_id)

      result = Produce::Service.new.bundle_id

      expect(result).to eq(found_bundle_id)
    end

    it "memoizes the bundle_id across calls instead of re-authenticating" do
      config_with(api_key: api_key)
      allow(Spaceship::ConnectAPI::Token).to receive(:from).and_return(fake_token)
      allow(Spaceship::ConnectAPI).to receive(:client=)
      found_bundle_id = double("bundle_id")
      expect(Spaceship::ConnectAPI::BundleId).to receive(:find).once.and_return(found_bundle_id)

      instance = Produce::Service.new
      instance.bundle_id
      result = instance.bundle_id

      expect(result).to eq(found_bundle_id)
    end
  end
end

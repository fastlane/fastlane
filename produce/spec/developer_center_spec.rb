require "produce/developer_center"

describe Produce::DeveloperCenter do
  let(:fake_token) { double("connect_api_token", in_house: false) }
  let(:api_key) { { key_id: "abc", issuer_id: "def", key: "fake" } }

  def config_with(overrides = {})
    Produce.config = FastlaneCore::Configuration.create(Produce::Options.available_options, {
      app_identifier: "com.example.app",
      app_name: "Example App",
      username: "person@example.com",
      team_id: "TEAMID1234",
      team_name: "Example Team",
      skip_itc: true
    }.merge(overrides))
  end

  describe "#using_connect_api?" do
    it "is true after #login authenticates with produce's own :api_key" do
      config_with(api_key: api_key)
      allow(Spaceship::ConnectAPI::Token).to receive(:from).and_return(fake_token)
      allow(Spaceship::ConnectAPI).to receive(:client=)
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)

      instance = Produce::DeveloperCenter.new
      instance.send(:login)

      expect(instance.send(:using_connect_api?)).to eq(true)
    end

    it "is true when a token was already set by another lane (e.g. app_store_connect_api_key), even though produce's own :api_key is unset" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
      expect(Spaceship).not_to receive(:login)

      instance = Produce::DeveloperCenter.new
      instance.send(:login)

      expect(instance.send(:using_connect_api?)).to eq(true)
    end

    it "is false after a session-based login, with neither :api_key nor an existing token" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      allow(Spaceship).to receive(:login)
      allow(Spaceship).to receive(:select_team)

      instance = Produce::DeveloperCenter.new
      instance.send(:login)

      expect(instance.send(:using_connect_api?)).to eq(false)
    end
  end

  describe "#create_new_app (App Store Connect API key path)" do
    before do
      config_with(api_key: api_key)
      allow(Spaceship::ConnectAPI::Token).to receive(:from).and_return(fake_token)
      allow(Spaceship::ConnectAPI).to receive(:client=)
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
    end

    it "does nothing but log when the app already exists" do
      existing_app = double("existing_bundle_id")
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).with("com.example.app").and_return(existing_app)
      expect(Spaceship::ConnectAPI::BundleId).not_to receive(:create)

      instance = Produce::DeveloperCenter.new
      instance.send(:login)
      result = instance.create_new_app

      expect(result).to eq(true)
    end

    it "creates the app via the App Store Connect API when it doesn't exist yet" do
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).with("com.example.app").and_return(nil)
      created_app = double("created_bundle_id", id: "ABC123")
      expect(Spaceship::ConnectAPI::BundleId).to receive(:create).with(
        name: "Example App",
        platform: "IOS",
        identifier: "com.example.app"
      ).and_return(created_app)
      expect(Produce::Service).not_to receive(:new)

      instance = Produce::DeveloperCenter.new
      instance.send(:login)
      result = instance.create_new_app

      expect(result).to eq(true)
    end

    it "enables inline capabilities via the API instead of erroring, skipping ones marked off" do
      config_with(api_key: api_key, enable_services: { push_notification: "on", app_group: "off" })
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).and_return(nil)
      created_app = double("created_bundle_id", id: "ABC123")
      allow(Spaceship::ConnectAPI::BundleId).to receive(:create).and_return(created_app)

      fake_service = instance_double(Produce::Service)
      expect(Produce::Service).to receive(:new).and_return(fake_service)
      expect(fake_service).to receive(:update) do |on, options|
        expect(on).to eq(true)
        expect(options.push_notification).to eq("on")
        expect(options.app_group).to be_nil
      end

      instance = Produce::DeveloperCenter.new
      instance.send(:login)
      result = instance.create_new_app

      expect(result).to eq(true)
    end

    it "skips capabilities the API doesn't accept, naming the API spec they were checked against" do
      config_with(api_key: api_key, enable_services: { push_notification: "on", fonts: "on" })
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).and_return(nil)
      allow(Spaceship::ConnectAPI::BundleId).to receive(:create).and_return(double("created_bundle_id", id: "ABC123"))
      fake_service = instance_double(Produce::Service)
      allow(Produce::Service).to receive(:new).and_return(fake_service)
      expect(fake_service).to receive(:update) { |_on, options| expect(options.__hash__.keys).to eq([:push_notification]) }
      allow(UI).to receive(:important)
      expect(UI).to receive(:important).with(%r{fonts — they are not in the App Store Connect API \(spec 4\.6\.1\) and require a username/password login session})

      instance = Produce::DeveloperCenter.new
      instance.send(:login)
      instance.create_new_app
    end

    it "drives the real Produce::Service#update without erroring on the options adapter" do
      config_with(api_key: api_key, enable_services: { push_notification: "on", app_group: "off" })
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).and_return(nil)
      created_app = double("created_bundle_id", id: "ABC123")
      allow(Spaceship::ConnectAPI::BundleId).to receive(:create).and_return(created_app)

      fake_bundle_id = double("service_bundle_id")
      allow_any_instance_of(Produce::Service).to receive(:bundle_id).and_return(fake_bundle_id)
      expect(fake_bundle_id).to receive(:update_capability).with(
        Spaceship::ConnectAPI::BundleIdCapability::Type::PUSH_NOTIFICATIONS, enabled: true
      )
      expect(fake_bundle_id).not_to receive(:update_capability).with(
        Spaceship::ConnectAPI::BundleIdCapability::Type::APP_GROUPS, anything
      )

      instance = Produce::DeveloperCenter.new
      instance.send(:login)
      result = instance.create_new_app

      expect(result).to eq(true)
    end
  end

  describe "#create_new_app (token set by another lane, no produce :api_key)" do
    it "takes the App Store Connect API path instead of a session-less Spaceship.app call" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
      expect(Spaceship).not_to receive(:login)
      expect(Spaceship).not_to receive(:app)
      allow(Spaceship::ConnectAPI::BundleId).to receive(:find).with("com.example.app").and_return(nil)
      created_app = double("created_bundle_id", id: "ABC123")
      expect(Spaceship::ConnectAPI::BundleId).to receive(:create).and_return(created_app)

      instance = Produce::DeveloperCenter.new
      instance.send(:login)
      result = instance.create_new_app

      expect(result).to eq(true)
    end
  end

  describe "#enable_services_after_creation" do
    def instance_with(overrides = {}, app_just_created: true, token: nil)
      config_with(overrides)
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(token)
      instance = Produce::DeveloperCenter.new
      instance.instance_variable_set(:@app_just_created, app_just_created)
      allow(instance).to receive(:wait_for_bundle_id).and_return(double("bundle_id"))
      instance
    end

    it "enables only the portal-unsupported services that are on, right after creation (session login)" do
      instance = instance_with({ enable_services: { increased_memory_limit: "on", extended_virtual_address_space: "on", push_notification: "on" } })
      expect(Produce::Service).to receive(:enable) do |options, _args|
        expect(options.increased_memory_limit).to eq("on")
        expect(options.extended_virtual_address_space).to eq("on")
        expect(options.push_notification).to be_nil
        expect(options.__hash__.keys).to contain_exactly(:increased_memory_limit, :extended_virtual_address_space)
      end
      expect(Produce::Service).not_to receive(:disable)

      instance.enable_services_after_creation
    end

    it "enables any service Spaceship::Portal::AppService has no method for, right after creation (session login)" do
      instance = instance_with({ enable_services: { fonts: "on", sign_in_with_apple: "on", family_controls: "off", push_notification: "on" } })
      expect(Produce::Service).to receive(:enable) do |options, _args|
        expect(options.fonts).to eq("on")
        expect(options.sign_in_with_apple).to eq("on")
        expect(options.__hash__.keys).to contain_exactly(:fonts, :sign_in_with_apple)
      end

      instance.enable_services_after_creation
    end

    it "enables them after #run creates the app (session login)" do
      config_with(enable_services: { increased_memory_limit: "on" })
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      instance = Produce::DeveloperCenter.new
      allow(instance).to receive(:login)
      allow(instance).to receive(:enable_services).and_return({})
      allow(instance).to receive(:app_exists?).and_return(false, true)
      allow(instance).to receive(:wait_for_bundle_id).and_return(double("bundle_id"))
      allow(Spaceship).to receive_message_chain(:app, :create!).and_return(double("app", name: "Example App", app_id: "APPID12345"))
      expect(Produce::Service).to receive(:enable)

      instance.run
    end

    it "skips services marked off on a just-created app — everything starts off" do
      instance = instance_with({ enable_services: { increased_memory_limit: "off" } })
      expect(Produce::Service).not_to receive(:enable)
      expect(Produce::Service).not_to receive(:disable)

      instance.enable_services_after_creation
    end

    it "does nothing when the app already existed — changing services is modify_services' job" do
      instance = instance_with({ enable_services: { increased_memory_limit: "on" } }, app_just_created: false)
      expect(Produce::Service).not_to receive(:enable)
      expect(Produce::Service).not_to receive(:disable)

      instance.enable_services_after_creation
    end

    it "does nothing with an App Store Connect API key, even right after creation" do
      instance = instance_with({ enable_services: { increased_memory_limit: "on" } }, token: fake_token)
      expect(Produce::Service).not_to receive(:enable)
      expect(Produce::Service).not_to receive(:disable)

      instance.enable_services_after_creation
    end
  end

  describe "#login" do
    it "authenticates with the App Store Connect API key when configured" do
      config_with(api_key: api_key)
      allow(Spaceship::ConnectAPI::Token).to receive(:from).and_return(fake_token)
      expect(Spaceship::ConnectAPI).to receive(:client=)
      expect(Spaceship).not_to receive(:login)

      Produce::DeveloperCenter.new.send(:login)
    end

    it "falls back to session-based login when no API key is configured and no token exists" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      expect(Spaceship).to receive(:login).with("person@example.com", nil)
      expect(Spaceship).to receive(:select_team)

      Produce::DeveloperCenter.new.send(:login)
    end

    it "reuses a token already set by another lane instead of logging in again" do
      config_with
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(fake_token)
      expect(Spaceship).not_to receive(:login)

      Produce::DeveloperCenter.new.send(:login)
    end
  end
end

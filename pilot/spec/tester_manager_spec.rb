require 'colored'

describe Pilot::TesterManager do
  describe "Manages adding/removing/displaying testers" do
    let(:tester_manager) { Pilot::TesterManager.new }

    let(:custom_tester_group) do
      Spaceship::ConnectAPI::BetaGroup.new("1", {
        name: "Test Group"
      })
    end

    let(:second_tester_group) do
      Spaceship::ConnectAPI::BetaGroup.new("2", {
        name: "Second Group"
      })
    end

    let(:app_context_testers) do
      [
        Spaceship::ConnectAPI::BetaTester.new("1", {
          firstName: 'First',
          lastName: 'Last',
          email: 'my@email.addr',
          betaGroups: [custom_tester_group]
        }),
        Spaceship::ConnectAPI::BetaTester.new("2", {
          firstName: 'Fabricio',
          lastName: 'Devtoolio',
          email: 'fabric-devtools@gmail.com',
          betaGroups: [custom_tester_group]
        })
      ]
    end

    let(:current_user) do
      Spaceship::Tunes::Member.new({ "firstname" => "Josh",
                           "lastname" => "Liebowitz",
                           "email_address" => "taquitos+nospam@gmail.com" })
    end

    let(:fake_tester) do
      Spaceship::ConnectAPI::BetaTester.new("1", {
        firstName: 'fake',
        lastName: 'tester',
        email: 'fabric-devtools@gmail.com+fake@gmail.com',
        betaGroups: [custom_tester_group, second_tester_group]
      })
    end

    let(:default_add_tester_options) do
      FastlaneCore::Configuration.create(Pilot::Options.available_options, {
        apple_id: '123456789',
        email: fake_tester.email,
        first_name: fake_tester.first_name,
        last_name: fake_tester.last_name
      })
    end

    let(:remove_tester_options) do
      FastlaneCore::Configuration.create(Pilot::Options.available_options, {
        apple_id: '123456789',
        email: fake_tester.email,
        first_name: fake_tester.first_name,
        last_name: fake_tester.last_name
      })
    end

    let(:default_add_tester_options_with_group) do
      FastlaneCore::Configuration.create(Pilot::Options.available_options, {
        apple_id: '123456789',
        email: fake_tester.email,
        first_name: fake_tester.first_name,
        last_name: fake_tester.last_name,
        groups: ["Test Group", second_tester_group.id]
      })
    end

    let(:fake_app) { +"fake_app_object" }
    let(:fake_app_name) { "My Fake App" }

    let(:fake_client) { +"fake client" }

    let(:api_token) { instance_double(Spaceship::ConnectAPI::Token) }
    let(:groups) { [custom_tester_group, second_tester_group] }

    before(:each) do
      allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
      allow(fake_app).to receive(:apple_id).and_return("123456789")
      allow(fake_app).to receive(:name).and_return(fake_app_name)
      allow(Spaceship::ConnectAPI::App).to receive(:get).and_return(fake_app)
      allow(Spaceship::ConnectAPI::App).to receive(:find).and_return(fake_app)
      allow(Spaceship::Tunes).to receive(:client).and_return(fake_client)

      allow(tester_manager).to receive(:login) # prevent attempting to log in with iTC
      allow(fake_client).to receive(:user).and_return(current_user)
      allow(fake_client).to receive(:user_email).and_return("taquitos@fastlane.tools")
      allow(fake_client).to receive(:team_id).and_return("1234")
    end

    describe "when invoked from the context of an app" do
      it "prints a table without columns showing device and version info" do
        allow(fake_app).to receive(:get_beta_testers).and_return(app_context_testers)

        headings = ["First", "Last", "Email", "Groups"]
        rows = app_context_testers.map do |tester|
          [tester.first_name, tester.last_name, tester.email, tester.beta_groups.map(&:name).join(";")]
        end

        expect(Terminal::Table).to receive(:new).with(title: "All Testers (2)".green,
                                                   headings: headings,
                                                       rows: rows)

        tester_manager.list_testers(app_identifier: 'com.whatever')
      end
    end

    describe "when asked to list testers" do
      it "requests testers without betaTesterMetrics" do
        expect(fake_app).to receive(:get_beta_testers).with(includes: "apps,betaGroups").and_return(app_context_testers)

        tester_manager.list_testers(app_identifier: 'com.whatever')
      end
    end

    describe "when asked to find a tester" do
      around(:each) do |example|
        FastlaneSpec::Env.with_env_values(
          "PILOT_API_KEY_PATH" => nil,
          "APP_STORE_CONNECT_API_KEY_PATH" => nil,
          "PILOT_API_KEY" => nil,
          "APP_STORE_CONNECT_API_KEY" => nil
        ) { example.run }
      end

      let(:find_tester_options) do
        FastlaneCore::Configuration.create(Pilot::Options.available_options, {
          apple_id: '123456789',
          email: fake_tester.email
        })
      end
      let(:base_rows) do
        [
          ["First name", "fake"],
          ["Last name", "tester"],
          ["Email", fake_tester.email],
          ["Groups", "Test Group;Second Group"]
        ]
      end

      def tester_with(attributes)
        Spaceship::ConnectAPI::BetaTester.new("1", {
          firstName: 'fake',
          lastName: 'tester',
          email: 'fabric-devtools@gmail.com+fake@gmail.com',
          betaGroups: [custom_tester_group, second_tester_group]
        }.merge(attributes))
      end

      def expect_find_to_print(tester, expected_rows)
        allow(fake_app).to receive(:get_beta_testers).with(filter: { email: fake_tester.email }, includes: "apps,betaGroups").and_return([tester])
        expect(Terminal::Table).to receive(:new).with(title: fake_tester.email.green, rows: expected_rows)

        tester_manager.find_tester(find_tester_options)
      end

      it "prints only the base rows for a tester without install data" do
        expect_find_to_print(fake_tester, base_rows)
      end

      it "prints the install rows from the betaTesters fields" do
        tester = tester_with(state: "INSTALLED", appDevices: [{ "appBuildVersion" => "1.2.3 (1234)", "platform" => "IOS" }])

        expect_find_to_print(tester, base_rows + [["Latest Version", "1.2.3 (1234)"], ["Latest Install Date", "1234"], ["Installed", true]])
      end

      it "looks up the version of a bare build number for the app" do
        allow(fake_app).to receive(:id).and_return("123456789")
        allow(Spaceship::ConnectAPI::Build).to receive(:all)
          .with(app_id: "123456789", build_number: "999", platform: "IOS")
          .and_return([double("build", app_version: "1.2.2")])
        expect(Spaceship::ConnectAPI::Build).to receive(:all)
          .with(app_id: "123456789", build_number: "1234", platform: "IOS")
          .and_return([double("build", app_version: "1.2.3")])
        tester = tester_with(state: "INSTALLED", appDevices: [
                               { "appBuildVersion" => "999", "platform" => "IOS" },
                               { "appBuildVersion" => "1234", "platform" => "IOS" }
                             ])

        expect_find_to_print(tester, base_rows + [["Latest Version", "1.2.3 (1234)"], ["Latest Install Date", "1234"], ["Installed", true]])
      end

      it "prints the install rows from the metrics fields" do
        tester = tester_with(betaTesterState: "INSTALLED", installedCfBundleShortVersionString: "1.3.300", installedCfBundleVersion: "1113")

        expect_find_to_print(tester, base_rows + [["Latest Version", "1.3.300 (1113)"], ["Latest Install Date", "1113"], ["Installed", true]])
      end

      it "prints only the Installed row for an installed tester with no devices" do
        expect_find_to_print(tester_with(state: "INSTALLED", appDevices: []), base_rows + [["Installed", true]])
      end

      it "prints only the Installed row for an installed tester whose metrics fields have no build" do
        expect_find_to_print(tester_with(betaTesterState: "INSTALLED"), base_rows + [["Installed", true]])
      end
    end

    describe "when asked to invite a new tester to specific existing custom groups" do
      it "creates a new tester and adds it to the default groups" do
        allow(tester_manager).to receive(:find_app_tester).and_return(fake_tester)
        allow(fake_app).to receive(:get_beta_groups).and_return([custom_tester_group, second_tester_group])

        expect(custom_tester_group).to receive(:post_bulk_beta_tester_assignments)
        expect(second_tester_group).to receive(:post_bulk_beta_tester_assignments)

        group_names = [custom_tester_group.name, second_tester_group.id].join(';')
        expect(FastlaneCore::UI).to receive(:success).with("Successfully added tester #{fake_tester.email} to app #{fake_app_name} in group(s) #{group_names}")

        tester_manager.add_tester(default_add_tester_options_with_group)
      end
    end

    describe "when asked to add a tester with Apple ID login" do
      it "sends the tester with unset names to each matched group" do
        allow(fake_app).to receive(:get_beta_groups).and_return(groups)
        options = FastlaneCore::Configuration.create(Pilot::Options.available_options, {
          apple_id: '123456789',
          email: fake_tester.email,
          groups: ["Test Group", second_tester_group.id]
        })
        user = { email: fake_tester.email, firstName: nil, lastName: nil }

        expect(custom_tester_group).to receive(:post_bulk_beta_tester_assignments).with(beta_testers: [user])
        expect(second_tester_group).to receive(:post_bulk_beta_tester_assignments).with(beta_testers: [user])
        expect(FastlaneCore::UI).to receive(:success).with("Successfully added tester #{fake_tester.email} to app #{fake_app_name} in group(s) Test Group;#{second_tester_group.id}")

        FastlaneSpec::Env.with_env_values('PILOT_TESTER_FIRST_NAME' => nil, 'PILOT_TESTER_LAST_NAME' => nil) do
          tester_manager.add_tester(options)
        end
      end

      it "sends no request when no group matches" do
        allow(fake_app).to receive(:get_beta_groups).and_return(groups)
        options = FastlaneCore::Configuration.create(Pilot::Options.available_options, {
          apple_id: '123456789',
          email: fake_tester.email,
          groups: ["Unknown Group"]
        })

        expect(custom_tester_group).not_to receive(:post_bulk_beta_tester_assignments)
        expect(second_tester_group).not_to receive(:post_bulk_beta_tester_assignments)
        expect(FastlaneCore::UI).to receive(:success).with("Successfully added tester #{fake_tester.email} to app #{fake_app_name} in group(s) Unknown Group")

        tester_manager.add_tester(options)
      end
    end

    describe "when asked to add a tester with an App Store Connect API key" do
      let(:matching_groups_param) { ["Test Group", "2"] }

      def add_tester_options(extra)
        FastlaneCore::Configuration.create(Pilot::Options.available_options, {
          apple_id: '123456789',
          email: fake_tester.email
        }.merge(extra))
      end

      def expect_success_message(groups_param)
        expect(FastlaneCore::UI).to receive(:success).with("Successfully added tester #{fake_tester.email} to app #{fake_app_name} in group(s) #{groups_param.join(';')}")
      end

      # The body App Store Connect returns for POST v1/betaTesters
      def created_tester_response(id)
        Spaceship::ConnectAPI::Response.new(body: {
          "data" => { "type" => "betaTesters", "id" => id, "attributes" => { "email" => fake_tester.email } }
        })
      end

      def expect_tester_created(beta_group_ids:, attributes:)
        expect(Spaceship::ConnectAPI).to receive(:post_beta_tester_assignment)
          .with(beta_group_ids: beta_group_ids, attributes: attributes)
          .and_return(created_tester_response("42"))
      end

      around(:each) do |example|
        FastlaneSpec::Env.with_env_values('PILOT_TESTER_FIRST_NAME' => nil, 'PILOT_TESTER_LAST_NAME' => nil) { example.run }
      end

      # An existing tester, the groups App Store Connect lists with them, and the groups they are in
      def existing_tester_in_groups(*group_ids, listed: [])
        existing = Spaceship::ConnectAPI::BetaTester.new("42", { email: fake_tester.email, betaGroups: listed })
        allow(Spaceship::ConnectAPI::BetaTester).to receive(:find).and_return(existing)
        allow(Spaceship::ConnectAPI::BetaTester).to receive(:all) do |filter:, **|
          filter[:email] == fake_tester.email && group_ids.include?(filter[:betaGroups]) ? [existing] : []
        end
      end

      before(:each) do
        expect(custom_tester_group).not_to receive(:post_bulk_beta_tester_assignments)
        expect(second_tester_group).not_to receive(:post_bulk_beta_tester_assignments)
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(api_token)
        allow(fake_app).to receive(:get_beta_groups).and_return(groups)
        allow(Spaceship::ConnectAPI::BetaTester).to receive(:find).and_return(nil)
        allow(Spaceship::ConnectAPI).to receive(:add_beta_tester_to_beta_groups)
      end

      it "creates a new tester in the first matched group, then adds the other" do
        expect_tester_created(beta_group_ids: ["1"], attributes: { email: fake_tester.email, firstName: "fake", lastName: "tester" })
        expect(Spaceship::ConnectAPI).to receive(:add_beta_tester_to_beta_groups).with(beta_tester_id: "42", beta_group_ids: ["2"])
        expect_success_message(["Test Group", second_tester_group.id])

        tester_manager.add_tester(default_add_tester_options_with_group)
      end

      it "adds a new tester to the other matched groups with one request" do
        third_tester_group = Spaceship::ConnectAPI::BetaGroup.new("3", { name: "Third Group" })
        allow(fake_app).to receive(:get_beta_groups).and_return(groups + [third_tester_group])
        groups_param = ["Test Group", "2", "Third Group"]

        expect_tester_created(beta_group_ids: ["1"], attributes: { email: fake_tester.email })
        expect(Spaceship::ConnectAPI).to receive(:add_beta_tester_to_beta_groups).once.with(beta_tester_id: "42", beta_group_ids: ["2", "3"])
        expect_success_message(groups_param)

        tester_manager.add_tester(add_tester_options(groups: groups_param))
      end

      it "leaves out names that are not set" do
        expect_tester_created(beta_group_ids: ["1"], attributes: { email: fake_tester.email })
        expect_success_message(matching_groups_param)

        tester_manager.add_tester(add_tester_options(groups: matching_groups_param))
      end

      it "sends only the name that is set" do
        expect_tester_created(beta_group_ids: ["1"], attributes: { email: fake_tester.email, firstName: "fake" })
        expect_success_message(matching_groups_param)

        tester_manager.add_tester(add_tester_options(groups: matching_groups_param, first_name: "fake"))
      end

      it "adds an existing tester to the matched groups they are not in with one request" do
        existing_tester_in_groups

        expect(Spaceship::ConnectAPI).to receive(:add_beta_tester_to_beta_groups).once.with(beta_tester_id: "42", beta_group_ids: ["1", "2"])
        expect(Spaceship::ConnectAPI).not_to receive(:post_beta_tester_assignment)
        expect_success_message(matching_groups_param)

        tester_manager.add_tester(add_tester_options(groups: matching_groups_param))
      end

      it "adds an existing tester only to the matched group they are not in" do
        existing_tester_in_groups("1")

        expect(Spaceship::ConnectAPI).to receive(:add_beta_tester_to_beta_groups).with(beta_tester_id: "42", beta_group_ids: ["2"])
        expect_success_message(matching_groups_param)

        tester_manager.add_tester(add_tester_options(groups: matching_groups_param))
      end

      it "sends no request when an existing tester is in every matched group" do
        existing_tester_in_groups("1", "2")

        expect(Spaceship::ConnectAPI).not_to receive(:add_beta_tester_to_beta_groups)
        expect(Spaceship::ConnectAPI).not_to receive(:post_beta_tester_assignment)
        expect_success_message(matching_groups_param)

        tester_manager.add_tester(add_tester_options(groups: matching_groups_param))
      end

      it "finds a matched group the tester is in when their group list leaves it out" do
        # App Store Connect lists only the first 10 of a tester's groups
        listed = (101..110).map { |id| Spaceship::ConnectAPI::BetaGroup.new(id.to_s, { name: "Other #{id}" }) }
        existing_tester_in_groups("1", listed: listed)

        expect(Spaceship::ConnectAPI).to receive(:add_beta_tester_to_beta_groups).with(beta_tester_id: "42", beta_group_ids: ["2"])
        expect_success_message(matching_groups_param)

        tester_manager.add_tester(add_tester_options(groups: matching_groups_param))
      end

      it "sends no request when no group matches" do
        expect(Spaceship::ConnectAPI::BetaTester).not_to receive(:find)
        expect(Spaceship::ConnectAPI).not_to receive(:post_beta_tester_assignment)
        expect(Spaceship::ConnectAPI).not_to receive(:add_beta_tester_to_beta_groups)
        expect_success_message(["Unknown Group"])

        tester_manager.add_tester(add_tester_options(groups: ["Unknown Group"]))
      end

      it "creates a new tester in a group named twice with one request" do
        expect_tester_created(beta_group_ids: ["1"], attributes: { email: fake_tester.email })
        expect(Spaceship::ConnectAPI).not_to receive(:add_beta_tester_to_beta_groups)
        expect_success_message(["Test Group", "1"])

        tester_manager.add_tester(add_tester_options(groups: ["Test Group", "1"]))
      end
    end

    describe "when external tester is removed" do
      it "removes the tester without error" do
        allow(tester_manager).to receive(:find_app_tester).and_return(fake_tester)
        allow(fake_app).to receive(:get_beta_groups).and_return([custom_tester_group])

        expect(fake_tester).to receive(:delete_from_apps)

        expect(FastlaneCore::UI).to receive(:success).with("Successfully removed tester fabric-devtools@gmail.com+fake@gmail.com from app: #{fake_app_name}")

        tester_manager.remove_tester(remove_tester_options)
      end
    end
  end
end

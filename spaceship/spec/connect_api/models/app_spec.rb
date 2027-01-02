describe Spaceship::ConnectAPI::App do
  let(:mock_tunes_client) { double('tunes_client') }
  let(:username) { 'spaceship@krausefx.com' }
  let(:password) { 'so_secret' }

  before do
    allow(mock_tunes_client).to receive(:team_id).and_return("123")
    allow(mock_tunes_client).to receive(:select_team)
    allow(mock_tunes_client).to receive(:csrf_tokens)
    allow(Spaceship::TunesClient).to receive(:login).and_return(mock_tunes_client)
    Spaceship::ConnectAPI.login(username, password, use_portal: false, use_tunes: true)
  end

  describe '#Spaceship::ConnectAPI' do
    it '#get_apps' do
      response = Spaceship::ConnectAPI.get_apps
      expect(response).to be_an_instance_of(Spaceship::ConnectAPI::Response)

      expect(response.count).to eq(5)
      response.each do |model|
        expect(model).to be_an_instance_of(Spaceship::ConnectAPI::App)
      end

      model = response.first
      expect(model.id).to eq("123456789")
      expect(model.name).to eq("FastlaneTest")
      expect(model.bundle_id).to eq("com.joshholtz.FastlaneTest")
      expect(model.sku).to eq("SKU_SKU_SKU_SKU")
      expect(model.primary_locale).to eq("en-US")
      expect(model.removed).to eq(false)
      expect(model.is_aag).to eq(false)
    end

    it 'gets by app id' do
      response = Spaceship::ConnectAPI.get_app(app_id: "123456789")
      expect(response).to be_an_instance_of(Spaceship::ConnectAPI::Response)

      expect(response.count).to eq(1)
      response.each do |model|
        expect(model).to be_an_instance_of(Spaceship::ConnectAPI::App)
      end

      model = response.first
      expect(model.id).to eq("123456789")
      expect(model.bundle_id).to eq("com.joshholtz.FastlaneTest")
    end

    it '#get_review_submissions' do
      ConnectAPIStubbing::Tunes.stub_get_review_submissions

      response = Spaceship::ConnectAPI.get_review_submissions(app_id: "123456789-app")
      expect(response).to be_an_instance_of(Spaceship::ConnectAPI::Response)

      expect(response.count).to eq(2)
      response.each do |model|
        expect(model).to be_an_instance_of(Spaceship::ConnectAPI::ReviewSubmission)
      end

      model = response.first
      expect(model).to be_an_instance_of(Spaceship::ConnectAPI::ReviewSubmission)

      expect(model.id).to eq("123456789")
      expect(model.platform).to eq(Spaceship::ConnectAPI::Platform::IOS)
      expect(model.state).to eq(Spaceship::ConnectAPI::ReviewSubmission::ReviewSubmissionState::READY_FOR_REVIEW)
      expect(model.submitted_date).to be_nil
    end

    it '#post_review_submission' do
      ConnectAPIStubbing::Tunes.stub_create_review_submission

      response = Spaceship::ConnectAPI.post_review_submission(app_id: "123456789-app", platform: Spaceship::ConnectAPI::Platform::IOS)
      expect(response).to be_an_instance_of(Spaceship::ConnectAPI::Response)

      model = response.first
      expect(model).to be_an_instance_of(Spaceship::ConnectAPI::ReviewSubmission)

      expect(model.id).to eq("123456789")
      expect(model.platform).to eq(Spaceship::ConnectAPI::Platform::IOS)
      expect(model.state).to eq(Spaceship::ConnectAPI::ReviewSubmission::ReviewSubmissionState::READY_FOR_REVIEW)
    end
  end

  describe "App object" do
    it 'finds app by bundle id' do
      model = Spaceship::ConnectAPI::App.find("com.joshholtz.FastlaneTest")
      expect(model.bundle_id).to eq("com.joshholtz.FastlaneTest")
    end

    it('fetches live app info') do
      ConnectAPIStubbing::Tunes.stub_get_app_infos
      app = Spaceship::ConnectAPI::App.new("123456789", [])

      info = app.fetch_live_app_info(includes: nil)
      expect(info.id).to eq("1111-11111")
      expect(info.app_store_age_rating).to eq("FOUR_PLUS")
      expect(info.app_store_state).to eq("READY_FOR_SALE")
      expect(info.state).to eq("READY_FOR_DISTRIBUTION")
    end

    it('fetches edit app info') do
      ConnectAPIStubbing::Tunes.stub_get_app_infos
      app = Spaceship::ConnectAPI::App.new("123456789", [])

      info = app.fetch_edit_app_info(includes: nil)
      expect(info.id).to eq("1111-2222")
      expect(info.app_store_age_rating).to eq("FOUR_PLUS")
      expect(info.app_store_state).to eq("PREPARE_FOR_SUBMISSION")
      expect(info.state).to eq("PREPARE_FOR_SUBMISSION")
    end

    it 'creates beta group' do
      app = Spaceship::ConnectAPI::App.find("com.joshholtz.FastlaneTest")

      model = app.create_beta_group(group_name: "Brand New Group", public_link_enabled: false, public_link_limit: 10_000, public_link_limit_enabled: false)
      expect(model.id).to eq("123456789")
      expect(model.is_internal_group).to eq(false)
      expect(model.has_access_to_all_builds).to be_nil

      # `has_access_to_all_builds` is ignored for external groups
      model = app.create_beta_group(group_name: "Brand New Group", public_link_enabled: false, public_link_limit: 10_000, public_link_limit_enabled: false, has_access_to_all_builds: true)
      expect(model.id).to eq("123456789")
      expect(model.is_internal_group).to eq(false)
      expect(model.has_access_to_all_builds).to be_nil

      # `has_access_to_all_builds` is set to `true` by default for internal groups
      model = app.create_beta_group(group_name: "Brand New Group", is_internal_group: true, public_link_enabled: false, public_link_limit: 10_000, public_link_limit_enabled: false)
      expect(model.id).to eq("123456789")
      expect(model.is_internal_group).to eq(true)
      expect(model.has_access_to_all_builds).to eq(true)

      # `has_access_to_all_builds` can be set to `false` for internal groups
      model = app.create_beta_group(group_name: "Brand New Group", is_internal_group: true, public_link_enabled: false, public_link_limit: 10_000, public_link_limit_enabled: false, has_access_to_all_builds: false)
      expect(model.id).to eq("123456789")
      expect(model.is_internal_group).to eq(true)
      expect(model.has_access_to_all_builds).to eq(false)
    end

    it 'omits public link attributes when creating an internal group' do
      app = Spaceship::ConnectAPI::App.new("123456789", [])
      app.create_beta_group(group_name: "Internal", is_internal_group: true)

      expect(a_request(:post, "https://appstoreconnect.apple.com/iris/v1/betaGroups").with do |request|
        JSON.parse(request.body).dig("data", "attributes") == {
          "name" => "Internal", "isInternalGroup" => true, "hasAccessToAllBuilds" => true
        }
      end).to have_been_made
    end

    it 'sends the configured public link attributes when creating an external group' do
      app = Spaceship::ConnectAPI::App.new("123456789", [])
      app.create_beta_group(group_name: "External", public_link_enabled: true, public_link_limit_enabled: true, public_link_limit: 42)

      expect(a_request(:post, "https://appstoreconnect.apple.com/iris/v1/betaGroups").with do |request|
        attributes = JSON.parse(request.body).dig("data", "attributes")
        attributes.values_at("publicLinkEnabled", "publicLinkLimitEnabled", "publicLinkLimit") == [true, true, 42] && !attributes.key?("hasAccessToAllBuilds")
      end).to have_been_made
    end

    it '#get_review_submissions' do
      ConnectAPIStubbing::Tunes.stub_get_review_submissions

      app = Spaceship::ConnectAPI::App.new("123456789-app", [])

      review_submissions = app.get_review_submissions
      expect(review_submissions.count).to eq(2)
      expect(review_submissions.first.id).to eq("123456789")
    end

    it '#get_in_progress_review_submissions' do
      app = Spaceship::ConnectAPI::App.new("123456789-app", [])
      first_submission = double('first_submission')
      second_submission = double('second_submission')
      first_page = double('first_page', to_models: [first_submission])
      second_page = double('second_page', to_models: [second_submission])
      response = double('response', all_pages: [first_page, second_page])
      client = double('connect_api_client')
      expected_submissions = [first_submission, second_submission]
      expected_filter = {
        state: "WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES",
        platform: Spaceship::ConnectAPI::Platform::IOS
      }

      expect(client).to receive(:get_review_submissions).with(
        app_id: "123456789-app",
        filter: expected_filter,
        includes: nil,
        limit: nil,
        sort: nil
      ).and_return(response)

      expect(app.get_in_progress_review_submissions(client: client, platform: Spaceship::ConnectAPI::Platform::IOS)).to eq(expected_submissions)
    end

    it '#get_in_progress_review_submission forwards includes and returns the first submission' do
      app = Spaceship::ConnectAPI::App.new("123456789-app", [])
      first_submission = double('first_submission')
      page = double('page', to_models: [first_submission, double('second_submission')])
      response = double('response', all_pages: [page])
      client = double('connect_api_client')

      expect(client).to receive(:get_review_submissions).with(
        app_id: "123456789-app",
        filter: {
          state: "WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES",
          platform: Spaceship::ConnectAPI::Platform::IOS
        },
        includes: "items",
        limit: nil,
        sort: nil
      ).and_return(response)

      submission = app.get_in_progress_review_submission(
        client: client,
        platform: Spaceship::ConnectAPI::Platform::IOS,
        includes: "items"
      )

      expect(submission).to eq(first_submission)
    end

    it '#create_review_submission' do
      ConnectAPIStubbing::Tunes.stub_create_review_submission

      app = Spaceship::ConnectAPI::App.new("123456789-app", [])

      review_submission = app.create_review_submission(platform: Spaceship::ConnectAPI::Platform::IOS)

      expect(review_submission.id).to eq("123456789")
      expect(review_submission.platform).to eq(Spaceship::ConnectAPI::Platform::IOS)
      expect(review_submission.state).to eq(Spaceship::ConnectAPI::ReviewSubmission::ReviewSubmissionState::READY_FOR_REVIEW)
    end
  end

  describe "#get_latest_app_store_version" do
    let(:app) { Spaceship::ConnectAPI::App.new("123456789", []) }

    def versions(*created_dates)
      created_dates.map.with_index { |date, i| double("version #{i}", created_date: date) }
    end

    it "returns the newest of two versions created the same day" do
      newest, older = versions("2023-04-11T20:00:00-07:00", "2023-04-11T08:00:00-07:00")
      allow(app).to receive(:get_app_store_versions).and_return([newest, older])

      expect(app.get_latest_app_store_version).to eq(newest)
    end

    it "compares times across UTC offsets" do
      older, newest = versions("2023-04-11T23:00:00+02:00", "2023-04-11T22:30:00Z")
      allow(app).to receive(:get_app_store_versions).and_return([older, newest])

      expect(app.get_latest_app_store_version).to eq(newest)
    end
  end

  describe "paging" do
    let(:app) { Spaceship::ConnectAPI::App.new("123456789", []) }
    let(:client) { double("client") }

    # A response with `count` builds numbered from `first`, linking to `next_url` when given
    def page(first, count, next_url: nil)
      data = (first...(first + count)).map { |i| { "type" => "builds", "id" => i.to_s, "attributes" => {} } }
      body = { "data" => data, "links" => next_url ? { "next" => next_url } : {} }
      Spaceship::ConnectAPI::Response.new(body: body, client: client)
    end

    it "returns at most limit builds, without reading further pages" do
      expect(client).to receive(:get_builds).with(hash_including(limit: 3)).and_return(page(1, 3, next_url: "page2"))
      expect(client).not_to receive(:get)

      expect(app.get_builds(client: client, limit: 3).map(&:id)).to eq(%w(1 2 3))
    end

    it "reads every page of 200 builds when no limit is given" do
      expect(client).to receive(:get_builds).with(hash_including(limit: 200)).and_return(page(1, 200, next_url: "page2"))
      expect(client).to receive(:get).with("page2").and_return(page(201, 5))

      expect(app.get_builds(client: client).count).to eq(205)
    end

    it "reads the next pages for a limit above 200" do
      expect(client).to receive(:get_app_store_versions).with(hash_including(limit: 200)).and_return(page(1, 200, next_url: "page2"))
      expect(client).to receive(:get).with("page2").and_return(page(201, 200, next_url: "page3"))
      expect(client).not_to receive(:get).with("page3")

      expect(app.get_app_store_versions(client: client, limit: 250).count).to eq(250)
    end
  end

  describe("#get_app_availabilities") do
    it('gets app availabilities when app is ready for distribution') do
      ConnectAPIStubbing::Tunes.stub_get_app_availabilities_ready_for_distribution
      app = Spaceship::ConnectAPI::App.new("123456789", [])

      availabilities = app.get_app_availabilities

      expect(availabilities.availableInNewTerritories).to be(false)
      expect(availabilities.territory_availabilities.count).to eq(2)
      expect(availabilities.territory_availabilities[0].available).to be(true)
      expect(availabilities.territory_availabilities[1].available).to be(true)
      expect(availabilities.territory_availabilities[0].contentStatuses).to eq(["AVAILABLE"])
      expect(availabilities.territory_availabilities[1].contentStatuses).to eq(["AVAILABLE"])
    end

    it('gets app availabilities when app is removed from sale') do
      ConnectAPIStubbing::Tunes.stub_get_app_availabilities_removed_from_sale
      app = Spaceship::ConnectAPI::App.new("123456789", [])

      availabilities = app.get_app_availabilities

      expect(availabilities.availableInNewTerritories).to be(false)
      expect(availabilities.territory_availabilities.count).to eq(2)
      expect(availabilities.territory_availabilities[0].available).to be(false)
      expect(availabilities.territory_availabilities[1].available).to be(false)
      expect(availabilities.territory_availabilities[0].contentStatuses).to eq(["CANNOT_SELL"])
      expect(availabilities.territory_availabilities[1].contentStatuses).to eq(["CANNOT_SELL"])
    end
  end

  describe("regulated medical device declaration") do
    let(:app) { Spaceship::ConnectAPI::App.new("123456789", []) }
    let(:form_url) { "#{ConnectAPIStubbing::Tunes::COMPLIANCE_FORM_ACCOUNT_URL}/contents/123456789/requirements/#{ConnectAPIStubbing::Tunes::COMPLIANCE_REQUIREMENT_ID}/forms" }

    it('fetches the requirement and the declaration') do
      ConnectAPIStubbing::Tunes.stub_get_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_get_compliance_requirement_form(declaration: "no")

      requirement = app.fetch_regulated_medical_device_requirement
      expect(requirement["id"]).to eq(ConnectAPIStubbing::Tunes::COMPLIANCE_REQUIREMENT_ID)
      expect(requirement["status"]).to eq("COLLECTED")
      expect(app.fetch_regulated_medical_device_declaration).to eq("no")
    end

    it('does nothing when Apple does not ask this app') do
      ConnectAPIStubbing::Tunes.stub_get_compliance_requirements(required: false)
      ConnectAPIStubbing::Tunes.stub_post_compliance_requirement_form

      expect(app.fetch_regulated_medical_device_requirement).to be_nil
      expect(app.fetch_regulated_medical_device_declaration).to be_nil
      expect(app.declare_not_regulated_medical_device).to eq(false)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('answers "no" for every region, like the web UI, when the form has no answer yet') do
      ConnectAPIStubbing::Tunes.stub_get_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_get_compliance_requirement_form(declaration: nil)
      ConnectAPIStubbing::Tunes.stub_post_compliance_requirement_form

      expect(app.declare_not_regulated_medical_device).to eq(true)
      expect(WebMock).to have_requested(:post, form_url).with(body: {
        accountId: "12345678-1234-1234-1234-123456789012",
        contentId: "123456789",
        requirementId: ConnectAPIStubbing::Tunes::COMPLIANCE_REQUIREMENT_ID,
        requirementName: "MEDICAL_DEVICE",
        formId: "11111111-2222-3333-4444-555555555555",
        countriesOrRegions: ["EEA", "GBR", "USA"],
        medicalDeviceData: { declaration: "no" }
      })
    end

    it('leaves an existing "no" alone') do
      ConnectAPIStubbing::Tunes.stub_get_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_get_compliance_requirement_form(declaration: "no")
      ConnectAPIStubbing::Tunes.stub_post_compliance_requirement_form

      expect(app.declare_not_regulated_medical_device).to eq(false)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('never overwrites a "yes"') do
      ConnectAPIStubbing::Tunes.stub_get_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_get_compliance_requirement_form(declaration: "yes")
      ConnectAPIStubbing::Tunes.stub_post_compliance_requirement_form

      expect { app.declare_not_regulated_medical_device }.to raise_error(Spaceship::ConnectAPI::RegulatedMedicalDeviceDeclaredError, /declared a regulated medical device/)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end
  end

  describe("App Compliance requirements") do
    let(:app) { Spaceship::ConnectAPI::App.new("123456789", []) }
    let(:requirement_ids) { ConnectAPIStubbing::Tunes::APP_COMPLIANCE_REQUIREMENT_IDS }
    let(:account_url) { ConnectAPIStubbing::Tunes::APP_COMPLIANCE_ACCOUNT_URL }
    let(:form_url) { "#{account_url}/entities/123456789/forms" }
    let(:metadata_url) { "#{account_url}/entities/123456789/requirements/#{requirement_ids['SECURITYASF395E']}/metadata" }

    def metadata_requests_with(fields)
      have_requested(:post, metadata_url).with(body: {
        accountId: "12345678-1234-1234-1234-123456789012",
        entityId: "123456789",
        requirementId: requirement_ids["SECURITYASF395E"],
        form: { fields: fields }
      })
    end

    it('lists every requirement, answered or not') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements

      requirements = app.compliance_requirements
      expect(requirements.map { |requirement| requirement["formName"] }).to eq(["SECURITYASF395E", "AIGENERATEFD1DE"])
      expect(requirements.map { |requirement| requirement["status"] }).to eq(["PENDING_COLLECT", "PENDING_COLLECT"])
      expect(requirements.first["id"]).to eq(requirement_ids["SECURITYASF395E"])
      expect(requirements.first).not_to(have_key("formId"))
    end

    it('lists nothing when the service sends no data') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements(empty: true)

      expect(app.compliance_requirements).to eq([])
    end

    it('answers "no" to the Security Assessment, walking the form like the web UI') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect(app.declare_no_compliance_requirement(:security_assessment)).to eq(true)

      answer = [{ id: ConnectAPIStubbing::Tunes::APP_COMPLIANCE_FIELD_ID, sValue: "NO" }]
      expect(WebMock).to(metadata_requests_with([]).once)
      expect(WebMock).to(metadata_requests_with(answer).once)
      expect(WebMock).to have_requested(:post, form_url).with(body: {
        accountId: "12345678-1234-1234-1234-123456789012",
        entityId: "123456789",
        requirementId: requirement_ids["SECURITYASF395E"],
        fields: answer
      }).once
    end

    it('answers "no" to AI Generated or Synthetic Content, by the name Apple reports') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata(form_name: "AIGENERATEFD1DE", key: "doesyourap268df2")
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect(app.declare_no_compliance_requirement("AIGENERATEFD1DE")).to eq(true)

      expect(WebMock).to have_requested(:post, form_url).with(body: {
        accountId: "12345678-1234-1234-1234-123456789012",
        entityId: "123456789",
        requirementId: requirement_ids["AIGENERATEFD1DE"],
        fields: [{ id: ConnectAPIStubbing::Tunes::APP_COMPLIANCE_FIELD_ID, sValue: "NO" }]
      }).once
    end

    it('does nothing when the requirement is already "no"') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements(status: "COLLECTED_VERIFY_NOT_NECESSARY", form_id: "dddddddd-1111-2222-3333-444444444444")
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect(app.declare_no_compliance_requirement(:security_assessment)).to eq(false)
      expect(WebMock).not_to(have_requested(:post, metadata_url))
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('does nothing when Apple does not list the requirement for this app') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements(listed: false)
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect(app.declare_no_compliance_requirement(:security_assessment)).to eq(false)
      expect(WebMock).not_to(have_requested(:post, metadata_url))
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('never changes a requirement that has another answer') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements(status: "COLLECTED_VERIFY_PENDING", form_id: "dddddddd-1111-2222-3333-444444444444")
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect { app.declare_no_compliance_requirement(:security_assessment) }.to raise_error(Spaceship::ConnectAPI::ComplianceRequirementError, /"COLLECTED_VERIFY_PENDING", not unanswered/)
      expect(WebMock).not_to(have_requested(:post, metadata_url))
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('never answers a requirement that already has a form') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements(form_id: "dddddddd-1111-2222-3333-444444444444")
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect { app.declare_no_compliance_requirement(:security_assessment) }.to raise_error(Spaceship::ConnectAPI::ComplianceRequirementError, /not unanswered/)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('refuses a requirement spaceship does not know') do
      expect { app.declare_no_compliance_requirement(:vietnam_license) }.to raise_error(ArgumentError, /:security_assessment, :ai_generated_content/)
    end

    it('saves nothing when the form asks for a question it does not know') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata(key: "somethingelse1234")
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect { app.declare_no_compliance_requirement(:security_assessment) }.to raise_error(Spaceship::ConnectAPI::ComplianceRequirementError, /asks for "somethingelse1234"/)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('saves nothing when the form asks for another field with the question') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata(also_asks: "proofofacocb097")
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect { app.declare_no_compliance_requirement(:security_assessment) }.to raise_error(Spaceship::ConnectAPI::ComplianceRequirementError, /asks for "proofofacocb097"/)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('saves nothing when the form asks the Yes/No question twice') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata(also_asks: "doesyourap2852f")
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect { app.declare_no_compliance_requirement(:security_assessment) }.to raise_error(Spaceship::ConnectAPI::ComplianceRequirementError, /asks for "doesyourap2852f"/)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('saves nothing when "no" opens another field') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata(then_asks: "proofofacocb097")
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect { app.declare_no_compliance_requirement(:security_assessment) }.to raise_error(Spaceship::ConnectAPI::ComplianceRequirementError, /asks for "proofofacocb097"/)
      expect(WebMock).to(metadata_requests_with([{ id: ConnectAPIStubbing::Tunes::APP_COMPLIANCE_FIELD_ID, sValue: "NO" }]).once)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('saves nothing when the form has no question') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements
      stub_request(:post, metadata_url).to_return(status: 200, body: "{}", headers: { 'Content-Type' => 'application/json' })
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect { app.declare_no_compliance_requirement(:security_assessment) }.to raise_error(Spaceship::ConnectAPI::ComplianceRequirementError, /has no question to answer/)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('saves nothing when the form cannot be edited') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata(editable: false)
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect { app.declare_no_compliance_requirement(:security_assessment) }.to raise_error(Spaceship::ConnectAPI::ComplianceRequirementError, /does not allow editing/)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end

    it('saves nothing when the form does not offer "NO"') do
      ConnectAPIStubbing::Tunes.stub_get_app_compliance_requirements
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_metadata(options: ["YES"])
      ConnectAPIStubbing::Tunes.stub_post_app_compliance_requirement_form

      expect { app.declare_no_compliance_requirement(:security_assessment) }.to raise_error(Spaceship::ConnectAPI::ComplianceRequirementError, /does not offer "NO"/)
      expect(WebMock).not_to(have_requested(:post, form_url))
    end
  end
end

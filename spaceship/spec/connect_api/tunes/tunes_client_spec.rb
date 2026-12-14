describe Spaceship::ConnectAPI::Tunes::Client do
  let(:mock_tunes_client) { double('tunes_client') }
  let(:client) { Spaceship::ConnectAPI::Tunes::Client.new(another_client: mock_tunes_client) }
  let(:hostname) { Spaceship::ConnectAPI::Tunes::Client.hostname }
  let(:username) { 'spaceship@krausefx.com' }
  let(:password) { 'so_secret' }

  before do
    allow(mock_tunes_client).to receive(:team_id).and_return("123")
    allow(mock_tunes_client).to receive(:select_team)
    allow(mock_tunes_client).to receive(:csrf_tokens)
    allow(Spaceship::TunesClient).to receive(:login).and_return(mock_tunes_client)
    Spaceship::ConnectAPI.login(username, password, use_portal: false, use_tunes: true)
  end

  context 'sends api request' do
    before(:each) do
      allow(client).to receive(:handle_response)
    end

    def test_request_params(url, params)
      req_mock = double
      options_mock = double

      allow(req_mock).to receive(:headers).and_return({})

      expect(req_mock).to receive(:url).with(url)
      expect(req_mock).to receive(:params=).with(params)
      expect(req_mock).to receive(:options).and_return(options_mock)
      expect(options_mock).to receive(:params_encoder=).with(Faraday::NestedParamsEncoder)
      allow(req_mock).to receive(:status)

      return req_mock
    end

    def test_request_body(url, body)
      req_mock = double
      header_mock = double
      expect(req_mock).to receive(:url).with(url)
      expect(req_mock).to receive(:body=).with(JSON.generate(body))
      expect(req_mock).to receive(:headers).and_return(header_mock)
      expect(header_mock).to receive(:[]=).with("Content-Type", "application/json")
      allow(req_mock).to receive(:status)

      return req_mock
    end

    describe "appAvailabilities" do
      context 'get_app_availabilities' do
        let(:path) { "v2/appAvailabilities" }
        let(:app_id) { "123" }

        it 'succeeds' do
          url = "#{path}/#{app_id}"
          params = {
            include: "territoryAvailabilities",
            limit: { "territoryAvailabilities": 200 }
          }
          req_mock = test_request_params(url, params)
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_app_availabilities(app_id: app_id, includes: "territoryAvailabilities", limit: { "territoryAvailabilities": 200 })
        end
      end
    end

    describe "appStoreVersionReleaseRequests" do
      context 'post_app_store_version_release_request' do
        let(:path) { "v1/appStoreVersionReleaseRequests" }
        let(:app_store_version_id) { "123" }
        let(:body) do
          {
            data: {
              type: "appStoreVersionReleaseRequests",
              relationships: {
                appStoreVersion: {
                  data: {
                    type: "appStoreVersions",
                    id: app_store_version_id
                  }
                }
              }
            }
          }
        end

        it 'succeeds' do
          url = path
          req_mock = test_request_body(url, body)

          expect(client).to receive(:request).with(:post, resend: false).and_yield(req_mock).and_return(req_mock)
          client.post_app_store_version_release_request(app_store_version_id: app_store_version_id)
        end

        it 'does not retry on a server error' do
          url = path
          req_mock = test_request_body(url, body)
          allow(req_mock).to receive(:status).and_return(504)

          expect(client).to receive(:request).with(:post, resend: false).once.and_yield(req_mock).and_return(req_mock)
          client.post_app_store_version_release_request(app_store_version_id: app_store_version_id)
        end
      end
    end

    describe "territories" do
      context 'get_territories' do
        let(:path) { "v1/territories" }

        it 'succeeds' do
          params = {}
          req_mock = test_request_params(path, params)
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_territories
        end

        it 'succeeds with filter, includes, limit and sort' do
          params = { filter: { currency: "USD" }, include: "currency", limit: 200, sort: "id" }
          req_mock = test_request_params(path, params)
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_territories(filter: { currency: "USD" }, includes: "currency", limit: 200, sort: "id")
        end
      end
    end

    describe "reviewSubmissions" do
      context 'get_review_submissions' do
        let(:app_id) { "123456789-app" }
        let(:path) { "v1/apps/#{app_id}/reviewSubmissions" }

        it 'succeeds' do
          params = {}
          req_mock = test_request_params(path, params)
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_review_submissions(app_id: app_id)
        end
      end

      context 'get_review_submission' do
        let(:review_submission_id) { "123456789" }
        let(:path) { "v1/reviewSubmissions/#{review_submission_id}" }

        it 'succeeds' do
          params = {}
          req_mock = test_request_params(path, params)
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_review_submission(review_submission_id: review_submission_id)
        end
      end

      context 'post_review_submission' do
        let(:app_id) { "123456789-app" }
        let(:platform) { Spaceship::ConnectAPI::Platform::IOS }
        let(:path) { "v1/reviewSubmissions" }
        let(:body) do
          {
            data: {
              type: "reviewSubmissions",
              attributes: {
                platform: platform
              },
              relationships: {
                app: {
                  data: {
                    type: "apps",
                    id: app_id
                  }
                }
              }
            }
          }
        end

        it 'succeeds' do
          url = path
          req_mock = test_request_body(url, body)

          expect(client).to receive(:request).with(:post).and_yield(req_mock).and_return(req_mock)
          client.post_review_submission(app_id: app_id, platform: platform)
        end
      end

      context 'patch_review_submission' do
        let(:review_submission_id) { "123456789" }
        let(:attributes) { { submitted: true } }
        let(:path) { "v1/reviewSubmissions/#{review_submission_id}" }
        let(:body) do
          {
            data: {
              type: "reviewSubmissions",
              id: review_submission_id,
              attributes: attributes
            }
          }
        end

        it 'succeeds' do
          url = path
          req_mock = test_request_body(url, body)

          expect(client).to receive(:request).with(:patch).and_yield(req_mock).and_return(req_mock)
          client.patch_review_submission(review_submission_id: review_submission_id, attributes: attributes)
        end
      end
    end

    describe "reviewSubmissionItems" do
      context 'get_review_submission_items' do
        let(:review_submission_id) { "123456789" }
        let(:path) { "v1/reviewSubmissions/#{review_submission_id}/items" }

        it 'succeeds' do
          params = {}
          req_mock = test_request_params(path, params)
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_review_submission_items(review_submission_id: review_submission_id)
        end
      end

      context 'post_review_submission_item' do
        let(:review_submission_id) { "123456789" }
        let(:app_store_version_id) { "123456789-app-store-version" }
        let(:path) { "v1/reviewSubmissionItems" }
        let(:body) do
          {
            data: {
              type: "reviewSubmissionItems",
              relationships: {
                reviewSubmission: {
                  data: {
                    type: "reviewSubmissions",
                    id: review_submission_id
                  }
                },
                appStoreVersion: {
                  data: {
                    type: "appStoreVersions",
                    id: app_store_version_id
                  }
                }
              }
            }
          }
        end

        it 'succeeds' do
          url = path
          req_mock = test_request_body(url, body)

          expect(client).to receive(:request).with(:post).and_yield(req_mock).and_return(req_mock)
          client.post_review_submission_item(review_submission_id: review_submission_id, app_store_version_id: app_store_version_id)
        end
      end
    end

    describe "appInfoLocalizations" do
      context 'post_app_info_localization' do
        let(:app_info_id) { "123456789" }
        let(:attributes) { { locale: "en-US", name: "My App" } }
        let(:path) { "v1/appInfoLocalizations" }
        let(:body) do
          {
            data: {
              type: "appInfoLocalizations",
              attributes: attributes,
              relationships: {
                appInfo: {
                  data: {
                    type: "appInfos",
                    id: app_info_id
                  }
                }
              }
            }
          }
        end

        it 'uses the appInfo relationship' do
          url = path
          req_mock = test_request_body(url, body)

          expect(client).to receive(:request).with(:post).and_yield(req_mock).and_return(req_mock)
          client.post_app_info_localization(app_info_id: app_info_id, attributes: attributes)
        end
      end

      context 'delete_app_info_localization' do
        let(:app_info_localization_id) { "123456789" }
        let(:path) { "v1/appInfoLocalizations/#{app_info_localization_id}" }

        it 'succeeds' do
          params = {}
          req_mock = test_request_params(path, params)
          expect(client).to receive(:request).with(:delete).and_yield(req_mock).and_return(req_mock)
          client.delete_app_info_localization(app_info_localization_id: app_info_localization_id)
        end
      end
    end

    describe "routingAppCoverages" do
      let(:app_store_version_id) { "123" }
      let(:routing_app_coverage_id) { "456" }

      context 'get_routing_app_coverage' do
        let(:path) { "v1/appStoreVersions/#{app_store_version_id}/routingAppCoverage" }

        it 'succeeds' do
          params = {}
          req_mock = test_request_params(path, params)
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_routing_app_coverage(app_store_version_id: app_store_version_id)
        end
      end

      context 'post_routing_app_coverage' do
        let(:path) { "v1/routingAppCoverages" }
        let(:attributes) { { fileSize: 1024, fileName: "coverage.geojson" } }
        let(:body) do
          {
            data: {
              type: "routingAppCoverages",
              attributes: attributes,
              relationships: {
                appStoreVersion: {
                  data: {
                    type: "appStoreVersions",
                    id: app_store_version_id
                  }
                }
              }
            }
          }
        end

        it 'succeeds' do
          url = path
          req_mock = test_request_body(url, body)

          expect(client).to receive(:request).with(:post).and_yield(req_mock).and_return(req_mock)
          client.post_routing_app_coverage(app_store_version_id: app_store_version_id, attributes: attributes)
        end
      end

      context 'patch_routing_app_coverage' do
        let(:path) { "v1/routingAppCoverages/#{routing_app_coverage_id}" }
        let(:attributes) { { uploaded: true, sourceFileChecksum: "checksum" } }
        let(:body) do
          {
            data: {
              type: "routingAppCoverages",
              id: routing_app_coverage_id,
              attributes: attributes
            }
          }
        end

        it 'succeeds' do
          url = path
          req_mock = test_request_body(url, body)

          expect(client).to receive(:request).with(:patch).and_yield(req_mock).and_return(req_mock)
          client.patch_routing_app_coverage(routing_app_coverage_id: routing_app_coverage_id, attributes: attributes)
        end
      end

      context 'delete_routing_app_coverage' do
        let(:path) { "v1/routingAppCoverages/#{routing_app_coverage_id}" }

        it 'succeeds' do
          params = {}
          req_mock = test_request_params(path, params)
          expect(client).to receive(:request).with(:delete).and_yield(req_mock).and_return(req_mock)
          client.delete_routing_app_coverage(routing_app_coverage_id: routing_app_coverage_id)
        end
      end
    end

    describe "complianceForm" do
      let(:app_id) { "123456789" }
      let(:requirement_id) { "87654321-4321-4321-4321-210987654321" }
      let(:public_provider_id) { "12345678-1234-1234-1234-123456789012" }
      let(:account_url) { "https://appstoreconnect.apple.com/ppm/complianceform/v1/accounts/#{public_provider_id}" }

      before(:each) do
        allow(client).to receive(:user_details_data).and_return({ "provider" => { "providerId" => 4321, "publicProviderId" => public_provider_id } })
      end

      context 'get_compliance_requirements' do
        it 'uses the public provider id, not the numeric team id' do
          req_mock = test_request_params("#{account_url}/requirements", { contentId: app_id })
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_compliance_requirements(app_id: app_id)
        end
      end

      context 'get_compliance_requirement_form' do
        it 'succeeds' do
          req_mock = test_request_params("#{account_url}/requirements/#{requirement_id}/forms", { contentId: app_id })
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_compliance_requirement_form(requirement_id: requirement_id, app_id: app_id)
        end
      end

      context 'post_compliance_requirement_form' do
        let(:form) { { "contentId" => app_id, "countriesOrRegions" => ["EEA", "GBR", "USA"], "medicalDeviceData" => { "declaration" => "no" } } }

        it 'succeeds' do
          req_mock = test_request_body("#{account_url}/contents/#{app_id}/requirements/#{requirement_id}/forms", form)
          expect(client).to receive(:request).with(:post).and_yield(req_mock).and_return(req_mock)
          client.post_compliance_requirement_form(requirement_id: requirement_id, app_id: app_id, form: form)
        end
      end

      it 'refuses an App Store Connect API key session' do
        allow(client).to receive(:web_session?).and_return(false)
        expect(client).not_to receive(:request)
        expect do
          client.get_compliance_requirements(app_id: app_id)
        end.to raise_error(Spaceship::ConnectAPI::Tunes::ComplianceFormNotSupportedError, /logged in with an Apple ID/)
      end

      it 'fails clearly when the session has no public provider id' do
        allow(client).to receive(:user_details_data).and_return({ "provider" => nil })
        expect(client).not_to receive(:request)
        expect do
          client.get_compliance_requirements(app_id: app_id)
        end.to raise_error(Spaceship::ConnectAPI::Tunes::ComplianceFormNotSupportedError, /publicProviderId/)
      end
    end

    describe "appComplianceRequirements" do
      let(:app_id) { "123456789" }
      let(:requirement_id) { "aaaaaaaa-1111-2222-3333-444444444444" }
      let(:public_provider_id) { "12345678-1234-1234-1234-123456789012" }
      let(:account_url) { "https://appstoreconnect.apple.com/ppm/compliancerequirements/v1/accounts/#{public_provider_id}" }

      before(:each) do
        allow(client).to receive(:user_details_data).and_return({ "provider" => { "providerId" => 4321, "publicProviderId" => public_provider_id } })
      end

      context 'get_app_compliance_requirements' do
        it 'asks for the app as entity_id, on the public provider id, not the numeric team id' do
          req_mock = test_request_params("#{account_url}/requirements", { entity_id: app_id })
          expect(client).to receive(:request).with(:get).and_yield(req_mock).and_return(req_mock)
          client.get_app_compliance_requirements(app_id: app_id)
        end
      end

      context 'post_app_compliance_requirement_metadata' do
        it 'sends the draft answer and saves nothing' do
          fields = [{ "id" => "cccccccc-1111-2222-3333-444444444444", "sValue" => "NO" }]
          body = { accountId: public_provider_id, entityId: app_id, requirementId: requirement_id, form: { fields: fields } }
          req_mock = test_request_body("#{account_url}/entities/#{app_id}/requirements/#{requirement_id}/metadata", body)
          expect(client).to receive(:request).with(:post).and_yield(req_mock).and_return(req_mock)
          client.post_app_compliance_requirement_metadata(requirement_id: requirement_id, app_id: app_id, fields: fields)
        end

        it 'starts with no fields' do
          body = { accountId: public_provider_id, entityId: app_id, requirementId: requirement_id, form: { fields: [] } }
          req_mock = test_request_body("#{account_url}/entities/#{app_id}/requirements/#{requirement_id}/metadata", body)
          expect(client).to receive(:request).with(:post).and_yield(req_mock).and_return(req_mock)
          client.post_app_compliance_requirement_metadata(requirement_id: requirement_id, app_id: app_id)
        end
      end

      context 'post_app_compliance_requirement_form' do
        it 'saves the first answer, with a single try' do
          fields = [{ "id" => "cccccccc-1111-2222-3333-444444444444", "sValue" => "NO" }]
          body = { accountId: public_provider_id, entityId: app_id, requirementId: requirement_id, fields: fields }
          req_mock = test_request_body("#{account_url}/entities/#{app_id}/forms", body)
          expect(client).to receive(:request).with(:post, resend: false).and_yield(req_mock).and_return(req_mock)
          client.post_app_compliance_requirement_form(requirement_id: requirement_id, app_id: app_id, fields: fields)
        end
      end

      it 'refuses an App Store Connect API key session' do
        allow(client).to receive(:web_session?).and_return(false)
        expect(client).not_to receive(:request)
        expect do
          client.get_app_compliance_requirements(app_id: app_id)
        end.to raise_error(Spaceship::ConnectAPI::Tunes::ComplianceFormNotSupportedError, /logged in with an Apple ID/)
      end

      it 'fails clearly when the session has no public provider id' do
        allow(client).to receive(:user_details_data).and_return({ "provider" => nil })
        expect(client).not_to receive(:request)
        expect do
          client.post_app_compliance_requirement_form(requirement_id: requirement_id, app_id: app_id, fields: [])
        end.to raise_error(Spaceship::ConnectAPI::Tunes::ComplianceFormNotSupportedError, /publicProviderId/)
      end
    end
  end
end

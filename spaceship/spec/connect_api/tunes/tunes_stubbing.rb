class ConnectAPIStubbing
  class Tunes
    COMPLIANCE_FORM_ACCOUNT_URL = "https://appstoreconnect.apple.com/ppm/complianceform/v1/accounts/12345678-1234-1234-1234-123456789012"
    COMPLIANCE_REQUIREMENT_ID = "87654321-4321-4321-4321-210987654321"
    APP_COMPLIANCE_ACCOUNT_URL = "https://appstoreconnect.apple.com/ppm/compliancerequirements/v1/accounts/12345678-1234-1234-1234-123456789012"
    APP_COMPLIANCE_REQUIREMENT_IDS = {
      "SECURITYASF395E" => "aaaaaaaa-1111-2222-3333-444444444444",
      "AIGENERATEFD1DE" => "bbbbbbbb-1111-2222-3333-444444444444"
    }
    APP_COMPLIANCE_FIELD_ID = "cccccccc-1111-2222-3333-444444444444"

    class << self
      def read_fixture_file(filename)
        spaceship_fixture(File.join('spaceship', 'spec', 'connect_api', 'fixtures', 'tunes', filename))
      end

      def read_binary_fixture_file(filename)
        spaceship_fixture(File.join('spaceship', 'spec', 'connect_api', 'fixtures', 'tunes', filename), binary: true)
      end

      # Necessary, as we're now running this in a different context
      def stub_request(*args)
        WebMock::API.stub_request(*args)
      end

      def stub_get_app_availabilities_ready_for_distribution
        stub_request(:get, "https://appstoreconnect.apple.com/iris/v2/appAvailabilities/123456789?include=territoryAvailabilities&limit%5BterritoryAvailabilities%5D=200").
          to_return(status: 200, body: read_fixture_file('app_availabilities_ready_for_distribution.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_get_app_availabilities_removed_from_sale
        stub_request(:get, "https://appstoreconnect.apple.com/iris/v2/appAvailabilities/123456789?include=territoryAvailabilities&limit%5BterritoryAvailabilities%5D=200").
          to_return(status: 200, body: read_fixture_file('app_availabilities_removed_app.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_get_app_infos
        stub_request(:get, "https://appstoreconnect.apple.com/iris/v1/apps/123456789/appInfos").
          to_return(status: 200, body: read_fixture_file('app_infos.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_app_store_version_release_request
        stub_request(:post, "https://appstoreconnect.apple.com/iris/v1/appStoreVersionReleaseRequests").
          to_return(status: 200, body: read_fixture_file('app_store_version_release_request.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_create_review_submission
        stub_request(:post, "https://appstoreconnect.apple.com/iris/v1/reviewSubmissions").
          to_return(status: 200, body: read_fixture_file('review_submission_created.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_cancel_review_submission
        stub_request(:patch, "https://appstoreconnect.apple.com/iris/v1/reviewSubmissions/123456789").
          with(body: { data: WebMock::API.hash_including({ attributes: { canceled: true } }) }).
          to_return(status: 200, body: read_fixture_file('review_submission_cancelled.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_get_review_submission
        stub_request(:get, "https://appstoreconnect.apple.com/iris/v1/reviewSubmissions/123456789").
          to_return(status: 200, body: read_fixture_file('review_submission.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_get_review_submissions
        stub_request(:get, "https://appstoreconnect.apple.com/iris/v1/apps/123456789-app/reviewSubmissions").
          to_return(status: 200, body: read_fixture_file('review_submissions.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_submit_review_submission
        stub_request(:patch, "https://appstoreconnect.apple.com/iris/v1/reviewSubmissions/123456789").
          with(body: { data: WebMock::API.hash_including({ attributes: { submitted: true } }) }).
          to_return(status: 200, body: read_fixture_file('review_submission_submitted.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_create_review_submission_item
        stub_request(:post, "https://appstoreconnect.apple.com/iris/v1/reviewSubmissionItems").
          to_return(status: 200, body: read_fixture_file('review_submission_item_created.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_get_review_submission_items
        stub_request(:get, "https://appstoreconnect.apple.com/iris/v1/reviewSubmissions/123456789/items").
          to_return(status: 200, body: read_fixture_file('review_submission_items.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_get_app_custom_product_page
        stub_request(:get, "https://appstoreconnect.apple.com/iris/v1/appCustomProductPages/cpp-123?include=app").
          to_return(status: 200, body: read_fixture_file('app_custom_product_page.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_get_app_custom_product_page_versions
        stub_request(:get, "https://appstoreconnect.apple.com/iris/v1/appCustomProductPages/cpp-123/appCustomProductPageVersions").
          to_return(status: 200, body: read_fixture_file('app_custom_product_page_versions.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_get_compliance_requirements(required: true)
        body = JSON.parse(read_fixture_file('compliance_requirements.json'))
        body["requirementData"].first["requirements"] = [] unless required
        stub_request(:get, "#{COMPLIANCE_FORM_ACCOUNT_URL}/requirements?contentId=123456789").
          to_return(status: 200, body: JSON.generate(body), headers: { 'Content-Type' => 'application/json' })
      end

      # declaration: nil stubs a form that has never been answered
      def stub_get_compliance_requirement_form(declaration: "no")
        body = JSON.parse(read_fixture_file('compliance_requirement_form.json'))
        if declaration.nil?
          body["data"].delete("medicalDeviceData")
        else
          body["data"]["medicalDeviceData"]["declaration"] = declaration
        end
        stub_request(:get, "#{COMPLIANCE_FORM_ACCOUNT_URL}/requirements/#{COMPLIANCE_REQUIREMENT_ID}/forms?contentId=123456789").
          to_return(status: 200, body: JSON.generate(body), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_post_compliance_requirement_form
        stub_request(:post, "#{COMPLIANCE_FORM_ACCOUNT_URL}/contents/123456789/requirements/#{COMPLIANCE_REQUIREMENT_ID}/forms").
          to_return(status: 200, body: read_fixture_file('compliance_requirement_form.json'), headers: { 'Content-Type' => 'application/json' })
      end

      # `status` and `form_id` set the state of the requirement named `form_name`, the
      # other one stays unanswered. `listed: false` leaves it out of the list, and
      # `empty: true` answers like the service does for an app with none: no `data` at all.
      def stub_get_app_compliance_requirements(form_name: "SECURITYASF395E", status: "PENDING_COLLECT", form_id: nil, listed: true, empty: false)
        body = JSON.parse(read_fixture_file('app_compliance_requirements.json'))
        requirement = body["data"].find { |item| item["formName"] == form_name }
        requirement["status"] = status
        requirement["formId"] = form_id if form_id
        body["data"].delete(requirement) unless listed
        body.delete("data") if empty
        stub_request(:get, "#{APP_COMPLIANCE_ACCOUNT_URL}/requirements?entity_id=123456789").
          to_return(status: 200, body: JSON.generate(body), headers: { 'Content-Type' => 'application/json' })
      end

      # The form of the requirement named `form_name`: its Yes/No question (`key`, `editable`
      # and the `options` it offers) as the first request (no field answered yet) gets it,
      # `also_asks` names a second field asked together with it, and `then_asks` a field
      # that only opens once the question is answered.
      def stub_post_app_compliance_requirement_metadata(form_name: "SECURITYASF395E", key: "doesyourap2852f", editable: true, options: ["YES", "NO"], also_asks: nil, then_asks: nil)
        body = JSON.parse(read_fixture_file('app_compliance_requirement_metadata.json'))
        question = body["constraints"][APP_COMPLIANCE_FIELD_ID]
        question["presentation"]["options"] = options.map { |value| { "valueId" => value } }
        question["validation"]["editable"] = editable
        constraint_for = lambda do |field_key|
          { "presentation" => { "label" => "PPM.compliance.form.#{form_name}.field.#{field_key}.label" }, "validation" => { "editable" => true } }
        end
        question["presentation"]["label"] = constraint_for.call(key)["presentation"]["label"]
        body["constraints"]["extra-field-1"] = constraint_for.call(also_asks) if also_asks
        answered = JSON.parse(JSON.generate(body))
        answered["constraints"]["extra-field-2"] = constraint_for.call(then_asks) if then_asks

        url = "#{APP_COMPLIANCE_ACCOUNT_URL}/entities/123456789/requirements/#{APP_COMPLIANCE_REQUIREMENT_IDS[form_name]}/metadata"
        stub_request(:post, url).
          with { |request| JSON.parse(request.body).dig("form", "fields").empty? }.
          to_return(status: 200, body: JSON.generate(body), headers: { 'Content-Type' => 'application/json' })
        stub_request(:post, url).
          with { |request| !JSON.parse(request.body).dig("form", "fields").empty? }.
          to_return(status: 200, body: JSON.generate(answered), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_post_app_compliance_requirement_form
        stub_request(:post, "#{APP_COMPLIANCE_ACCOUNT_URL}/entities/123456789/forms").
          to_return(status: 200, body: read_fixture_file('app_compliance_requirement_form.json'), headers: { 'Content-Type' => 'application/json' })
      end

      def stub_webhooks
        stub_request(:get, "https://api.appstoreconnect.apple.com/v1/apps/123456789/webhooks").
          to_return(status: 200, body: read_fixture_file('webhooks.json'), headers: { 'Content-Type' => 'application/json' })

        stub_request(:post, "https://api.appstoreconnect.apple.com/v1/webhooks").
          to_return(status: 200, body: read_fixture_file('webhook.json'), headers: { 'Content-Type' => 'application/json' })

        stub_request(:delete, "https://api.appstoreconnect.apple.com/v1/webhooks/webhook-123").
          to_return(status: 200, body: "", headers: {})
      end
    end
  end
end

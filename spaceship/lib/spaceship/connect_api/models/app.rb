require 'time'
require_relative '../model'
require_relative './build'

# rubocop:disable Metrics/ClassLength
module Spaceship
  class ConnectAPI
    # Raised by App#declare_not_regulated_medical_device when the app is already
    # declared a regulated medical device: that answer carries regulatory data
    # only a person should change.
    class RegulatedMedicalDeviceDeclaredError < StandardError; end

    # Raised by App#declare_no_compliance_requirement when it cannot answer without
    # guessing: the requirement already has an answer other than "No", or its form is
    # not the single Yes/No question spaceship knows. Nothing is saved.
    class ComplianceRequirementError < StandardError; end

    class App
      include Spaceship::ConnectAPI::Model

      attr_accessor :name
      attr_accessor :bundle_id
      attr_accessor :sku
      attr_accessor :primary_locale
      attr_accessor :is_opted_in_to_distribute_ios_app_on_mac_app_store
      attr_accessor :removed
      attr_accessor :is_aag
      attr_accessor :available_in_new_territories
      attr_accessor :content_rights_declaration
      attr_accessor :app_store_versions
      attr_accessor :prices

      # Only available with Apple ID auth
      attr_accessor :distribution_type
      attr_accessor :educationDiscountType

      attr_accessor :app_clip_default_experience

      module ContentRightsDeclaration
        USES_THIRD_PARTY_CONTENT = "USES_THIRD_PARTY_CONTENT"
        DOES_NOT_USE_THIRD_PARTY_CONTENT = "DOES_NOT_USE_THIRD_PARTY_CONTENT"
      end

      module DistributionType
        APP_STORE = "APP_STORE"
        CUSTOM = "CUSTOM"
      end

      module EducationDiscountType
        DISCOUNTED = "DISCOUNTED"
        NOT_APPLICABLE = "NOT_APPLICABLE"
        NOT_DISCOUNTED = "NOT_DISCOUNTED"
      end

      self.attr_mapping({
        "name" => "name",
        "bundleId" => "bundle_id",
        "sku" => "sku",
        "primaryLocale" => "primary_locale",
        "isOptedInToDistributeIosAppOnMacAppStore" => "is_opted_in_to_distribute_ios_app_on_mac_app_store",
        "removed" => "removed",
        "isAAG" => "is_aag",
        "availableInNewTerritories" => "available_in_new_territories",
        "distributionType" => "distribution_type",
        "educationDiscountType" => "education_discount_type",

        "contentRightsDeclaration" => "content_rights_declaration",

        "appStoreVersions" => "app_store_versions",
        # This attribute is already deprecated. It will be removed in a future release.
        "prices" => "prices",
        "appClipDefaultExperience" => "app_clip_default_experience"
      })

      ESSENTIAL_INCLUDES = [
        "appStoreVersions"
      ].join(",")

      def self.type
        return "apps"
      end

      #
      # Apps
      #

      def self.all(client: nil, filter: {}, includes: ESSENTIAL_INCLUDES, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        resps = client.get_apps(filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      def self.find(bundle_id, client: nil)
        client ||= Spaceship::ConnectAPI
        return all(client: client, filter: { bundleId: bundle_id }).find do |app|
          app.bundle_id == bundle_id
        end
      end

      def self.create(client: nil, name: nil, version_string: nil, sku: nil, primary_locale: nil, bundle_id: nil, platforms: nil, company_name: nil)
        client ||= Spaceship::ConnectAPI
        client.post_app(
          name: name,
          version_string: version_string,
          sku: sku,
          primary_locale: primary_locale,
          bundle_id: bundle_id,
          platforms: platforms,
          company_name: company_name
        )
      end

      def self.get(client: nil, app_id: nil, includes: "appStoreVersions")
        client ||= Spaceship::ConnectAPI
        return client.get_app(app_id: app_id, includes: includes).first
      end

      # Updates app attributes, price tier and availability of an app in territories
      # Check Tunes patch_app method for explanation how to use territory_ids parameter with allow_removing_from_sale to remove app from sale
      def update(client: nil, attributes: nil, app_price_tier_id: nil, territory_ids: nil, allow_removing_from_sale: false)
        client ||= Spaceship::ConnectAPI
        attributes = reverse_attr_mapping(attributes)
        return client.patch_app(app_id: id, attributes: attributes, app_price_tier_id: app_price_tier_id, territory_ids: territory_ids, allow_removing_from_sale: allow_removing_from_sale)
      end

      #
      # App Info
      #

      def fetch_live_app_info(client: nil, includes: Spaceship::ConnectAPI::AppInfo::ESSENTIAL_INCLUDES)
        client ||= Spaceship::ConnectAPI
        states = [
          Spaceship::ConnectAPI::AppInfo::State::READY_FOR_DISTRIBUTION,
          Spaceship::ConnectAPI::AppInfo::State::PENDING_RELEASE,
          Spaceship::ConnectAPI::AppInfo::State::IN_REVIEW
        ]

        resp = client.get_app_infos(app_id: id, includes: includes)
        return resp.to_models.select do |model|
          states.include?(model.state)
        end.first
      end

      def fetch_edit_app_info(client: nil, includes: Spaceship::ConnectAPI::AppInfo::ESSENTIAL_INCLUDES)
        client ||= Spaceship::ConnectAPI
        states = [
          Spaceship::ConnectAPI::AppInfo::State::PREPARE_FOR_SUBMISSION,
          Spaceship::ConnectAPI::AppInfo::State::DEVELOPER_REJECTED,
          Spaceship::ConnectAPI::AppInfo::State::REJECTED,
          Spaceship::ConnectAPI::AppInfo::State::WAITING_FOR_REVIEW
        ]

        resp = client.get_app_infos(app_id: id, includes: includes)
        return resp.to_models.select do |model|
          states.include?(model.state)
        end.first
      end

      def fetch_latest_app_info(client: nil, includes: Spaceship::ConnectAPI::AppInfo::ESSENTIAL_INCLUDES)
        client ||= Spaceship::ConnectAPI
        resp = client.get_app_infos(app_id: id, includes: includes)
        return resp.to_models.first
      end

      #
      # App Availabilities
      #

      def get_app_availabilities(client: nil, filter: {}, includes: "territoryAvailabilities", limit: { "territoryAvailabilities": 200 })
        client ||= Spaceship::ConnectAPI
        resp = client.get_app_availabilities(app_id: id, filter: filter, includes: includes, limit: limit, sort: nil)
        return resp.to_models.first
      end

      #
      # Available Territories
      #

      def fetch_available_territories(client: nil, filter: {}, includes: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        filter ||= {}
        resps = client.get_available_territories(app_id: id, filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      #
      # App Pricing
      #

      def get_app_price_points(client: nil, filter: {}, includes: "territory", limit: 200, sort: nil)
        client ||= Spaceship::ConnectAPI
        resps = client.get_app_price_points(app_id: id, filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      def fetch_app_price_schedule(client: nil, includes: "baseTerritory")
        client ||= Spaceship::ConnectAPI
        response = client.get_app_price_schedule(app_id: id, includes: includes)
        return nil if response.body && response.body.key?("data") && response.body["data"].nil?
        return response.to_models.first
      end

      def fetch_app_prices(client: nil, filter: {}, includes: "priceTier", limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        resp = client.get_app_prices(app_id: id, filter: filter, includes: includes, limit: limit, sort: sort)
        return resp.to_models
      end

      #
      # App Store Versions
      #

      def reject_version_if_possible!(client: nil, platform: nil)
        client ||= Spaceship::ConnectAPI
        platform ||= Spaceship::ConnectAPI::Platform::IOS
        filter = {
          appVersionState: [
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::PENDING_APPLE_RELEASE,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::PENDING_DEVELOPER_RELEASE,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::IN_REVIEW,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::WAITING_FOR_REVIEW
          ].join(","),
          platform: platform
        }

        # Get the latest version
        version = get_app_store_versions(client: client, filter: filter, includes: "appStoreVersionSubmission")
                  .sort_by { |v| Gem::Version.new(v.version_string) }
                  .last

        return false if version.nil?
        return version.reject!
      end

      # Will make sure the current edit_version matches the given version number
      # This will either create a new version or change the version number
      # from an existing version
      # @return (Bool) Was something changed?
      def ensure_version!(version_string, platform: nil, client: nil)
        client ||= Spaceship::ConnectAPI
        app_store_version = get_edit_app_store_version(client: client, platform: platform)

        if app_store_version
          if version_string != app_store_version.version_string
            attributes = { versionString: version_string }
            app_store_version.update(client: client, attributes: attributes)
            return true
          end
          return false
        else
          attributes = { versionString: version_string, platform: platform }
          client.post_app_store_version(app_id: id, attributes: attributes)

          return true
        end
      end

      def get_latest_app_store_version(client: nil, platform: nil, includes: nil)
        client ||= Spaceship::ConnectAPI
        platform ||= Spaceship::ConnectAPI::Platform::IOS
        filter = {
          platform: platform
        }

        # Get the latest version
        return get_app_store_versions(client: client, filter: filter, includes: includes)
               .max_by { |v| Time.parse(v.created_date) }
      end

      def get_live_app_store_version(client: nil, platform: nil, includes: Spaceship::ConnectAPI::AppStoreVersion::ESSENTIAL_INCLUDES)
        client ||= Spaceship::ConnectAPI
        platform ||= Spaceship::ConnectAPI::Platform::IOS
        filter = {
          appVersionState: [
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::READY_FOR_DISTRIBUTION,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::PROCESSING_FOR_DISTRIBUTION
          ].join(","),
          platform: platform
        }
        return get_app_store_versions(client: client, filter: filter, includes: includes).first
      end

      def get_edit_app_store_version(client: nil, platform: nil, includes: Spaceship::ConnectAPI::AppStoreVersion::ESSENTIAL_INCLUDES)
        client ||= Spaceship::ConnectAPI
        platform ||= Spaceship::ConnectAPI::Platform::IOS
        filter = {
          appVersionState: [
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::PREPARE_FOR_SUBMISSION,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::DEVELOPER_REJECTED,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::REJECTED,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::METADATA_REJECTED,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::WAITING_FOR_REVIEW,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::INVALID_BINARY
          ].join(","),
          platform: platform
        }

        # Get the latest version
        return get_app_store_versions(client: client, filter: filter, includes: includes)
               .sort_by { |v| Gem::Version.new(v.version_string) }
               .last
      end

      def get_in_review_app_store_version(client: nil, platform: nil, includes: Spaceship::ConnectAPI::AppStoreVersion::ESSENTIAL_INCLUDES)
        client ||= Spaceship::ConnectAPI
        platform ||= Spaceship::ConnectAPI::Platform::IOS
        filter = {
          appVersionState: Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::IN_REVIEW,
          platform: platform
        }
        return get_app_store_versions(client: client, filter: filter, includes: includes).first
      end

      def get_pending_release_app_store_version(client: nil, platform: nil, includes: Spaceship::ConnectAPI::AppStoreVersion::ESSENTIAL_INCLUDES)
        client ||= Spaceship::ConnectAPI
        platform ||= Spaceship::ConnectAPI::Platform::IOS
        filter = {
          appVersionState: [
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::PENDING_APPLE_RELEASE,
            Spaceship::ConnectAPI::AppStoreVersion::AppVersionState::PENDING_DEVELOPER_RELEASE
          ].join(','),
          platform: platform
        }
        return get_app_store_versions(client: client, filter: filter, includes: includes).first
      end

      # @param limit [Integer, nil] how many versions to return at most; all of them when nil
      def get_app_store_versions(client: nil, filter: {}, includes: Spaceship::ConnectAPI::AppStoreVersion::ESSENTIAL_INCLUDES, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        resp = client.get_app_store_versions(app_id: id, filter: filter, includes: includes, limit: Spaceship::ConnectAPI::Response.page_size(limit), sort: sort)
        return resp.models_up_to(limit)
      end

      #
      # B2B
      #

      def disable_b2b
        update(attributes: {
          distributionType: DistributionType::APP_STORE,
          education_discount_type: EducationDiscountType::NOT_DISCOUNTED
        })
      end

      def enable_b2b
        update(attributes: {
          distributionType: App::DistributionType::CUSTOM,
          education_discount_type: EducationDiscountType::NOT_APPLICABLE
        })
      end

      #
      # Beta Feedback
      #

      def get_beta_feedback(client: nil, filter: {}, includes: "tester,build,screenshots", limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        filter ||= {}
        filter["build.app"] = id

        resps = client.get_beta_feedback(filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      #
      # Beta Testers
      #

      def get_beta_testers(client: nil, filter: {}, includes: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        filter ||= {}
        filter[:apps] = id

        resps = client.get_beta_testers(filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      #
      # Builds
      #

      # @param limit [Integer, nil] how many builds to return at most; all of them when nil
      def get_builds(client: nil, filter: {}, includes: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        filter ||= {}
        filter[:app] = id

        resp = client.get_builds(filter: filter, includes: includes, limit: Spaceship::ConnectAPI::Response.page_size(limit), sort: sort)
        return resp.models_up_to(limit)
      end

      def get_build_deliveries(client: nil, filter: {}, includes: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        filter ||= {}

        resps = client.get_build_deliveries(app_id: id, filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      def get_beta_app_localizations(client: nil, filter: {}, includes: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        filter ||= {}
        filter[:app] = id

        resps = client.get_beta_app_localizations(filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      def get_beta_groups(client: nil, filter: {}, includes: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        filter ||= {}
        filter[:app] = id

        resps = client.get_beta_groups(filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      def create_beta_group(client: nil, group_name: nil, is_internal_group: false, public_link_enabled: false, public_link_limit: 10_000, public_link_limit_enabled: false, has_access_to_all_builds: nil)
        client ||= Spaceship::ConnectAPI
        resps = client.create_beta_group(
          app_id: id,
          group_name: group_name,
          is_internal_group: is_internal_group,
          public_link_enabled: public_link_enabled,
          public_link_limit: public_link_limit,
          public_link_limit_enabled: public_link_limit_enabled,
          has_access_to_all_builds: has_access_to_all_builds
        ).all_pages
        return resps.flat_map(&:to_models).first
      end

      #
      # Education
      #

      def disable_educational_discount
        update(attributes: {
          education_discount_type: EducationDiscountType::NOT_DISCOUNTED
        })
      end

      def enable_educational_discount
        update(attributes: {
          education_discount_type: EducationDiscountType::DISCOUNTED
        })
      end

      #
      # Regulated Medical Device declaration
      # Only available with Apple ID auth
      #

      REGULATED_MEDICAL_DEVICE_REQUIREMENT = "MEDICAL_DEVICE"
      # The regions a saved form carries. The form's own option list names the
      # first one "EU", but saved forms (and the web UI's request) use "EEA".
      REGULATED_MEDICAL_DEVICE_REGIONS = ["EEA", "GBR", "USA"]

      # The app's MEDICAL_DEVICE compliance requirement as a Hash
      # ("id", "status" ("COLLECTED" once answered), "dateSigned", ...), or nil
      # when Apple does not require the declaration for this app.
      def fetch_regulated_medical_device_requirement(client: nil)
        client ||= Spaceship::ConnectAPI
        resp = client.get_compliance_requirements(app_id: id)
        requirements = (resp.body["requirementData"] || []).flat_map { |data| data["requirements"] || [] }
        return requirements.find { |requirement| requirement["name"] == REGULATED_MEDICAL_DEVICE_REQUIREMENT }
      end

      # "no", "yes", or nil when the declaration is not required or not answered yet.
      # Apple stores the answer lowercase; the form's radio options are "YES" and "NO".
      def fetch_regulated_medical_device_declaration(client: nil)
        client ||= Spaceship::ConnectAPI
        requirement = fetch_regulated_medical_device_requirement(client: client)
        return nil if requirement.nil?

        resp = client.get_compliance_requirement_form(requirement_id: requirement["id"], app_id: id)
        return resp.body.dig("data", "medicalDeviceData", "declaration")
      end

      # Declares that the app is NOT a regulated medical device in any region
      # Apple asks about (EEA, UK, US). Returns false when there is nothing to do
      # (not required, or already declared "no"). Never changes a "yes": that
      # answer carries regulatory data only a person should provide.
      def declare_not_regulated_medical_device(client: nil)
        client ||= Spaceship::ConnectAPI
        requirement = fetch_regulated_medical_device_requirement(client: client)
        return false if requirement.nil?

        resp = client.get_compliance_requirement_form(requirement_id: requirement["id"], app_id: id)
        data = resp.body["data"] || {}
        declaration = data.dig("medicalDeviceData", "declaration")
        return false if declaration == "no"
        raise RegulatedMedicalDeviceDeclaredError, "This app is declared a regulated medical device (#{declaration.inspect}); change it in App Store Connect" unless declaration.nil?

        form = data.except("medicalDeviceData").merge(
          "countriesOrRegions" => REGULATED_MEDICAL_DEVICE_REGIONS,
          "medicalDeviceData" => (data["medicalDeviceData"] || {}).merge("declaration" => "no")
        )
        client.post_compliance_requirement_form(requirement_id: requirement["id"], app_id: id, form: form)
        return true
      end

      #
      # App Compliance requirements (mainland China)
      # Only available with Apple ID auth
      #

      # The App Compliance requirements App Store Connect asks for an app available
      # in mainland China, by the `formName` its service reports. `declaration_field`
      # is the key, inside the label of the form's field, of the Yes/No question.
      APP_COMPLIANCE_REQUIREMENTS = {
        security_assessment: { form_name: "SECURITYASF395E", declaration_field: "doesyourap2852f" },
        ai_generated_content: { form_name: "AIGENERATEFD1DE", declaration_field: "doesyourap268df2" }
      }
      # What the service reports for a requirement nobody has answered yet, and for
      # one saved as "No".
      APP_COMPLIANCE_UNANSWERED_STATUS = "PENDING_COLLECT"
      APP_COMPLIANCE_DECLARED_NO_STATUS = "COLLECTED_VERIFY_NOT_NECESSARY"

      # Every App Compliance requirement of the app, answered or not, as an Array of
      # Hashes ("id", "formName", "status", "isRequired", "countries", "formId",
      # "dateSigned", ...). An unanswered one is "PENDING_COLLECT" with no "formId".
      def compliance_requirements(client: nil)
        client ||= Spaceship::ConnectAPI
        resp = client.get_app_compliance_requirements(app_id: id)
        # The service leaves `data` out for an app with none, which can leave no response body at all
        return resp&.body&.dig("data") || []
      end

      # Answers "No" to an App Compliance requirement, `:security_assessment` or
      # `:ai_generated_content` (or the "formName" Apple reports for them), the way
      # the web UI does: the answer is sent as a draft until the form asks for
      # nothing more, then saved. Returns false when there is nothing to do (Apple
      # does not list the requirement for this app, or it is already "No").
      #
      # Only answers a requirement nobody has answered yet. A "Yes" carries evidence
      # only a person should provide, so any other answer, and a form that asks for
      # more than the Yes/No question, raises ComplianceRequirementError and saves nothing.
      def declare_no_compliance_requirement(requirement, client: nil)
        client ||= Spaceship::ConnectAPI
        definition = APP_COMPLIANCE_REQUIREMENTS[requirement.to_s.to_sym] || APP_COMPLIANCE_REQUIREMENTS.values.find { |known| known[:form_name] == requirement.to_s }
        raise ArgumentError, "Unknown App Compliance requirement #{requirement.inspect}; use one of #{APP_COMPLIANCE_REQUIREMENTS.keys.map(&:inspect).join(', ')}" if definition.nil?

        entry = compliance_requirements(client: client).find { |item| item["formName"] == definition[:form_name] }
        return false if entry.nil? || entry["status"] == APP_COMPLIANCE_DECLARED_NO_STATUS
        unless entry["status"] == APP_COMPLIANCE_UNANSWERED_STATUS && entry["formId"].to_s.empty?
          raise ComplianceRequirementError, "App Compliance requirement #{definition[:form_name]} is #{entry['status'].inspect}, not unanswered; change it in App Store Connect"
        end

        fields = []
        loop do
          resp = client.post_app_compliance_requirement_metadata(requirement_id: entry["id"], app_id: id, fields: fields)
          constraints = resp&.body&.dig("constraints") || {}
          opened = constraints.reject { |field_id, _| fields.any? { |field| field["id"] == field_id } }
          break if opened.empty?

          opened.each do |field_id, constraint|
            key = constraint.dig("presentation", "label").to_s[/\.field\.([^.]+)/, 1]
            unless fields.empty? && key == definition[:declaration_field]
              raise ComplianceRequirementError, "App Compliance form #{definition[:form_name]} is not the single Yes/No question spaceship expects (it asks for #{key.inspect}); answer it in App Store Connect"
            end
            raise ComplianceRequirementError, "App Compliance form #{definition[:form_name]} does not allow editing its answer" unless constraint.dig("validation", "editable")

            options = (constraint.dig("presentation", "options") || []).map { |option| option["valueId"] }
            raise ComplianceRequirementError, "App Compliance form #{definition[:form_name]} does not offer \"NO\" (offers #{options.inspect})" unless options.empty? || options.include?("NO")

            fields << { "id" => field_id, "sValue" => "NO" }
          end
        end
        raise ComplianceRequirementError, "App Compliance form #{definition[:form_name]} has no question to answer" if fields.empty?

        client.post_app_compliance_requirement_form(requirement_id: entry["id"], app_id: id, fields: fields)
        return true
      end

      #
      # Review Submissions
      #

      def get_ready_review_submission(client: nil, platform:, includes: nil)
        client ||= Spaceship::ConnectAPI
        filter = {
          state: [
            Spaceship::ConnectAPI::ReviewSubmission::ReviewSubmissionState::READY_FOR_REVIEW
          ].join(","),
          platform: platform
        }

        return get_review_submissions(client: client, filter: filter, includes: includes).first
      end

      def get_in_progress_review_submission(client: nil, platform:, includes: nil)
        return get_in_progress_review_submissions(client: client, platform: platform, includes: includes).first
      end

      def get_in_progress_review_submissions(client: nil, platform:, includes: nil)
        client ||= Spaceship::ConnectAPI
        filter = {
          state: [
            Spaceship::ConnectAPI::ReviewSubmission::ReviewSubmissionState::WAITING_FOR_REVIEW,
            Spaceship::ConnectAPI::ReviewSubmission::ReviewSubmissionState::IN_REVIEW,
            Spaceship::ConnectAPI::ReviewSubmission::ReviewSubmissionState::UNRESOLVED_ISSUES
          ].join(","),
          platform: platform
        }

        return get_review_submissions(client: client, filter: filter, includes: includes)
      end

      # appStoreVersionForReview,items
      def get_review_submissions(client: nil, filter: {}, includes: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        resps = client.get_review_submissions(app_id: id, filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      def create_review_submission(client: nil, platform:)
        client ||= Spaceship::ConnectAPI
        resp = client.post_review_submission(app_id: id, platform: platform)
        return resp.to_models.first
      end

      #
      # Users
      #

      def add_users(client: nil, user_ids: nil)
        client ||= Spaceship::ConnectAPI
        user_ids.each do |user_id|
          client.add_user_visible_apps(user_id: user_id, app_ids: [id])
        end
      end

      def remove_users(client: nil, user_ids: nil)
        client ||= Spaceship::ConnectAPI
        user_ids.each do |user_id|
          client.delete_user_visible_apps(user_id: user_id, app_ids: [id])
        end
      end

      #
      # App Clips
      #

      def get_app_clips(client: nil, filter: {}, includes: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        resps = client.get_app_clips(app_id: id, filter: filter, includes: includes, limit: limit, sort: sort).all_pages
        resps.flat_map(&:to_models)
      end
    end
  end
end
# rubocop:enable Metrics/ClassLength

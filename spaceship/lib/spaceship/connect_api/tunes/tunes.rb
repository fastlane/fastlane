require 'spaceship/connect_api/tunes/client'

module Spaceship
  class ConnectAPI
    module Tunes
      # Raised when a compliance service (the regulated medical device declaration
      # or the App Compliance requirements) is used while authenticated with an
      # App Store Connect API key, or with a web session that has no team selected.
      # Apple only exposes them to Apple ID (web session) logins.
      class ComplianceFormNotSupportedError < StandardError; end

      module API
        module Version
          V1 = "v1"
          V2 = "v2"
          V3 = "v3"
        end

        def tunes_request_client=(tunes_request_client)
          @tunes_request_client = tunes_request_client
        end

        def tunes_request_client
          return @tunes_request_client if @tunes_request_client
          raise TypeError, "You need to instantiate this module with tunes_request_client"
        end

        #
        # ageRatingDeclarations
        #

        def get_age_rating_declaration(app_info_id: nil, app_store_version_id: nil)
          raise "Keyword 'app_store_version_id' is deprecated and 'app_info_id' is required" if app_store_version_id || app_info_id.nil?

          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appInfos/#{app_info_id}/ageRatingDeclaration", params)
        end

        def patch_age_rating_declaration(age_rating_declaration_id: nil, attributes: nil)
          body = {
            data: {
              type: "ageRatingDeclarations",
              id: age_rating_declaration_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/ageRatingDeclarations/#{age_rating_declaration_id}", body)
        end

        #
        # app
        #

        def post_app(name: nil, version_string: nil, sku: nil, primary_locale: nil, bundle_id: nil, platforms: nil, company_name: nil)
          included = []
          included << {
            type: "appInfos",
            id: "${new-appInfo-id}",
            relationships: {
              appInfoLocalizations: {
                data: [
                  {
                    type: "appInfoLocalizations",
                    id: "${new-appInfoLocalization-id}"
                  }
                ]
              }
            }
          }
          included << {
            type: "appInfoLocalizations",
            id: "${new-appInfoLocalization-id}",
            attributes: {
              locale: primary_locale,
              name: name
            }
          }

          platforms.each do |platform|
            included << {
              type: "appStoreVersions",
              id: "${store-version-#{platform}}",
              attributes: {
                platform: platform,
                versionString: version_string
              },
              relationships: {
                appStoreVersionLocalizations: {
                  data: [
                    {
                      type: "appStoreVersionLocalizations",
                      id: "${new-#{platform}VersionLocalization-id}"
                    }
                  ]
                }
              }
            }

            included << {
              type: "appStoreVersionLocalizations",
              id: "${new-#{platform}VersionLocalization-id}",
              attributes: {
                locale: primary_locale
              }
            }
          end

          data_for_app_store_versions = platforms.map do |platform|
            {
              type: "appStoreVersions",
              id: "${store-version-#{platform}}"
            }
          end

          relationships = {
            appStoreVersions: {
              data: data_for_app_store_versions
            },
            appInfos: {
              data: [
                {
                  type: "appInfos",
                  id: "${new-appInfo-id}"
                }
              ]
            }
          }

          app_attributes = {
            sku: sku,
            primaryLocale: primary_locale,
            bundleId: bundle_id
          }
          app_attributes[:companyName] = company_name if company_name

          body = {
            data: {
              type: "apps",
              attributes: app_attributes,
              relationships: relationships
            },
            included: included
          }

          tunes_request_client.post("#{Version::V1}/apps", body)
        end

        # Updates app attributes, price tier, visibility in regions or countries.
        # Use territory_ids with allow_removing_from_sale to remove app from sale
        # @param territory_ids updates app visibility in regions or countries.
        #   Possible values:
        #   empty array will remove app from sale if allow_removing_from_sale is true,
        #   array with territory ids will set availability to territories with those ids,
        #   nil will leave app availability on AppStore as is
        # @param allow_removing_from_sale allows for removing app from sale when territory_ids is an empty array
        def patch_app(app_id: nil, attributes: {}, app_price_tier_id: nil, territory_ids: nil, allow_removing_from_sale: false)
          relationships = {}
          included = []

          # Price tier
          unless app_price_tier_id.nil?
            relationships[:prices] = {
              data: [
                {
                  type: "appPrices",
                  id: "${price1}"
                }
              ]
            }

            included << {
              type: "appPrices",
              id: "${price1}",
              relationships: {
                app: {
                  data: {
                    type: "apps",
                    id: app_id
                  }
                },
                priceTier: {
                  data: {
                    type: "appPriceTiers",
                    id: app_price_tier_id.to_s
                  }
                }
              }
            }
          end

          # Territories
          unless territory_ids.nil?
            territories_data = territory_ids.map do |id|
              { type: "territories", id: id }
            end
            if !territories_data.empty? || allow_removing_from_sale
              relationships[:availableTerritories] = {
                data: territories_data
              }
            end
          end

          # Data
          data = {
            type: "apps",
            id: app_id
          }
          data[:relationships] = relationships unless relationships.empty?

          if !attributes.nil? && !attributes.empty?
            data[:attributes] = attributes
          end

          # Body
          body = {
            data: data
          }
          body[:included] = included unless included.empty?

          tunes_request_client.patch("#{Version::V1}/apps/#{app_id}", body)
        end

        #
        # appDataUsage
        #

        def get_app_data_usages(app_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/dataUsages", params)
        end

        def post_app_data_usage(app_id:, app_data_usage_category_id: nil, app_data_usage_protection_id: nil, app_data_usage_purpose_id: nil)
          raise "app_id is required " if app_id.nil?

          relationships = {
            app: {
              data: {
                type: "apps",
                id: app_id
              }
            }
          }

          if app_data_usage_category_id
            relationships[:category] = {
              data: {
                type: "appDataUsageCategories",
                id: app_data_usage_category_id
              }
            }
          end

          if app_data_usage_protection_id
            relationships[:dataProtection] = {
              data: {
                type: "appDataUsageDataProtections",
                id: app_data_usage_protection_id
              }
            }
          end

          if app_data_usage_purpose_id
            relationships[:purpose] = {
              data: {
                type: "appDataUsagePurposes",
                id: app_data_usage_purpose_id
              }
            }
          end

          body = {
            data: {
              type: "appDataUsages",
              relationships: relationships
            }
          }

          tunes_request_client.post("#{Version::V1}/appDataUsages", body)
        end

        def delete_app_data_usage(app_data_usage_id: nil)
          tunes_request_client.delete("#{Version::V1}/appDataUsages/#{app_data_usage_id}")
        end

        #
        # appDataUsageCategory
        #

        def get_app_data_usage_categories(filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appDataUsageCategories", params)
        end

        #
        # appDataUsagePurpose
        #

        def get_app_data_usage_purposes(filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appDataUsagePurposes", params)
        end

        #
        # appDataUsagesPublishState
        #

        def get_app_data_usages_publish_state(app_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/dataUsagePublishState", params)
        end

        def patch_app_data_usages_publish_state(app_data_usages_publish_state_id: nil, published: nil)
          body = {
            data: {
              type: "appDataUsagesPublishState",
              id: app_data_usages_publish_state_id,
              attributes: {
                published: published
              }
            }
          }

          tunes_request_client.patch("#{Version::V1}/appDataUsagesPublishState/#{app_data_usages_publish_state_id}", body)
        end

        #
        # complianceForm (regulated medical device declaration)
        #
        # Only available with Apple ID auth. App Store Connect's web UI saves this
        # declaration through a separate compliance-form service that the public
        # API does not expose. Its accounts are keyed by the session's PUBLIC
        # provider id (a UUID), not the numeric team id, which answers
        # 403 PPM.generic.unableProcessRequest.
        #

        def compliance_public_provider_id
          unless tunes_request_client.web_session?
            raise ComplianceFormNotSupportedError, "The compliance form can only be reached when logged in with an Apple ID; the App Store Connect API does not expose it"
          end

          public_provider_id = tunes_request_client.user_details_data.dig("provider", "publicProviderId")
          raise ComplianceFormNotSupportedError, "The compliance form needs an Apple ID session with a selected team (no publicProviderId found)" if public_provider_id.to_s.empty?
          return public_provider_id
        end

        def compliance_form_account_url
          "https://appstoreconnect.apple.com/ppm/complianceform/v1/accounts/#{compliance_public_provider_id}"
        end

        def get_compliance_requirements(app_id:)
          tunes_request_client.get("#{compliance_form_account_url}/requirements", { contentId: app_id })
        end

        def get_compliance_requirement_form(requirement_id:, app_id:)
          tunes_request_client.get("#{compliance_form_account_url}/requirements/#{requirement_id}/forms", { contentId: app_id })
        end

        # Submits the FIRST answer to a requirement form. Changing an existing
        # answer is a PUT to the same path, which also re-signs the form.
        def post_compliance_requirement_form(requirement_id:, app_id:, form:)
          tunes_request_client.post("#{compliance_form_account_url}/contents/#{app_id}/requirements/#{requirement_id}/forms", form)
        end

        #
        # appComplianceRequirements (App Compliance: mainland China Security Assessment, AI Generated Content)
        #
        # Only available with Apple ID auth, like the compliance form above. These
        # declarations live on a separate service (ppm/compliancerequirements) that
        # takes the app as `entity_id` / `entities/{id}`, and that service lists
        # none of the compliance form's requirements.
        #

        def app_compliance_account_url
          "https://appstoreconnect.apple.com/ppm/compliancerequirements/v1/accounts/#{compliance_public_provider_id}"
        end

        # Every requirement of the app, answered or not.
        def get_app_compliance_requirements(app_id:)
          tunes_request_client.get("#{app_compliance_account_url}/requirements", { entity_id: app_id })
        end

        # Computes the form for a draft answer and saves nothing: `constraints`
        # (keyed by field id) lists the fields the form asks for, so the answer is
        # sent again with each field it opens until the form asks for nothing new.
        def post_app_compliance_requirement_metadata(requirement_id:, app_id:, fields: [])
          body = {
            accountId: compliance_public_provider_id,
            entityId: app_id,
            requirementId: requirement_id,
            form: { fields: fields }
          }
          tunes_request_client.post("#{app_compliance_account_url}/entities/#{app_id}/requirements/#{requirement_id}/metadata", body)
        end

        # Saves the FIRST answer to a requirement. Changing an answer is a PUT to
        # `forms/{formId}`, which this client does not wrap. A single try, so a
        # gateway timeout does not resend a save Apple may have processed.
        def post_app_compliance_requirement_form(requirement_id:, app_id:, fields:)
          body = {
            accountId: compliance_public_provider_id,
            entityId: app_id,
            requirementId: requirement_id,
            fields: fields
          }
          tunes_request_client.post("#{app_compliance_account_url}/entities/#{app_id}/forms", body, tries: 1)
        end

        #
        # appPreview
        #

        def get_app_preview(app_preview_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appPreviews/#{app_preview_id}", params)
        end

        def post_app_preview(app_preview_set_id: nil, attributes: {})
          body = {
            data: {
              type: "appPreviews",
              attributes: attributes,
              relationships: {
                appPreviewSet: {
                  data: {
                    type: "appPreviewSets",
                    id: app_preview_set_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appPreviews", body)
        end

        def patch_app_preview(app_preview_id: nil, attributes: {})
          body = {
            data: {
              type: "appPreviews",
              id: app_preview_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appPreviews/#{app_preview_id}", body)
        end

        def delete_app_preview(app_preview_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appPreviews/#{app_preview_id}", params)
        end

        #
        # appPreviewSets
        #

        def get_app_preview_sets(app_store_version_localization_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appStoreVersionLocalizations/#{app_store_version_localization_id}/appPreviewSets", params)
        end

        def get_app_preview_set(app_preview_set_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appPreviewSets/#{app_preview_set_id}", params)
        end

        def post_app_preview_set(app_store_version_localization_id: nil, attributes: {})
          body = {
            data: {
              type: "appPreviewSets",
              attributes: attributes,
              relationships: {
                appStoreVersionLocalization: {
                  data: {
                    type: "appStoreVersionLocalizations",
                    id: app_store_version_localization_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appPreviewSets", body)
        end

        def delete_app_preview_set(app_preview_set_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appPreviewSets/#{app_preview_set_id}", params)
        end

        def patch_app_preview_set_previews(app_preview_set_id: nil, app_preview_ids: nil)
          app_preview_ids ||= []

          body = {
            data: app_preview_ids.map do |app_preview_id|
              {
                type: "appPreviews",
                id: app_preview_id
              }
            end
          }

          tunes_request_client.patch("#{Version::V1}/appPreviewSets/#{app_preview_set_id}/relationships/appPreviews", body)
        end

        #
        # appAvailabilities
        #

        def get_app_availabilities(app_id: nil, filter: nil, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: nil, includes: includes, limit: limit, sort: nil)
          tunes_request_client.get("#{Version::V2}/appAvailabilities/#{app_id}", params)
        end

        def get_app_availability_v2(app_id:)
          response = tunes_request_client.raw_request(:get, "#{Version::V1}/apps/#{app_id}/appAvailabilityV2")
          body = response.body
          # A fresh app reports a missing availability resource, not a missing app.
          if response.status == 404 && body.kind_of?(Hash)
            errors = body["errors"]
            error = errors.first if errors.kind_of?(Array) && errors.size == 1
            detail = error["detail"] if error.kind_of?(Hash) && error["code"] == "NOT_FOUND"
            return nil if detail.kind_of?(String) && detail.match?(/\bappAvailabilities\b/) && detail.include?("'#{app_id}'") && !detail.include?("'apps'")
          end

          unless response.status == 200 && body.kind_of?(Hash) && body.key?("data") && !body["errors"] && !body["error"] && body["statusCode"] != "ERROR"
            raise UnexpectedResponse, "Could not read app availability for #{app_id} (HTTP #{response.status})"
          end
          data = body["data"]
          return nil if data.nil?

          unless data.kind_of?(Hash) && data["type"] == "appAvailabilities" && data["id"].kind_of?(String) && !data["id"].empty?
            raise UnexpectedResponse, "App Store Connect returned invalid app availability for #{app_id}"
          end
          return Models.parse(body)
        end

        def get_app_territory_availabilities(app_availability_id:)
          params = tunes_request_client.build_params(includes: "territory", limit: 200)
          tunes_request_client.get("#{Version::V2}/appAvailabilities/#{app_availability_id}/territoryAvailabilities", params)
        end

        def post_app_availability_v2(app_id:, territories:)
          included = territories.map do |territory_id, available|
            {
              type: "territoryAvailabilities",
              id: "${#{territory_id}}",
              attributes: { available: available },
              relationships: { territory: { data: { type: "territories", id: territory_id } } }
            }
          end
          body = {
            data: {
              type: "appAvailabilities",
              attributes: { availableInNewTerritories: false },
              relationships: {
                app: { data: { type: "apps", id: app_id } },
                territoryAvailabilities: { data: included.map { |entry| entry.slice(:type, :id) } }
              }
            },
            included: included
          }
          tunes_request_client.post("#{Version::V2}/appAvailabilities", body, tries: 1)
        end

        #
        # availableTerritories
        #

        def get_available_territories(app_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/availableTerritories", params)
        end

        #
        # appPrices
        #

        def get_app_prices(app_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appPrices", params)
        end

        def get_app_price(app_price_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appPrices/#{app_price_id}", params)
        end

        #
        # appPricePoints
        #
        def get_app_price_points(app_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          path = app_id ? "#{Version::V1}/apps/#{app_id}/appPricePoints" : "#{Version::V1}/appPricePoints"
          tunes_request_client.get(path, params)
        end

        #
        # appPriceSchedules
        #

        def get_app_price_schedule(app_id:, includes: nil)
          params = tunes_request_client.build_params(includes: includes)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/appPriceSchedule", params)
        end

        def get_app_price_schedule_manual_prices(app_price_schedule_id:, filter: {}, includes: nil, limit: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit)
          tunes_request_client.get("#{Version::V1}/appPriceSchedules/#{app_price_schedule_id}/manualPrices", params)
        end

        def post_app_price_schedule(app_id:, base_territory_id:, price_point_id:, preserved_price_ids: [])
          new_price = {
            type: "appPrices",
            id: "${new-price}",
            attributes: { startDate: nil, endDate: nil },
            relationships: { appPricePoint: { data: { type: "appPricePoints", id: price_point_id } } }
          }
          prices = preserved_price_ids.map { |id| { type: "appPrices", id: id } }
          prices << { type: "appPrices", id: new_price[:id] }
          body = {
            data: {
              type: "appPriceSchedules",
              relationships: {
                app: { data: { type: "apps", id: app_id } },
                baseTerritory: { data: { type: "territories", id: base_territory_id } },
                manualPrices: { data: prices }
              }
            },
            included: [new_price]
          }
          tunes_request_client.post("#{Version::V1}/appPriceSchedules", body, tries: 1)
        end

        #
        # appReviewAttachments
        #

        def post_app_store_review_attachment(app_store_review_detail_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreReviewAttachments",
              attributes: attributes,
              relationships: {
                appStoreReviewDetail: {
                  data: {
                    type: "appStoreReviewDetails",
                    id: app_store_review_detail_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appStoreReviewAttachments", body)
        end

        def patch_app_store_review_attachment(app_store_review_attachment_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreReviewAttachments",
              id: app_store_review_attachment_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appStoreReviewAttachments/#{app_store_review_attachment_id}", body)
        end

        def delete_app_store_review_attachment(app_store_review_attachment_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appStoreReviewAttachments/#{app_store_review_attachment_id}", params)
        end

        #
        # appScreenshotSets
        #

        def get_app_screenshot_sets(app_store_version_localization_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appStoreVersionLocalizations/#{app_store_version_localization_id}/appScreenshotSets", params)
        end

        def get_app_screenshot_set(app_screenshot_set_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appScreenshotSets/#{app_screenshot_set_id}", params)
        end

        def post_app_screenshot_set(app_store_version_localization_id: nil, attributes: {})
          body = {
            data: {
              type: "appScreenshotSets",
              attributes: attributes,
              relationships: {
                appStoreVersionLocalization: {
                  data: {
                    type: "appStoreVersionLocalizations",
                    id: app_store_version_localization_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appScreenshotSets", body)
        end

        def patch_app_screenshot_set_screenshots(app_screenshot_set_id: nil, app_screenshot_ids: nil)
          app_screenshot_ids ||= []

          body = {
            data: app_screenshot_ids.map do |app_screenshot_id|
              {
                type: "appScreenshots",
                id: app_screenshot_id
              }
            end
          }

          tunes_request_client.patch("#{Version::V1}/appScreenshotSets/#{app_screenshot_set_id}/relationships/appScreenshots", body)
        end

        def delete_app_screenshot_set(app_screenshot_set_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appScreenshotSets/#{app_screenshot_set_id}", params)
        end

        #
        # App Asset Library (App Store Connect API 4.5)
        #

        def get_app_asset_library(app_id:)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/assetLibrary", {})
        end

        def get_app_asset_library_ref_data(filter: {})
          params = tunes_request_client.build_params(filter: filter, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appAssetLibraryRefData", params)
        end

        def get_app_asset_library_image(app_asset_library_image_id:)
          tunes_request_client.get("#{Version::V1}/appAssetLibraryImages/#{app_asset_library_image_id}", {})
        end

        def post_app_asset_library_image(app_asset_library_id:, attributes: {})
          body = {
            data: {
              type: 'appAssetLibraryImages',
              attributes: attributes,
              relationships: {
                assetLibrary: { data: { type: 'appAssetLibraries', id: app_asset_library_id } }
              }
            }
          }
          tunes_request_client.post("#{Version::V1}/appAssetLibraryImages", body, tries: 1)
        end

        def patch_app_asset_library_image(app_asset_library_image_id:, attributes: {})
          body = { data: { type: 'appAssetLibraryImages', id: app_asset_library_image_id, attributes: attributes } }
          tunes_request_client.patch("#{Version::V1}/appAssetLibraryImages/#{app_asset_library_image_id}", body)
        end

        def get_app_asset_library_placements(app_store_version_localization_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appStoreVersionLocalizations/#{app_store_version_localization_id}/placements", params)
        end

        def post_app_asset_library_placement(app_store_version_localization_id:, image_id:, attributes: {})
          body = {
            data: {
              type: 'appAssetLibraryPlacements',
              attributes: attributes,
              relationships: {
                image: { data: { type: 'appAssetLibraryImages', id: image_id } },
                appStoreVersionLocalization: { data: { type: 'appStoreVersionLocalizations', id: app_store_version_localization_id } }
              }
            }
          }
          tunes_request_client.post("#{Version::V1}/appAssetLibraryPlacements", body, tries: 1)
        end

        def delete_app_asset_library_placement(app_asset_library_placement_id:)
          tunes_request_client.delete("#{Version::V1}/appAssetLibraryPlacements/#{app_asset_library_placement_id}", {})
        end

        #
        # appScreenshots
        #

        def get_app_screenshot(app_screenshot_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appScreenshots/#{app_screenshot_id}", params)
        end

        def post_app_screenshot(app_screenshot_set_id: nil, attributes: {})
          body = {
            data: {
              type: "appScreenshots",
              attributes: attributes,
              relationships: {
                appScreenshotSet: {
                  data: {
                    type: "appScreenshotSets",
                    id: app_screenshot_set_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appScreenshots", body, tries: 1)
        end

        def patch_app_screenshot(app_screenshot_id: nil, attributes: {})
          body = {
            data: {
              type: "appScreenshots",
              id: app_screenshot_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appScreenshots/#{app_screenshot_id}", body)
        end

        def delete_app_screenshot(app_screenshot_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appScreenshots/#{app_screenshot_id}", params)
        end

        #
        # Custom Product Pages
        #

        def get_app_custom_product_pages(app_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/appCustomProductPages", params)
        end

        def get_app_custom_product_page(app_custom_product_page_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appCustomProductPages/#{app_custom_product_page_id}", params)
        end

        # AppCustomProductPageVersions
        def get_app_custom_product_page_versions(app_custom_product_page_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appCustomProductPages/#{app_custom_product_page_id}/appCustomProductPageVersions", params)
        end

        def get_app_custom_product_page_version(app_custom_product_page_version_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appCustomProductPageVersions/#{app_custom_product_page_version_id}", params)
        end

        # AppCustomProductPageLocalizations (under Versions)
        def get_app_custom_product_page_version_localizations(app_custom_product_page_version_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appCustomProductPageVersions/#{app_custom_product_page_version_id}/appCustomProductPageLocalizations", params)
        end

        def post_app_custom_product_page_version_localization(app_custom_product_page_version_id: nil, attributes: {})
          body = {
            data: {
              type: "appCustomProductPageLocalizations",
              attributes: attributes,
              relationships: {
                appCustomProductPageVersion: {
                  data: {
                    type: "appCustomProductPageVersions",
                    id: app_custom_product_page_version_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appCustomProductPageLocalizations", body)
        end

        def get_app_custom_product_page_localization(app_custom_product_page_localization_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appCustomProductPageLocalizations/#{app_custom_product_page_localization_id}", params)
        end

        # App Screenshot Sets for Custom Product Page Localizations
        def get_app_custom_product_page_localization_app_screenshot_sets(app_custom_product_page_localization_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appCustomProductPageLocalizations/#{app_custom_product_page_localization_id}/appScreenshotSets", params)
        end

        def post_app_custom_product_page_localization_app_screenshot_set(app_custom_product_page_localization_id: nil, attributes: {})
          body = {
            data: {
              type: "appScreenshotSets",
              attributes: attributes,
              relationships: {
                appCustomProductPageLocalization: {
                  data: {
                    type: "appCustomProductPageLocalizations",
                    id: app_custom_product_page_localization_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appScreenshotSets", body)
        end

        #
        # appInfos
        #

        def get_app_infos(app_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/appInfos", params)
        end

        def patch_app_info(app_info_id: nil, attributes: {})
          attributes ||= {}

          data = {
            type: "appInfos",
            id: app_info_id
          }
          data[:attributes] = attributes unless attributes.empty?

          body = {
            data: data
          }

          tunes_request_client.patch("#{Version::V1}/appInfos/#{app_info_id}", body)
        end

        #
        # Adding the key will create/update (if value) or delete if nil
        # Not including a key will leave as is
        # category_id_map: {
        #   primary_category_id: "GAMES",
        #   primary_subcategory_one_id: "PUZZLE",
        #   primary_subcategory_two_id: "STRATEGY",
        #   secondary_category_id: nil,
        #   secondary_subcategory_one_id: nil,
        #   secondary_subcategory_two_id: nil
        # }
        #
        def patch_app_info_categories(app_info_id: nil, category_id_map: nil)
          category_id_map ||= {}
          primary_category_id = category_id_map[:primary_category_id]
          primary_subcategory_one_id = category_id_map[:primary_subcategory_one_id]
          primary_subcategory_two_id = category_id_map[:primary_subcategory_two_id]
          secondary_category_id = category_id_map[:secondary_category_id]
          secondary_subcategory_one_id = category_id_map[:secondary_subcategory_one_id]
          secondary_subcategory_two_id = category_id_map[:secondary_subcategory_two_id]

          relationships = {}

          # Only update if key is included (otherwise category will be removed)
          if category_id_map.include?(:primary_category_id)
            relationships[:primaryCategory] = {
              data: primary_category_id ? { type: "appCategories", id: primary_category_id } : nil
            }
          end

          # Only update if key is included (otherwise category will be removed)
          if category_id_map.include?(:primary_subcategory_one_id)
            relationships[:primarySubcategoryOne] = {
              data: primary_subcategory_one_id ? { type: "appCategories", id: primary_subcategory_one_id } : nil
            }
          end

          # Only update if key is included (otherwise category will be removed)
          if category_id_map.include?(:primary_subcategory_two_id)
            relationships[:primarySubcategoryTwo] = {
              data: primary_subcategory_two_id ? { type: "appCategories", id: primary_subcategory_two_id } : nil
            }
          end

          # Only update if key is included (otherwise category will be removed)
          if category_id_map.include?(:secondary_category_id)
            relationships[:secondaryCategory] = {
              data: secondary_category_id ? { type: "appCategories", id: secondary_category_id } : nil
            }
          end

          # Only update if key is included (otherwise category will be removed)
          if category_id_map.include?(:secondary_subcategory_one_id)
            relationships[:secondarySubcategoryOne] = {
              data: secondary_subcategory_one_id ? { type: "appCategories", id: secondary_subcategory_one_id } : nil
            }
          end

          # Only update if key is included (otherwise category will be removed)
          if category_id_map.include?(:secondary_subcategory_two_id)
            relationships[:secondarySubcategoryTwo] = {
              data: secondary_subcategory_two_id ? { type: "appCategories", id: secondary_subcategory_two_id } : nil
            }
          end

          data = {
            type: "appInfos",
            id: app_info_id
          }
          data[:relationships] = relationships unless relationships.empty?

          body = {
            data: data
          }

          tunes_request_client.patch("#{Version::V1}/appInfos/#{app_info_id}", body)
        end

        def delete_app_info(app_info_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appInfos/#{app_info_id}", params)
        end

        #
        # appInfoLocalizations
        #

        def get_app_info_localizations(app_info_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appInfos/#{app_info_id}/appInfoLocalizations", params)
        end

        def post_app_info_localization(app_info_id: nil, attributes: {})
          body = {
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

          tunes_request_client.post("#{Version::V1}/appInfoLocalizations", body)
        end

        def patch_app_info_localization(app_info_localization_id: nil, attributes: {})
          body = {
            data: {
              type: "appInfoLocalizations",
              id: app_info_localization_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appInfoLocalizations/#{app_info_localization_id}", body)
        end

        def delete_app_info_localization(app_info_localization_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appInfoLocalizations/#{app_info_localization_id}", params)
        end

        #
        # appStoreReviewDetails
        #

        def get_app_store_review_detail(app_store_version_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appStoreVersions/#{app_store_version_id}/appStoreReviewDetail", params)
        end

        def post_app_store_review_detail(app_store_version_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreReviewDetails",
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

          tunes_request_client.post("#{Version::V1}/appStoreReviewDetails", body)
        end

        def patch_app_store_review_detail(app_store_review_detail_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreReviewDetails",
              id: app_store_review_detail_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appStoreReviewDetails/#{app_store_review_detail_id}", body)
        end

        #
        # appClipAppStoreReviewDetails
        #

        def post_app_clip_app_store_review_detail(app_clip_default_experience_id: nil, attributes: {})
          body = {
            data: {
              type: "appClipAppStoreReviewDetails",
              attributes: attributes,
              relationships: {
                appClipDefaultExperience: {
                  data: {
                    type: "appClipDefaultExperiences",
                    id: app_clip_default_experience_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appClipAppStoreReviewDetails", body)
        end

        def patch_app_clip_app_store_review_detail(app_clip_app_store_review_detail_id: nil, attributes: {})
          body = {
            data: {
              type: "appClipAppStoreReviewDetails",
              id: app_clip_app_store_review_detail_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appClipAppStoreReviewDetails/#{app_clip_app_store_review_detail_id}", body)
        end

        #
        # appStoreVersionLocalizations
        #

        def get_app_store_version_localizations(app_store_version_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appStoreVersions/#{app_store_version_id}/appStoreVersionLocalizations", params)
        end

        def get_app_store_version_localization(app_store_version_localization_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appStoreVersionLocalizations/#{app_store_version_localization_id}", params)
        end

        def post_app_store_version_localization(app_store_version_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreVersionLocalizations",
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

          tunes_request_client.post("#{Version::V1}/appStoreVersionLocalizations", body)
        end

        def patch_app_store_version_localization(app_store_version_localization_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreVersionLocalizations",
              id: app_store_version_localization_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appStoreVersionLocalizations/#{app_store_version_localization_id}", body)
        end

        def delete_app_store_version_localization(app_store_version_localization_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appStoreVersionLocalizations/#{app_store_version_localization_id}", params)
        end

        #
        # appStoreVersionPhasedReleases
        #

        def get_app_store_version_phased_release(app_store_version_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appStoreVersions/#{app_store_version_id}/appStoreVersionPhasedRelease", params)
        end

        def post_app_store_version_phased_release(app_store_version_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreVersionPhasedReleases",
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

          tunes_request_client.post("#{Version::V1}/appStoreVersionPhasedReleases", body)
        end

        def patch_app_store_version_phased_release(app_store_version_phased_release_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreVersionPhasedReleases",
              attributes: attributes,
              id: app_store_version_phased_release_id
            }
          }

          tunes_request_client.patch("#{Version::V1}/appStoreVersionPhasedReleases/#{app_store_version_phased_release_id}", body)
        end

        def delete_app_store_version_phased_release(app_store_version_phased_release_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appStoreVersionPhasedReleases/#{app_store_version_phased_release_id}", params)
        end

        #
        # appStoreVersions
        #

        def get_app_store_versions(app_id: nil, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/appStoreVersions", params)
        end

        def get_app_store_version(app_store_version_id: nil, includes: nil)
          params = tunes_request_client.build_params(filter: nil, includes: includes, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appStoreVersions/#{app_store_version_id}", params)
        end

        def post_app_store_version(app_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreVersions",
              attributes: attributes,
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

          tunes_request_client.post("#{Version::V1}/appStoreVersions", body)
        end

        def patch_app_store_version(app_store_version_id: nil, attributes: {})
          body = {
            data: {
              type: "appStoreVersions",
              id: app_store_version_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appStoreVersions/#{app_store_version_id}", body)
        end

        def patch_app_store_version_with_build(app_store_version_id: nil, build_id: nil)
          data = nil
          if build_id
            data = {
              type: "builds",
              id: build_id
            }
          end

          body = {
            data: {
              type: "appStoreVersions",
              id: app_store_version_id,
              relationships: {
                build: {
                  data: data
                }
              }
            }
          }

          tunes_request_client.patch("#{Version::V1}/appStoreVersions/#{app_store_version_id}", body)
        end

        #
        # appStoreVersionPhasedReleases
        #

        def get_reset_ratings_request(app_store_version_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appStoreVersions/#{app_store_version_id}/resetRatingsRequest", params)
        end

        def post_reset_ratings_request(app_store_version_id: nil)
          body = {
            data: {
              type: "resetRatingsRequests",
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

          tunes_request_client.post("#{Version::V1}/resetRatingsRequests", body)
        end

        def delete_reset_ratings_request(reset_ratings_request_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/resetRatingsRequests/#{reset_ratings_request_id}", params)
        end

        #
        # routingAppCoverages
        #

        def get_routing_app_coverage(app_store_version_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appStoreVersions/#{app_store_version_id}/routingAppCoverage", params)
        end

        def post_routing_app_coverage(app_store_version_id: nil, attributes: {})
          body = {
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

          tunes_request_client.post("#{Version::V1}/routingAppCoverages", body)
        end

        def patch_routing_app_coverage(routing_app_coverage_id: nil, attributes: {})
          body = {
            data: {
              type: "routingAppCoverages",
              id: routing_app_coverage_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/routingAppCoverages/#{routing_app_coverage_id}", body)
        end

        def delete_routing_app_coverage(routing_app_coverage_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/routingAppCoverages/#{routing_app_coverage_id}", params)
        end

        #
        # appStoreVersionSubmissions
        #

        def get_app_store_version_submission(app_store_version_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.get("#{Version::V1}/appStoreVersions/#{app_store_version_id}/appStoreVersionSubmission", params)
        end

        def post_app_store_version_submission(app_store_version_id: nil)
          body = {
            data: {
              type: "appStoreVersionSubmissions",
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

          tunes_request_client.post("#{Version::V1}/appStoreVersionSubmissions", body)
        end

        def delete_app_store_version_submission(app_store_version_submission_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/appStoreVersionSubmissions/#{app_store_version_submission_id}", params)
        end

        #
        # appStoreVersionReleaseRequests
        #

        def post_app_store_version_release_request(app_store_version_id: nil)
          body = {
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

          # App Store Connect can return a 500/504 after it has accepted the release request. A retry is then
          # rejected because the version is already being released, so leave it to the caller to check the version state
          tunes_request_client.post("#{Version::V1}/appStoreVersionReleaseRequests", body, tries: 1)
        end

        #
        # customAppUsers
        #

        def get_custom_app_users(app_id: nil, filter: nil, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/customAppUsers", params)
        end

        def post_custom_app_user(app_id: nil, apple_id: nil)
          body = {
              data: {
                  type: "customAppUsers",
                  attributes: {
                    appleId: apple_id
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

          tunes_request_client.post("#{Version::V1}/customAppUsers", body)
        end

        def delete_custom_app_user(custom_app_user_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/customAppUsers/#{custom_app_user_id}", params)
        end

        #
        # customOrganizationUsers
        #

        def get_custom_app_organization(app_id: nil, filter: nil, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/customAppOrganizations", params)
        end

        def post_custom_app_organization(app_id: nil, device_enrollment_program_id: nil, name: nil)
          body = {
              data: {
                  type: "customAppOrganizations",
                  attributes: {
                    deviceEnrollmentProgramId: device_enrollment_program_id,
                    name: name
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

          tunes_request_client.post("#{Version::V1}/customAppOrganizations", body)
        end

        def delete_custom_app_organization(custom_app_organization_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/customAppOrganizations/#{custom_app_organization_id}", params)
        end

        #
        # reviewSubmissions
        #

        def get_review_submissions(app_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/reviewSubmissions", params)
        end

        def get_review_submission(review_submission_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/reviewSubmissions/#{review_submission_id}", params)
        end

        def post_review_submission(app_id:, platform:)
          body = {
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

          tunes_request_client.post("#{Version::V1}/reviewSubmissions", body)
        end

        def patch_review_submission(review_submission_id:, attributes: nil)
          body = {
            data: {
              type: "reviewSubmissions",
              id: review_submission_id,
              attributes: attributes,
            }
          }

          tunes_request_client.patch("#{Version::V1}/reviewSubmissions/#{review_submission_id}", body)
        end

        #
        # reviewSubmissionItems
        #

        def get_review_submission_items(review_submission_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/reviewSubmissions/#{review_submission_id}/items", params)
        end

        def post_review_submission_item(review_submission_id:, app_store_version_id: nil)
          body = {
            data: {
              type: "reviewSubmissionItems",
              relationships: {
                reviewSubmission: {
                  data: {
                    type: "reviewSubmissions",
                    id: review_submission_id
                  }
                }
              }
            }
          }

          unless app_store_version_id.nil?
            body[:data][:relationships][:appStoreVersion] = {
              data: {
                type: "appStoreVersions",
                id: app_store_version_id
              }
            }
          end

          tunes_request_client.post("#{Version::V1}/reviewSubmissionItems", body)
        end

        #
        # sandboxTesters
        #

        def get_sandbox_testers(filter: nil, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/sandboxTesters", params)
        end

        def post_sandbox_tester(attributes: {})
          body = {
            data: {
              type: "sandboxTesters",
              attributes: attributes
            }
          }

          tunes_request_client.post("#{Version::V1}/sandboxTesters", body)
        end

        def delete_sandbox_tester(sandbox_tester_id: nil)
          params = tunes_request_client.build_params(filter: nil, includes: nil, limit: nil, sort: nil)
          tunes_request_client.delete("#{Version::V1}/sandboxTesters/#{sandbox_tester_id}", params)
        end

        #
        # territories
        #

        def get_territories(filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/territories", params)
        end

        #
        # resolutionCenter
        #
        # As of 2022-11-11:
        # This is not official available through the App Store Connect API using an API Key.
        # This is only works with Apple ID auth.
        #

        def get_resolution_center_threads(filter: {}, includes: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes)
          tunes_request_client.get("#{Version::V1}/resolutionCenterThreads", params)
        end

        def get_resolution_center_messages(thread_id:, filter: {}, includes: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes)
          tunes_request_client.get("#{Version::V1}/resolutionCenterThreads/#{thread_id}/resolutionCenterMessages", params)
        end

        def get_review_rejection(filter: {}, includes: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes)
          tunes_request_client.get("#{Version::V1}/reviewRejections", params)
        end

        #
        # webhooks
        #

        def get_webhooks(app_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/webhooks", params)
        end

        def post_webhook(app_id:, enabled:, event_types:, name:, secret:, url:)
          body = {
            data: {
              type: "webhooks",
              attributes: {
                enabled: enabled,
                eventTypes: event_types,
                name: name,
                secret: secret,
                url: url
              },
              relationships: {
                app: {
                  data: {
                    id: app_id,
                    type: "apps"
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/webhooks", body)
        end

        def delete_webhook(webhook_id:)
          tunes_request_client.delete("#{Version::V1}/webhooks/#{webhook_id}")
        end

        #
        # appClips
        #

        def get_app_clips(app_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/apps/#{app_id}/appClips", params)
        end

        #
        # appClipDefaultExperiences
        #

        def get_app_clip_default_experience(app_clip_default_experience_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appClipDefaultExperiences/#{app_clip_default_experience_id}", params)
        end

        def get_app_clip_default_experience_localizations(app_clip_default_experience_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appClipDefaultExperiences/#{app_clip_default_experience_id}/appClipDefaultExperienceLocalizations", params)
        end

        # https://developer.apple.com/documentation/appstoreconnectapi/create_a_default_app_clip_experience
        def post_app_clip_default_experience(app_clip_id: nil, app_store_version_id: nil, attributes:, template_default_experience_id: nil)
          body = {
            data: {
              type: "appClipDefaultExperiences",
              relationships: {
                appClip: {
                  data: {
                    type: 'appClips',
                    id: app_clip_id
                  }
                },
                releaseWithAppStoreVersion: {
                  data: {
                    type: "appStoreVersions",
                    id: app_store_version_id
                  }
                }
              }
            }
          }

          body[:data][:attributes] = attributes unless attributes.nil?

          unless template_default_experience_id.nil?
            body[:data][:relationships][:appClipDefaultExperienceTemplate] = {
              data: {
                id: template_default_experience_id,
                type: 'appClipDefaultExperiences'
              }
            }
          end

          tunes_request_client.post("#{Version::V1}/appClipDefaultExperiences", body)
        end

        # https://developer.apple.com/documentation/appstoreconnectapi/modify_a_default_app_clip_experience
        def patch_app_clip_default_experience(default_experience_id: nil, attributes: {})
          body = {
            data: {
              id: default_experience_id,
              type: "appClipDefaultExperiences",
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appClipDefaultExperiences/#{default_experience_id}", body)
        end

        #
        # appClipDefaultExperienceLocalizations
        #

        def get_app_clip_default_experience_header_image(app_clip_default_experience_localization_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appClipDefaultExperienceLocalizations/#{app_clip_default_experience_localization_id}/relationships/appClipHeaderImage", params)
        end

        # https://developer.apple.com/documentation/appstoreconnectapi/create_the_localized_metadata_for_a_default_app_clip_experience
        def post_app_clip_default_experience_localization(default_experience_id: nil, attributes: {})
          body = {
            data: {
              type: "appClipDefaultExperienceLocalizations",
              attributes: attributes,
              relationships: {
                appClipDefaultExperience: {
                  data: {
                    type: 'appClipDefaultExperiences',
                    id: default_experience_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appClipDefaultExperienceLocalizations", body)
        end

        # https://developer.apple.com/documentation/appstoreconnectapi/modify_the_localization_for_a_default_app_clip_experience
        def patch_app_clip_default_experience_localization(app_clip_default_experience_localization_id: nil, attributes: {})
          body = {
            data: {
              id: app_clip_default_experience_localization_id,
              type: "appClipDefaultExperienceLocalizations",
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appClipDefaultExperienceLocalizations/#{app_clip_default_experience_localization_id}", body)
        end

        #
        # appClipHeaderImages
        #

        # https://developer.apple.com/documentation/appstoreconnectapi/read_the_app_clip_card_image
        def get_app_clip_header_image(app_clip_header_image_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/appClipHeaderImages/#{app_clip_header_image_id}", params)
        end

        # https://developer.apple.com/documentation/appstoreconnectapi/create_an_app_clip_card_image_for_a_default_app_clip_experience
        def post_app_clip_header_image(app_clip_default_experience_localization_id: nil, attributes: {})
          body = {
            data: {
              type: "appClipHeaderImages",
              attributes: attributes,
              relationships: {
                appClipDefaultExperienceLocalization: {
                  data: {
                    type: 'appClipDefaultExperienceLocalizations',
                    id: app_clip_default_experience_localization_id
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/appClipHeaderImages", body)
        end

        # https://developer.apple.com/documentation/appstoreconnectapi/modify_an_app_clip_card_image
        def patch_app_clip_header_image(app_clip_header_image_id: nil, attributes: {})
          body = {
            data: {
              type: "appClipHeaderImages",
              id: app_clip_header_image_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/appClipHeaderImages/#{app_clip_header_image_id}", body)
        end

        # https://developer.apple.com/documentation/appstoreconnectapi/delete_a_default_app_clip_experience_image
        def delete_app_clip_header_image(app_clip_header_image_id: nil)
          tunes_request_client.delete("#{Version::V1}/appClipHeaderImages/#{app_clip_header_image_id}")
        end

        #
        # betaAppClipInvocations
        #

        def get_build_bundles_beta_app_clip_invocations(build_bundle_id:, filter: {}, includes: nil, limit: nil, sort: nil)
          params = tunes_request_client.build_params(filter: filter, includes: includes, limit: limit, sort: sort)
          tunes_request_client.get("#{Version::V1}/buildBundles/#{build_bundle_id}/betaAppClipInvocations", params)
        end

        # https://developer.apple.com/documentation/appstoreconnectapi/create_an_app_clip_invocation_for_testers_in_testflight
        def post_beta_app_clip_invocations(build_bundle_id:, attributes:, localized_titles:)
          included = []
          included_ids = []

          localized_titles.each do |localized_title|
            id = "${beta-app-clip-localized-invocation-#{localized_title[:locale]}}"
            included << {
              type: 'betaAppClipInvocationLocalizations',
              id: id,
              attributes: localized_title
            }
            included_ids << id
          end

          body = {
            data: {
              type: "betaAppClipInvocations",
              # required attribute: url
              attributes: attributes,
              relationships: {
                betaAppClipInvocationLocalizations: {
                  data: included_ids.map { |id|
                    {
                      type: 'betaAppClipInvocationLocalizations',
                      id: id
                    }
                  }
                },
                buildBundle: {
                  data: {
                    type: 'buildBundles',
                    id: build_bundle_id,
                  }
                }
              }
            },
            included: included
          }

          tunes_request_client.post("#{Version::V1}/betaAppClipInvocations", body)
        end

        def delete_beta_app_clip_invocation(beta_app_clip_invocation_id:)
          tunes_request_client.delete("#{Version::V1}/betaAppClipInvocations/#{beta_app_clip_invocation_id}")
        end

        #
        # betaAppClipInvocationLocalizations
        #

        # https://developer.apple.com/documentation/appstoreconnectapi/create_localized_metadata_for_a_beta_app_clip_invocation
        def post_beta_app_clip_invocation_localization(beta_app_clip_invocation_id:, attributes:)
          body = {
            data: {
              type: "betaAppClipInvocationLocalizations",
              # required attributes: locale, title
              attributes: attributes,
              relationships: {
                betaAppClipInvocation: {
                  data: {
                    type: 'betaAppClipInvocations',
                    id: beta_app_clip_invocation_id,
                  }
                }
              }
            }
          }

          tunes_request_client.post("#{Version::V1}/betaAppClipInvocationLocalizations", body)
        end

        # https://developer.apple.com/documentation/appstoreconnectapi/modify_localized_metadata_of_an_app_clip_invocation_for_testers
        def patch_beta_app_clip_invocation_localization(beta_app_clip_invocation_localization_id:, attributes:)
          body = {
            data: {
              type: "betaAppClipInvocationLocalizations",
              id: beta_app_clip_invocation_localization_id,
              attributes: attributes
            }
          }

          tunes_request_client.patch("#{Version::V1}/betaAppClipInvocationLocalizations/#{beta_app_clip_invocation_localization_id}", body)
        end
      end
    end
  end
end

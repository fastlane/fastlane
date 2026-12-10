require 'spaceship/connect_api/provisioning/client'

module Spaceship
  class ConnectAPI
    module Provisioning
      # Raised when a profile with 'Offline Support' is requested while authenticated
      # with an App Store Connect API key. Apple only exposes the isOfflineProfile
      # attribute on the Developer Portal endpoint used by Apple ID (web session) logins.
      class OfflineProfileNotSupportedError < StandardError; end

      module API
        module Version
          V1 = "v1"
        end

        def provisioning_request_client=(provisioning_request_client)
          @provisioning_request_client = provisioning_request_client
        end

        def provisioning_request_client
          return @provisioning_request_client if @provisioning_request_client
          raise TypeError, "You need to instantiate this module with provisioning_request_client"
        end

        #
        # bundleIds
        #

        def get_bundle_ids(filter: {}, includes: nil, fields: nil, limit: nil, sort: nil)
          params = provisioning_request_client.build_params(filter: filter, includes: includes, fields: fields, limit: limit, sort: sort)
          provisioning_request_client.get("#{Version::V1}/bundleIds", params)
        end

        def get_bundle_id(bundle_id_id: {}, includes: nil)
          params = provisioning_request_client.build_params(filter: nil, includes: includes, limit: nil, sort: nil)
          provisioning_request_client.get("#{Version::V1}/bundleIds/#{bundle_id_id}", params)
        end

        def post_bundle_id(name:, platform:, identifier:, seed_id:)
          attributes = {
            name: name,
            platform: platform,
            identifier: identifier,
            seedId: seed_id
          }

          body = {
            data: {
              attributes: attributes,
              type: "bundleIds"
            }
          }

          provisioning_request_client.post("#{Version::V1}/bundleIds", body)
        end

        #
        # bundleIdCapability
        #

        def get_bundle_id_capabilities(bundle_id_id:, includes: nil, limit: nil, sort: nil)
          params = provisioning_request_client.build_params(filter: nil, includes: includes, limit: limit, sort: sort)
          provisioning_request_client.get("#{Version::V1}/bundleIds/#{bundle_id_id}/bundleIdCapabilities", params)
        end

        def get_available_bundle_id_capabilities(bundle_id_id:)
          params = provisioning_request_client.build_params(filter: { bundleId: bundle_id_id })
          provisioning_request_client.get("#{Version::V1}/capabilities", params)
        end

        def post_bundle_id_capability(bundle_id_id:, capability_type:, settings: [])
          body = {
            data: {
              attributes: {
                capabilityType: capability_type,
                settings: settings
              },
              type: "bundleIdCapabilities",
              relationships: {
                bundleId: {
                  data: {
                    type: "bundleIds",
                    id: bundle_id_id
                  }
                }
              }
            }
          }
          provisioning_request_client.post("#{Version::V1}/bundleIdCapabilities", body)
        end

        # Modify a Capability Configuration — patches the bundleIdCapability resource
        # directly (attributes at the top level), not the bundleId it belongs to.
        #
        # `enabled` is accepted for API symmetry with the other capability methods, but
        # the bundleIdCapabilities resource has no `enabled` attribute — only already-enabled
        # capabilities are ever patched here (see BundleId#update_capability), so it's never
        # sent on the wire; Apple rejects it with "unknown attribute" when it is.
        def patch_bundle_id_capability_configuration(bundle_id_capability_id:, enabled: false, settings: [])
          body = {
            data: {
              type: "bundleIdCapabilities",
              id: bundle_id_capability_id,
              attributes: {
                settings: settings
              }
            }
          }
          provisioning_request_client.patch("#{Version::V1}/bundleIdCapabilities/#{bundle_id_capability_id}", body)
        end

        def patch_bundle_id_capability(bundle_id_id:, seed_id:, enabled: false, capability_type:, settings: [])
          body = {
            data: {
              type: "bundleIds",
              id: bundle_id_id,
              attributes: {
                permissions: {
                  edit: true,
                  delete: true
                },
                seedId: seed_id,
                teamId: provisioning_request_client.team_id
              },
              relationships: {
                bundleIdCapabilities: {
                  data: [
                    {
                      type: "bundleIdCapabilities",
                      attributes: {
                          enabled: enabled,
                          settings: settings
                      },
                      relationships: {
                        capability: {
                          data: {
                              type: "capabilities",
                              id: capability_type
                            }
                        }
                      }
                    }
                  ]
                }
              }
            }
          }

          provisioning_request_client.patch("#{Version::V1}/bundleIds/#{bundle_id_id}", body)
        end

        def delete_bundle_id_capability(bundle_id_capability_id:)
          provisioning_request_client.delete("#{Version::V1}/bundleIdCapabilities/#{bundle_id_capability_id}")
        end

        #
        # certificates
        #

        def get_certificates(profile_id: nil, filter: {}, includes: nil, fields: nil, limit: nil, sort: nil)
          params = provisioning_request_client.build_params(filter: filter, includes: includes, fields: fields, limit: limit, sort: sort)
          if profile_id.nil?
            provisioning_request_client.get("#{Version::V1}/certificates", params)
          else
            provisioning_request_client.get("#{Version::V1}/profiles/#{profile_id}/certificates", params)
          end
        end

        def get_certificate(certificate_id: nil, includes: nil)
          params = provisioning_request_client.build_params(filter: nil, includes: includes, limit: nil, sort: nil)
          provisioning_request_client.get("#{Version::V1}/certificates/#{certificate_id}", params)
        end

        def post_certificate(attributes: {}, relationships: nil)
          data = {
            attributes: attributes,
            type: "certificates"
          }
          data[:relationships] = relationships if relationships

          body = {
            data: data
          }

          provisioning_request_client.post("#{Version::V1}/certificates", body)
        end

        def delete_certificate(certificate_id: nil)
          raise "Certificate id is nil" if certificate_id.nil?

          provisioning_request_client.delete("#{Version::V1}/certificates/#{certificate_id}")
        end

        #
        # passTypeIds
        #

        def get_pass_type_ids(filter: {}, includes: nil, fields: nil, limit: nil, sort: nil)
          params = provisioning_request_client.build_params(filter: filter, includes: includes, fields: fields, limit: limit, sort: sort)
          provisioning_request_client.get("#{Version::V1}/passTypeIds", params)
        end

        def get_pass_type_id_certificates(pass_type_id_id:, filter: {}, includes: nil, fields: nil, limit: nil, sort: nil)
          params = provisioning_request_client.build_params(filter: filter, includes: includes, fields: fields, limit: limit, sort: sort)
          provisioning_request_client.get("#{Version::V1}/passTypeIds/#{pass_type_id_id}/certificates", params)
        end

        #
        # merchantIds
        #

        def get_merchant_ids(filter: {}, includes: nil, fields: nil, limit: nil, sort: nil)
          params = provisioning_request_client.build_params(filter: filter, includes: includes, fields: fields, limit: limit, sort: sort)
          provisioning_request_client.get("#{Version::V1}/merchantIds", params)
        end

        def get_merchant_id_certificates(merchant_id_id:, filter: {}, includes: nil, fields: nil, limit: nil, sort: nil)
          params = provisioning_request_client.build_params(filter: filter, includes: includes, fields: fields, limit: limit, sort: sort)
          provisioning_request_client.get("#{Version::V1}/merchantIds/#{merchant_id_id}/certificates", params)
        end

        #
        # devices
        #

        def get_devices(profile_id: nil, filter: {}, includes: nil, fields: nil, limit: nil, sort: nil)
          params = provisioning_request_client.build_params(filter: filter, includes: includes, fields: fields, limit: limit, sort: sort)
          if profile_id.nil?
            provisioning_request_client.get("#{Version::V1}/devices", params)
          else
            provisioning_request_client.get("#{Version::V1}/profiles/#{profile_id}/devices", params)
          end
        end

        def post_device(name: nil, platform: nil, udid: nil)
          attributes = {
            name: name,
            platform: platform,
            udid: udid
          }

          body = {
            data: {
              attributes: attributes,
              type: "devices"
            }
          }

          provisioning_request_client.post("#{Version::V1}/devices", body)
        end

        def patch_device(id: nil, status: nil, new_name: nil)
          raise "Device id is nil" if id.nil?

          attributes = {
            name: new_name,
            status: status
          }
          # An Apple ID session needs the team; with an API key, team_id would request the Apple ID session and fail
          attributes[:teamId] = provisioning_request_client.team_id if provisioning_request_client.web_session?

          body = {
            data: {
              attributes: attributes,
              id: id,
              type: "devices"
            }
          }

          provisioning_request_client.patch("#{Version::V1}/devices/#{id}", body)
        end

        #
        # profiles
        #

        def get_profiles(filter: {}, includes: nil, fields: nil, limit: nil, sort: nil)
          params = provisioning_request_client.build_params(filter: filter, includes: includes, fields: fields, limit: limit, sort: sort)
          provisioning_request_client.get("#{Version::V1}/profiles", params)
        end

        def post_profiles(bundle_id_id: nil, certificates: nil, devices: nil, attributes: {})
          if attributes[:isOfflineProfile] && !provisioning_request_client.web_session?
            raise OfflineProfileNotSupportedError, "Profiles with 'Offline Support' (isOfflineProfile) can only be created when logged in with an Apple ID; the App Store Connect API does not support this attribute"
          end

          body = {
            data: {
              attributes: attributes,
              type: "profiles",
              relationships: {
                bundleId: {
                  data: {
                    type: "bundleIds",
                    id: bundle_id_id
                  }
                },
                certificates: {
                  data: certificates.map do |certificate|
                    {
                      type: "certificates",
                      id: certificate
                    }
                  end
                },
                devices: {
                  data: (devices || []).map do |device|
                    {
                      type: "devices",
                      id: device
                    }
                  end
                }
              }
            }
          }

          provisioning_request_client.post("#{Version::V1}/profiles", body)
        end

        def get_profile_bundle_id(profile_id: nil)
          raise "Profile id is nil" if profile_id.nil?

          provisioning_request_client.get("#{Version::V1}/profiles/#{profile_id}/bundleId")
        end

        def delete_profile(profile_id: nil)
          raise "Profile id is nil" if profile_id.nil?

          provisioning_request_client.delete("#{Version::V1}/profiles/#{profile_id}")
        end
      end
    end
  end
end

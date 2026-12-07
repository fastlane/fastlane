# Checks outgoing JSON:API request attributes against Apple's own published schema for the
# App Store Connect API, instead of only against whatever the implementation under test sends.
#
# A WebMock `with(body: ...)` expectation proves the implementation and the spec agree with each
# other - it says nothing about whether api.appstoreconnect.apple.com would actually accept the
# request. `patch_bundle_id_capability_configuration` sent an `enabled` attribute Apple's
# `bundleIdCapabilities` resource does not define, and every spec covering it had been written to
# expect exactly that attribute, so the suite stayed green while every real call failed with
# "unknown attribute - 'enabled' is not an attribute on the resource 'bundleIdCapabilities'".
#
# This only covers the documented, API-key-authenticated endpoints under
# api.appstoreconnect.apple.com. The legacy developer.apple.com/services-account web-session
# endpoints (e.g. patch_bundle_id_capability) have no public schema to check against.
module ASCContractHelper
  CONTRACT_FIXTURE = File.join('spaceship', 'spec', 'connect_api', 'fixtures', 'provisioning', 'asc_openapi_capability_contract.json')

  class UnknownSchemaError < StandardError; end

  class << self
    # @param schema_name (String) e.g. "BundleIdCapabilityUpdateRequest" - must be a key under
    #   "schemas" in asc_openapi_capability_contract.json. Add it there (see that file's "refresh"
    #   entry) before referencing a new schema here.
    # @return (Array<String>) the attribute keys Apple's schema defines for `data.attributes`
    def allowed_attribute_keys(schema_name)
      schema = contract.fetch('schemas').fetch(schema_name) do
        raise UnknownSchemaError, "#{schema_name} is not in #{CONTRACT_FIXTURE} - add it via the file's documented refresh script"
      end
      schema.dig('properties', 'data', 'properties', 'attributes', 'properties')&.keys || []
    end

    private

    def contract
      @contract ||= JSON.parse(spaceship_fixture(CONTRACT_FIXTURE))
    end
  end
end

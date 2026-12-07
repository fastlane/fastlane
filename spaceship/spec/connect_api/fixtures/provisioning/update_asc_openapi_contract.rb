# Regenerates asc_openapi_capability_contract.json from Apple's officially published App Store
# Connect API OpenAPI specification, so the attribute allowlist ASCContractHelper checks specs
# against (spaceship/spec/connect_api/provisioning/asc_contract_helper.rb) stays current as Apple's
# schema changes.
#
# Run from the repo root:
#   ruby spaceship/spec/connect_api/fixtures/provisioning/update_asc_openapi_contract.rb
#
# Add a new schema to SCHEMA_NAMES below (the name after "#/components/schemas/" in Apple's spec,
# found in a path's requestBody.content['application/json'].schema.$ref) before referencing it from
# a spec via ASCContractHelper.allowed_attribute_keys.

require 'json'
require 'net/http'
require 'tmpdir'
require 'zip'

SPEC_URL = "https://developer.apple.com/sample-code/app-store-connect/app-store-connect-openapi-specification.zip"
SCHEMA_NAMES = ["BundleIdCapabilityCreateRequest", "BundleIdCapabilityUpdateRequest"].freeze
DEST = File.expand_path(File.join(__dir__, "asc_openapi_capability_contract.json"))

Dir.mktmpdir do |dir|
  zip_path = File.join(dir, "spec.zip")
  File.binwrite(zip_path, Net::HTTP.get(URI(SPEC_URL)))

  spec = Zip::File.open(zip_path) do |zip|
    entry = zip.glob("*.oas.json").first || raise("no *.oas.json entry found in #{SPEC_URL}")
    JSON.parse(entry.get_input_stream.read)
  end

  schemas = spec.fetch("components").fetch("schemas")
  missing = SCHEMA_NAMES.reject { |name| schemas.key?(name) }
  raise "Apple's spec no longer defines: #{missing.join(', ')} - update SCHEMA_NAMES and check callers of the removed schema" unless missing.empty?

  contract = {
    "_meta" => {
      "source" => SPEC_URL,
      "extracted" => Time.now.utc.strftime("%Y-%m-%d"),
      "purpose" => "Authoritative attribute allowlist for JSON:API request bodies sent to the documented, " \
        "API-key-authenticated App Store Connect API (api.appstoreconnect.apple.com). Used by " \
        "asc_contract_helper.rb so specs assert against Apple's real contract, not just against whatever " \
        "the implementation itself sends. Does NOT cover the legacy, undocumented " \
        "developer.apple.com/services-account web-session endpoints (e.g. patch_bundle_id_capability) " \
        "- Apple publishes no schema for those.",
      "refresh" => "ruby spaceship/spec/connect_api/fixtures/provisioning/update_asc_openapi_contract.rb",
    },
    "schemas" => SCHEMA_NAMES.to_h { |name| [name, schemas.fetch(name)] },
  }

  File.write(DEST, JSON.pretty_generate(contract) + "\n")
  puts("Wrote #{DEST}")
end

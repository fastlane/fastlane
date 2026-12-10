require 'base64'
require 'plist'
require 'fastlane-sirp'

# The login stubs in tunes/tunes_stubbing.rb match on an exact request body that
# embeds this SRP public ephemeral. SIRP generates a fresh random one per client,
# so it has to be stubbed for those bodies to match. Every spaceship spec needs
# it, not only the ones using the "common spaceship login" shared example: a spec
# that reaches a login without it computes a real value, matches no stub, and
# fails with WebMock::NetConnectNotAllowedError depending on what ran first.
SPACESHIP_AUTHENTICATION_DATA =
  '8f30ce83b660f03abb0f8570c235e0e1e1d3860a222304acf18e989bdc065dc922a141e6da4563f0' \
  '5586605b0e10535d875ca7e0fae7fe100cfe533374f29aaa803cdfb2c6194f458485e87f76988f6' \
  'cddaa1829309438e1aa9ab652b17cfc081fff40356cb3af35c621e9f37ba6e2a03e6abac5a6bfe' \
  '18ddb489412b7c56355292e6c355f8859270d04063b843d23c1ef7503c3c5dd2c56740101a3ef5' \
  'bfec6bff1e6dc55e3f70840a83a95d7b3d20ab350d0472809ce87a4e3c29ed9685eb7721dc87ba' \
  'bfadbd9e65e75d5df55547bcff98711ddeae7b8e1e6dbf529e96f7caa4b830b43575cddc52cebc' \
  '39f9522f85cbf33ac35ee59f66f48109c12fbb78d'

# Every spaceship example registers the stubs again, about 110 fixture reads: read each file once per process.
# The copy shares the cached buffer until modified, e.g. by PlistMiddleware's force_encoding.
SPACESHIP_FIXTURES = {}
def spaceship_fixture(path, binary: false)
  SPACESHIP_FIXTURES[[path, binary]] ||= (binary ? File.binread(path) : File.read(path)).freeze
  SPACESHIP_FIXTURES[[path, binary]].dup
end

require_relative 'client_stubbing'
require_relative 'connect_api/provisioning/provisioning_stubbing'
require_relative 'connect_api/testflight/testflight_stubbing'
require_relative 'connect_api/tunes/tunes_stubbing'
require_relative 'connect_api/users/users_stubbing'
require_relative 'portal/portal_stubbing'
require_relative 'tunes/tunes_stubbing'
require_relative 'du/du_stubbing'
# Ensure that no ENV vars which interfere with testing are set
#
set_auth_vars = [
  'FASTLANE_SESSION',
  'FASTLANE_APPLE_APPLICATION_SPECIFIC_PASSWORD',
  'FASTLANE_PASSWORD'
].select { |var| ENV.key?(var) }

if set_auth_vars.any?
  abort("[!] Please `unset` the following ENV vars which interfere with spaceship testing: #{set_auth_vars.join(', ')}".red)
end

# Client#itc_service_key caches the key at a fixed path in /tmp, reading it with
# File.exist? followed by File.read. These examples used to delete that file
# before and after every one of them, which isolates them from each other in one
# process and cannot work in several: one worker removes the file between
# another's exist? and read, and the loser raises AppleTimeoutError from inside
# itc_service_key.
#
# The deletion is gone. The examples that depended on it, in
# spaceship/spec/tunes/tunes_client_spec.rb, stub the key instead, so nothing
# here needs the file to be in any particular state. See fastlane#30184.

def clear_spaceship_model_clients(klass)
  klass.instance_variable_set(:@client, nil)
  klass.subclasses.each { |subclass| clear_spaceship_model_clients(subclass) }
end

def before_each_spaceship
  # Spaceship::Base subclasses each hold their own @client, stamped on by
  # set_client and preferred over Spaceship::Portal.client. Class level ivars are
  # not inherited, so a client cached on Spaceship::Certificate by one example
  # keeps answering for later ones even after they log in again. Clear the tree
  # so each example uses the client its own login produced.
  clear_spaceship_model_clients(Spaceship::Base)
  ENV["DELIVER_USER"] = "spaceship@krausefx.com"
  ENV["DELIVER_PASSWORD"] = "so_secret"
  ENV['SPACESHIP_AVOID_XCODE_API'] = 'true'

  ENV.delete("FASTLANE_USER")

  $spaceship_default_stubs_active = true
end

# The stubs every spaceship example gets, matched after the example's own
def register_spaceship_default_stubs
  TunesStubbing.itc_stub_login
  PortalStubbing.adp_stub_login

  PortalStubbing.adp_stub_app_groups
  PortalStubbing.adp_stub_apps

  PortalStubbing.adp_stub_provisioning
  PortalStubbing.adp_stub_certificates
  PortalStubbing.adp_stub_devices
  PortalStubbing.adp_stub_persons
  PortalStubbing.adp_stub_website_pushes
  PortalStubbing.adp_stub_passbooks
  TunesStubbing.itc_stub_applications
  TunesStubbing.itc_stub_app_versions
  TunesStubbing.itc_stub_app_version_ref
  TunesStubbing.itc_stub_sandbox_testers
  TunesStubbing.itc_stub_create_sandbox_tester
  TunesStubbing.itc_stub_delete_sandbox_tester
  TunesStubbing.itc_stub_candidate_builds
  TunesStubbing.itc_stub_pricing_tiers
  TunesStubbing.itc_stub_release_to_store
  TunesStubbing.itc_stub_release_to_all_users
  TunesStubbing.itc_stub_promocodes
  TunesStubbing.itc_stub_generate_promocodes
  TunesStubbing.itc_stub_promocodes_history
  TunesStubbing.itc_stub_supported_countries

  ConnectAPIStubbing::Provisioning.stub_available_bundle_id_capabilities
  ConnectAPIStubbing::Provisioning.stub_bundle_ids
  ConnectAPIStubbing::Provisioning.stub_bundle_id
  ConnectAPIStubbing::Provisioning.stub_get_bundle_id_capabilities
  ConnectAPIStubbing::Provisioning.stub_post_bundle_id_capability
  ConnectAPIStubbing::Provisioning.stub_patch_bundle_id_capability_configuration
  ConnectAPIStubbing::Provisioning.stub_patch_bundle_id_capability
  ConnectAPIStubbing::Provisioning.stub_certificates
  ConnectAPIStubbing::Provisioning.stub_devices
  ConnectAPIStubbing::Provisioning.stub_profiles
  ConnectAPIStubbing::Provisioning.stub_pass_type_ids
  ConnectAPIStubbing::Provisioning.stub_merchant_ids

  ConnectAPIStubbing::TestFlight.stub_apps
  ConnectAPIStubbing::TestFlight.stub_beta_app_localizations
  ConnectAPIStubbing::TestFlight.stub_beta_app_review_details
  ConnectAPIStubbing::TestFlight.stub_beta_app_review_submissions
  ConnectAPIStubbing::TestFlight.stub_beta_build_localizations
  ConnectAPIStubbing::TestFlight.stub_beta_build_metrics
  ConnectAPIStubbing::TestFlight.stub_beta_feedbacks
  ConnectAPIStubbing::TestFlight.stub_beta_groups
  ConnectAPIStubbing::TestFlight.stub_beta_testers
  ConnectAPIStubbing::TestFlight.stub_beta_tester_metrics
  ConnectAPIStubbing::TestFlight.stub_build_beta_details
  ConnectAPIStubbing::TestFlight.stub_build_bundles
  ConnectAPIStubbing::TestFlight.stub_build_deliveries
  ConnectAPIStubbing::TestFlight.stub_build_uploads
  ConnectAPIStubbing::TestFlight.stub_builds
  ConnectAPIStubbing::TestFlight.stub_pre_release_versions

  ConnectAPIStubbing::Tunes.stub_app_store_version_release_request
  ConnectAPIStubbing::Tunes.stub_webhooks

  ConnectAPIStubbing::Users.stub_users
end

# Built once per process rather than registered for every example: about 140
# stubs, which cost more than most spaceship examples themselves.
def spaceship_default_stubs
  @spaceship_default_stubs ||= begin
    registry = WebMock::StubRegistry.instance
    example_stubs = registry.request_stubs
    registry.request_stubs = []
    register_spaceship_default_stubs
    registry.request_stubs
  ensure
    registry.request_stubs = example_stubs
  end
end

WebMock.globally_stub_request(:after_local_stubs) do |request|
  next unless $spaceship_default_stubs_active
  stub = spaceship_default_stubs.find { |default_stub| default_stub.request_pattern.matches?(request) }
  next unless stub
  response = stub.response.dup.evaluate(request)
  { status: response.status, headers: response.headers, body: response.body }
end

def after_each_spaceship
  $spaceship_default_stubs_active = false
end

RSpec.configure do |config|
  config.before(:each) do |current_test|
    next unless current_test.id.start_with?("./spaceship/")

    allow_any_instance_of(SIRP::Client).to receive(:start_authentication).and_return(SPACESHIP_AUTHENTICATION_DATA)
    allow_any_instance_of(SIRP::Client).to receive(:process_challenge).and_return("1234")

    # The API key is read from the sign out redirect now, see fastlane#30199.
    # Stubbed for every spaceship example rather than only the ones that log in:
    # the key is fetched from whichever request first needs it, and the local
    # cache means an unstubbed one passes on a machine that has run the suite
    # before and fails on a clean checkout.
    stub_request(:head, "https://appstoreconnect.apple.com/logout")
      .to_return(status: 302, headers: { "Location" => "https://idmsa.apple.com/appleauth/signout?widgetKey=e0abc&asop=destroy-session&asoc=/&rv=3" })

    # The key cache defaults to ~/.fastlane, shared by every run and worker: keep it per process, and empty
    key_cache = File.join(FASTLANE_SPEC_SCRATCH, "spaceship_itc_service_key.txt")
    File.delete(key_cache) if File.exist?(key_cache)
    allow_any_instance_of(Spaceship::Client).to receive(:itc_service_key_path).and_return(key_cache)
  end

  def mock_client_response(method_name, with: anything)
    mock_method = allow(mock_client).to receive(method_name)
    mock_method = mock_method.with(with)
    if block_given?
      mock_method.and_return(JSON.parse(yield.to_json))
    else
      mock_method
    end
  end
end

RSpec.shared_examples("common spaceship login") do |skip_tunes_login|
  let(:authentication_data) {
    '8f30ce83b660f03abb0f8570c235e0e1e1d3860a222304acf18e989bdc065dc922a141e6da4563f0' \
      '5586605b0e10535d875ca7e0fae7fe100cfe533374f29aaa803cdfb2c6194f458485e87f76988f6' \
      'cddaa1829309438e1aa9ab652b17cfc081fff40356cb3af35c621e9f37ba6e2a03e6abac5a6bfe' \
      '18ddb489412b7c56355292e6c355f8859270d04063b843d23c1ef7503c3c5dd2c56740101a3ef5' \
      'bfec6bff1e6dc55e3f70840a83a95d7b3d20ab350d0472809ce87a4e3c29ed9685eb7721dc87ba' \
      'bfadbd9e65e75d5df55547bcff98711ddeae7b8e1e6dbf529e96f7caa4b830b43575cddc52cebc' \
      '39f9522f85cbf33ac35ee59f66f48109c12fbb78d'
  }
  let(:username) { 'spaceship@krausefx.com' }
  let(:password) { 'so_secret' }

  before {
    unless skip_tunes_login
      Spaceship::Tunes.login

      # Spaceship::ConnectAPI.client returns a globally held @client when one has
      # been set, so a client built in an earlier example decides what this one
      # talks to. Clear it, and log into the portal as well: the implicit client
      # built in its place only wires up provisioning_request_client when a
      # cookie, a token or a portal client is present.
      Spaceship::ConnectAPI.client = nil
      Spaceship::Portal.login
    end
  }
end

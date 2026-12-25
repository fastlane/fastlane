require 'tmpdir'
require 'deliver/runner'

class MockSession
  def teams
    [
      { 'contentProvider' => { 'contentProviderId' => 'abc', 'name' => 'A B C' } },
      { 'contentProvider' => { 'contentProviderId' => 'def', 'name' => 'D E F' } }
    ]
  end

  def team_id
    'abc'
  end

  def csrf_tokens
    nil
  end
end

class MockTransporter
  def provider_ids
    {
      'A B C' => 'abc',
      'D E F' => 'somelegacything'
    }
  end
end

describe Deliver::Runner do
  let(:runner) do
    allow(Spaceship::ConnectAPI).to receive(:login).and_return(true)
    allow(Spaceship::ConnectAPI).to receive(:select_team).and_return(true)
    mock_session = MockSession.new
    allow(Spaceship::Tunes).to receive(:client).and_return(mock_session)
    allow(Spaceship::ConnectAPI).to receive_message_chain('client.tunes_client').and_return(mock_session)
    allow_any_instance_of(Deliver::DetectValues).to receive(:run!) { |opt| opt }
    Deliver::Runner.new(options)
  end

  let(:options) do
    # A typical options hash expected from Deliver::DetectValues
    {
      username: 'bill@acme.com',
      ipa: 'ACME.ipa',
      app_identifier: 'com.acme.acme',
      app_version: '1.0.7',
      platform: 'ios'
    }
  end

  let(:fake_team_api_key_json_path) { File.absolute_path("./spaceship/spec/connect_api/fixtures/asc_key.json") }
  let(:fake_individual_api_key_json_path) { File.absolute_path("./spaceship/spec/connect_api/fixtures/asc_individual_key.json") }

  before do
    allow(Deliver).to receive(:cache).and_return({
      app: double('app', { id: 'YI8C2AS' })
    })
  end

  describe :run do
    context 'with creative assets configured' do
      before do
        entry = {
          locale: 'en-US',
          path: './fastlane/spec/fixtures/screenshots/screenshot1.png',
          placement_type: 'PRODUCT_PAGE_HEADER_ASSET',
          placement_group: 'header-group'
        }
        runner.options = FastlaneCore::Configuration.create(
          Deliver::Options.available_options, creative_assets: [entry], app_version: '1.0.7', reject_if_possible: true
        )
        expect(runner).not_to receive(:verify_version)
        expect(runner).not_to receive(:reject_version_if_possible)
        expect(runner).not_to receive(:upload_metadata)
      end

      it 'stops before writes when edit_live is enabled in the environment' do
        FastlaneSpec::Env.with_env_values('DELIVER_EDIT_LIVE' => 'true') do
          expect { runner.run }.to raise_error(FastlaneCore::Interface::FastlaneError, /creative_assets.*editable version/)
        end
      end

      it 'stops before writes when use_live_version is enabled in the Deliverfile' do
        runner.options.config_file_options = { use_live_version: true }
        expect { runner.run }.to raise_error(FastlaneCore::Interface::FastlaneError, /creative_assets.*editable version/)
      end
    end

    context 'with localized creative images on disk' do
      around do |example|
        Dir.mktmpdir do |root|
          @root = root
          %w[en-US/creative_assets/header.png ja/creative_assets/search_results.JPEG
             en-US/creative_assets/unused.png default/creative_assets/header.png].each do |file|
            path = File.join(root, file)
            FileUtils.mkdir_p(File.dirname(path))
            File.write(path, 'image')
          end
          example.run
        end
      end

      def run_with_images(**values)
        runner.options = FastlaneCore::Configuration.create(
          Deliver::Options.available_options, { metadata_path: @root, skip_binary_upload: true }.merge(values)
        )
        allow(runner).to receive(:precheck_app)
        runner.run
      end

      it 'uses the default creative profile for recognized images in locale directories' do
        expect(runner).to receive(:upload_metadata) do
          expect(runner.options[:creative_assets]).to contain_exactly(
            { locale: 'en-US', path: File.join(@root, 'en-US/creative_assets/header.png'), placement_type: 'PRODUCT_PAGE_HEADER_ASSET', placement_group: 'DEFAULT_PROFILE' },
            { locale: 'ja', path: File.join(@root, 'ja/creative_assets/search_results.JPEG'), placement_type: 'APP_STORE_SEARCH_RESULTS_ASSET', placement_group: 'DEFAULT_PROFILE' }
          )
        end
        run_with_images(discover_creative_assets: true)
      end

      it 'keeps discovery opt-in' do
        expect(Deliver::Loader).not_to receive(:load_creative_assets)
        expect(runner).to receive(:upload_metadata) { expect(runner.options[:creative_assets]).to be_nil }
        run_with_images
      end

      it 'uses an explicit empty list to skip all discovered files' do
        expect(Deliver::Loader).not_to receive(:load_creative_assets)
        expect(runner).to receive(:upload_metadata) { expect(runner.options[:creative_assets]).to eq([]) }
        run_with_images(discover_creative_assets: true, creative_assets: [])
      end

      it 'skips discovery for custom product pages even when enabled' do
        expect(Deliver::Loader).not_to receive(:load_creative_assets)
        expect(runner).to receive(:upload_custom_product_page_screenshots) { expect(runner.options[:creative_assets]).to be_nil }
        expect(runner).not_to receive(:upload_metadata)

        run_with_images(discover_creative_assets: true, custom_product_page_id: 'cpp-123')
      end

      it 'rejects ambiguous filenames before writing' do
        File.write(File.join(@root, 'en-US/creative_assets/header.jpg'), 'another image')
        expect(runner).not_to receive(:upload_metadata)
        expect { run_with_images(discover_creative_assets: true) }.to raise_error(/Duplicate creative asset target: en-US/)
      end

      it 'applies the live-version guard to discovered images before writes' do
        expect(runner).not_to receive(:upload_metadata)
        expect { run_with_images(discover_creative_assets: true, use_live_version: true) }.to raise_error(/creative_assets.*editable version/)
      end
    end

    it 'allows live metadata updates without creative assets' do
      options[:edit_live] = true
      expect(runner).to receive(:verify_version)
      expect(runner).to receive(:upload_metadata)
      allow(runner).to receive(:upload_binary)
      allow(runner).to receive(:precheck_app).and_return(true)

      expect { runner.run }.not_to raise_error
    end

    context 'with reset_ratings' do
      before do
        options[:reset_ratings] = true
        allow(runner).to receive(:verify_version)
        allow(runner).to receive(:upload_binary)
        allow(runner).to receive(:precheck_app).and_return(true)
      end

      it 'stops before any upload with an App Store Connect API key' do
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(double('token'))
        expect(runner).not_to receive(:upload_metadata)

        expect { runner.run }.to raise_error(FastlaneCore::Interface::FastlaneError, %r{reset_ratings' needs a username/password login session})
      end

      it 'goes on with an API key when metadata is skipped, as ratings are not reset then' do
        options[:skip_metadata] = true
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(double('token'))
        expect(runner).to receive(:upload_metadata)

        expect { runner.run }.not_to raise_error
      end

      it 'goes on with an Apple ID login' do
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
        expect(runner).to receive(:upload_metadata)

        expect { runner.run }.not_to raise_error
      end
    end

    it 'keeps verify_only limited to binary validation' do
      options.merge!(verify_only: true, edit_live: true, discover_creative_assets: true, creative_assets: [{ locale: 'en-US' }])
      expect(runner).to receive(:verify_binary)
      expect(runner).not_to receive(:upload_metadata)

      runner.run
    end
  end

  describe :upload_binary do
    let(:transporter) { MockTransporter.new }
    before do
      allow(FastlaneCore::ItunesTransporter).to receive(:new).and_return(transporter)
    end

    describe 'with an IPA file for iOS' do
      it 'uploads the IPA for the iOS platform' do
        expect_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate)
          .with(app_id: 'YI8C2AS', ipa_path: 'ACME.ipa', package_path: Dir.tmpdir, platform: 'ios')
          .and_return('path')
        expect(transporter).to receive(:upload).with(package_path: 'path', asset_path: 'ACME.ipa', platform: 'ios').and_return(true)
        runner.upload_binary
      end
    end

    describe 'with an IPA file for tvOS' do
      before do
        options[:platform] = 'appletvos'
      end

      it 'uploads the IPA for the tvOS platform' do
        expect_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate)
          .with(app_id: 'YI8C2AS', ipa_path: 'ACME.ipa', package_path: Dir.tmpdir, platform: 'appletvos')
          .and_return('path')
        expect(transporter).to receive(:upload).with(package_path: 'path', asset_path: 'ACME.ipa', platform: 'appletvos').and_return(true)
        runner.upload_binary
      end
    end

    describe 'with an IPA file for visionOS' do
      before do
        options[:platform] = 'xros'
      end

      it 'uploads the IPA for the visionOS platform' do
        expect_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate)
          .with(app_id: 'YI8C2AS', ipa_path: 'ACME.ipa', package_path: Dir.tmpdir, platform: 'xros')
          .and_return('path')
        expect(transporter).to receive(:upload).with(package_path: 'path', asset_path: 'ACME.ipa', platform: 'xros').and_return(true)
        runner.upload_binary
      end
    end

    describe 'with a PKG file for macOS' do
      before do
        options[:platform] = 'osx'
        options[:pkg] = 'ACME.pkg'
        options[:ipa] = nil
      end

      it 'uploads the PKG for the macOS platform' do
        expect_any_instance_of(FastlaneCore::PkgUploadPackageBuilder).to receive(:generate)
          .with(app_id: 'YI8C2AS', pkg_path: 'ACME.pkg', package_path: Dir.tmpdir, platform: 'osx')
          .and_return('path')
        expect(transporter).to receive(:upload).with(package_path: 'path', asset_path: 'ACME.pkg', platform: 'osx').and_return(true)
        runner.upload_binary
      end
    end

    describe 'with Team API Key' do
      before do
        options[:api_key] = JSON.load_file(fake_team_api_key_json_path, symbolize_names: true)
      end

      it 'initializes transporter with API key' do
        token = instance_double(Spaceship::ConnectAPI::Token, {
          text: 'API_TOKEN',
          expired?: false
        })
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(token)
        allow(Spaceship::ConnectAPI).to receive(:token=)
        expect_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate).and_return('path')
        expect(FastlaneCore::ItunesTransporter).to receive(:new)
          .with(
            nil,
            nil,
            false,
            nil,
            'API_TOKEN',
            {
              altool_compatible_command: true,
              api_key: options[:api_key],
              provider_public_id: nil
            }
          )
          .and_return(transporter)
        expect(transporter).to receive(:upload).with(package_path: 'path', asset_path: 'ACME.ipa', platform: 'ios').and_return(true)
        runner.upload_binary
      end
    end

    describe 'with Individual API Key' do
      before do
        options[:api_key] = JSON.load_file(fake_individual_api_key_json_path, symbolize_names: true)
      end

      it 'initializes transporter with API key' do
        token = instance_double(Spaceship::ConnectAPI::Token, {
          text: 'API_TOKEN',
          expired?: false
        })
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(token)
        allow(Spaceship::ConnectAPI).to receive(:token=)
        expect_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate).and_return('path')
        expect(FastlaneCore::ItunesTransporter).to receive(:new)
          .with(
            nil,
            nil,
            false,
            nil,
            'API_TOKEN',
            {
              altool_compatible_command: true,
              api_key: options[:api_key],
              provider_public_id: nil
            }
          )
          .and_return(transporter)
        expect(transporter).to receive(:upload).and_return(true)
        runner.upload_binary
      end
    end
  end

  describe :verify_binary do
    let(:transporter) { MockTransporter.new }
    before do
      allow(FastlaneCore::ItunesTransporter).to receive(:new).and_return(transporter)
    end

    describe 'with an IPA file for iOS' do
      it 'verifies the IPA for the iOS platform' do
        expect_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate)
          .with(app_id: 'YI8C2AS', ipa_path: 'ACME.ipa', package_path: Dir.tmpdir, platform: 'ios')
          .and_return('path')
        expect(transporter).to receive(:verify).with(asset_path: "ACME.ipa", package_path: 'path', platform: "ios").and_return(true)
        runner.verify_binary
      end
    end

    describe 'with an IPA file for tvOS' do
      before do
        options[:platform] = 'appletvos'
      end

      it 'verifies the IPA for the tvOS platform' do
        expect_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate)
          .with(app_id: 'YI8C2AS', ipa_path: 'ACME.ipa', package_path: Dir.tmpdir, platform: 'appletvos')
          .and_return('path')
        expect(transporter).to receive(:verify).with(asset_path: "ACME.ipa", package_path: 'path', platform: "appletvos").and_return(true)
        runner.verify_binary
      end
    end

    describe 'with an IPA file for visionOS' do
      before do
        options[:platform] = 'xros'
      end

      it 'verifies the IPA for the visionOS platform' do
        expect_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate)
          .with(app_id: 'YI8C2AS', ipa_path: 'ACME.ipa', package_path: Dir.tmpdir, platform: 'xros')
          .and_return('path')
        expect(transporter).to receive(:verify).with(asset_path: "ACME.ipa", package_path: 'path', platform: "xros").and_return(true)
        runner.verify_binary
      end
    end

    describe 'with a PKG file for macOS' do
      before do
        options[:platform] = 'osx'
        options[:pkg] = 'ACME.pkg'
        options[:ipa] = nil
      end

      it 'verifies the PKG for the macOS platform' do
        expect_any_instance_of(FastlaneCore::PkgUploadPackageBuilder).to receive(:generate)
          .with(app_id: 'YI8C2AS', pkg_path: 'ACME.pkg', package_path: Dir.tmpdir, platform: 'osx')
          .and_return('path')
        expect(transporter).to receive(:verify).with(asset_path: "ACME.pkg", package_path: 'path', platform: "osx").and_return(true)
        runner.verify_binary
      end
    end

    describe 'with Team API Key' do
      before do
        options[:api_key] = JSON.load_file(fake_team_api_key_json_path, symbolize_names: true)
      end

      it 'initializes transporter with API Key' do
        token = instance_double(Spaceship::ConnectAPI::Token, {
          text: 'API_TOKEN',
          expired?: false
        })
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(token)
        allow(Spaceship::ConnectAPI).to receive(:token=)
        allow_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate).and_return('path')
        expect(FastlaneCore::ItunesTransporter).to receive(:new)
          .with(
            nil,
            nil,
            false,
            nil,
            'API_TOKEN',
            {
              altool_compatible_command: true,
              api_key: options[:api_key],
              provider_public_id: nil
            }
          )
          .and_return(transporter)
        expect(transporter).to receive(:verify).and_return(true)
        runner.verify_binary
      end
    end

    describe 'with Individual API Key' do
      before do
        options[:api_key] = JSON.load_file(fake_individual_api_key_json_path, symbolize_names: true)
      end

      it 'initializes transporter with API key' do
        token = instance_double(Spaceship::ConnectAPI::Token, {
          text: 'API_TOKEN',
          expired?: false
        })
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(token)
        allow(Spaceship::ConnectAPI).to receive(:token=)
        allow_any_instance_of(FastlaneCore::IpaUploadPackageBuilder).to receive(:generate).and_return('path')
        expect(FastlaneCore::ItunesTransporter).to receive(:new)
          .with(
            nil,
            nil,
            false,
            nil,
            'API_TOKEN',
            {
              altool_compatible_command: true,
              api_key: options[:api_key],
              provider_public_id: nil
            }
          )
          .and_return(transporter)
        expect(transporter).to receive(:verify).and_return(true)
        runner.verify_binary
      end
    end
  end

  describe 'pricing preflight' do
    around do |example|
      FastlaneSpec::Env.with_env_values(
        'DELIVER_PRICE_TIER' => nil,
        'DELIVER_PRICE_POINT_ID' => nil,
        'DELIVER_PRICE_BASE_TERRITORY' => nil,
        'DELIVER_PRICE' => nil
      ) { example.run }
    end

    def expect_no_uploads
      expect(runner).not_to receive(:verify_version)
      expect(runner).not_to receive(:reject_version_if_possible)
      expect(runner).not_to receive(:upload_metadata)
      expect(runner).not_to receive(:upload_binary)
      expect(runner).not_to receive(:submit_for_review)
    end

    it 'rejects an unmatched customer price before creating or rejecting a version' do
      app = Spaceship::ConnectAPI::App.new('app-id', {})
      allow(Deliver).to receive(:cache).and_return(app: app)
      allow(app).to receive(:fetch_app_price_schedule).and_return(nil)
      allow(app).to receive(:get_app_price_points).with(filter: { territory: 'USA' }).and_return([])
      options.merge!(price: '1.23', reject_if_possible: true)
      expect_no_uploads
      expect { runner.run }.to raise_error(FastlaneCore::Interface::FastlaneError, /No matching price point/)
    end

    it 'rejects a decimal price from the environment and a point ID from the Deliverfile' do
      FastlaneSpec::Env.with_env_values('DELIVER_PRICE' => '0.99') do
        config = FastlaneCore::Configuration.create(Deliver::Options.available_options, {})
        config.config_file_options = { price_point_id: 'paid-point' }
        runner.options = config
        expect_no_uploads
        expect { runner.run }.to raise_error(FastlaneCore::Interface::FastlaneError, /price and price_point_id/)
      end
    end

    it 'does not validate unused pricing options when only verifying a binary' do
      options.merge!(verify_only: true, price: '0.99', price_tier: 0)
      expect_no_uploads
      expect(runner).to receive(:verify_binary)
      runner.run
    end
  end

  describe 'initial availability' do
    before do
      options.merge!(initial_availability_territories: ['USA'], app_version: nil,
                     skip_binary_upload: true, submit_for_review: true)
    end

    it 'applies availability after metadata and before submitting' do
      availability = instance_double(Deliver::UploadAppAvailability)
      apply = double('apply availability')
      expect(Deliver::UploadAppAvailability).to receive(:new).and_return(availability)
      expect(availability).to receive(:prepare).with(options).ordered.and_return(apply)
      expect(runner).to receive(:upload_metadata).with(nil).ordered
      expect(apply).to receive(:call).ordered
      expect(runner).to receive(:precheck_app).ordered.and_return(true)
      expect(runner).to receive(:submit_for_review).ordered
      runner.run
    end

    it 'does not submit if availability cannot be applied' do
      availability = instance_double(Deliver::UploadAppAvailability)
      allow(Deliver::UploadAppAvailability).to receive(:new).and_return(availability)
      allow(availability).to receive(:prepare).and_return(-> { raise Spaceship::UnexpectedResponse, 'Availability error' })
      allow(runner).to receive(:upload_metadata)
      expect(runner).not_to receive(:submit_for_review)
      expect { runner.run }.to raise_error(Spaceship::UnexpectedResponse, 'Availability error')
    end
  end

  describe :precheck_app do
    let(:precheck_runner) { instance_double(Precheck::Runner) }

    before do
      allow(runner).to receive(:upload_metadata)
      runner.options[:app_version] = nil
      runner.options[:skip_app_version_update] = true
      runner.options[:skip_binary_upload] = true
      runner.options[:run_precheck_before_submit] = true
      runner.options[:submit_for_review] = true
      allow(Precheck::Runner).to receive(:new).and_return(precheck_runner)
    end

    it 'does not submit for review when precheck reports a blocking violation' do
      expect(precheck_runner).to receive(:run).and_raise(
        Precheck::Runner::BlockingViolationError.new,
        'blocking precheck violations'
      )

      expect(runner).not_to receive(:submit_for_review)
      expect(UI).to receive(:error).with('blocking precheck violations')

      runner.run
    end

    it 're-raises other FastlaneErrors so the top-level runner can display them' do
      expect(precheck_runner).to receive(:run).and_raise(
        FastlaneCore::Interface::FastlaneError.new,
        'precheck could not run'
      )

      expect(runner).not_to receive(:submit_for_review)
      expect { runner.run }.to raise_error(
        FastlaneCore::Interface::FastlaneError,
        'precheck could not run'
      )
    end

    it 'names the error when precheck fails to finish' do
      expect(precheck_runner).to receive(:run).and_raise(Spaceship::UnexpectedResponse, 'could not read in-app purchases')
      allow(runner).to receive(:submit_for_review)

      expect(UI).to receive(:error).with(/Spaceship::UnexpectedResponse: could not read in-app purchases/)

      runner.run
    end
  end

  describe :upload_metadata do
    let(:fake_upload_metadata) { instance_double(Deliver::UploadMetadata, load_from_filesystem: nil, assign_defaults: nil, upload: nil) }
    let(:fake_upload_screenshots) { instance_double(Deliver::UploadScreenshots, collect_screenshots: [], upload: nil) }
    let(:fake_html_generator) { instance_double(Deliver::HtmlGenerator, run: nil) }

    before do
      allow(Deliver::UploadMetadata).to receive(:new).and_return(fake_upload_metadata)
      allow(Deliver::UploadScreenshots).to receive(:new).and_return(fake_upload_screenshots)
      allow(Deliver::HtmlGenerator).to receive(:new).and_return(fake_html_generator)
    end

    it 'uploads configured creative assets after metadata and screenshots' do
      options[:creative_assets] = [{ locale: 'en-US' }]
      uploader = instance_double(Deliver::UploadCreativeAssets)
      expect(Deliver::UploadCreativeAssets).to receive(:new).and_return(uploader)
      expect(uploader).to receive(:check).with(options).ordered
      expect(fake_upload_metadata).to receive(:upload).ordered
      expect(fake_upload_screenshots).to receive(:upload).ordered
      expect(uploader).to receive(:upload).with(options).ordered
      runner.upload_metadata
    end

    it 'stops before the HTML report and uploads when a creative asset target is already occupied' do
      type = 'PRODUCT_PAGE_HEADER_ASSET'
      group = 'header-group'
      entry = { locale: 'en-US', path: './fastlane/spec/fixtures/screenshots/screenshot1.png', placement_type: type, placement_group: group }
      options[:creative_assets] = [entry]
      localization = double('localization', id: 'loc-id', locale: 'en-US')
      version = double('version', app_version_state: 'PREPARE_FOR_SUBMISSION', get_app_store_version_localizations: [localization])
      allow(Deliver.cache[:app]).to receive(:get_edit_app_store_version).and_return(version)
      reference = double('reference',
                         features: [{ 'featureId' => 'APP_STORE_VERSIONS', 'placementPolicies' => [
                           { 'placementType' => type, 'groupLimits' => [{ 'groupIds' => [group], 'maxCount' => 1 }] }
                         ] }],
                         placement_types: [{ 'placementTypeId' => type, 'acceptsAssetCategories' => ['CREATIVE_ASSETS'],
                                             'specMappings' => [{ 'placementGroupId' => group, 'specs' => ['header-spec'] }] }])
      allow(Spaceship::ConnectAPI::AppAssetLibraryRefDatum).to receive(:all).and_return([reference])
      placement = double('placement', placement_type: type, placement_group: group)
      allow(Spaceship::ConnectAPI::AppAssetLibraryPlacement).to receive(:all).with(app_store_version_localization_id: localization.id).and_return([placement])

      expect(Deliver::UploadAppClipDefaultExperienceMetadata).not_to receive(:new)
      expect(runner).not_to receive(:validate_html)
      expect(fake_upload_metadata).not_to receive(:upload)
      expect(fake_upload_screenshots).not_to receive(:upload)
      expect { runner.upload_metadata }.to raise_error(/already placed.*overwrite_creative_assets/)
    end

    it 'does not instantiate a creative asset uploader without configuration' do
      expect(Deliver::UploadCreativeAssets).not_to receive(:new)
      runner.upload_metadata
    end

    it 'invokes SyncAppPreviews when app_previews_path is provided' do
      options[:app_previews_path] = './fastlane/app-previews'
      options[:preview_frame_time_code] = '00:00:01:00'
      options[:overwrite_preview_videos] = true

      previews_double = instance_double(Deliver::SyncAppPreviews)
      expect(Deliver::SyncAppPreviews).to receive(:new).with(
        app: Deliver.cache[:app],
        platform: Spaceship::ConnectAPI::Platform.map(options[:platform]),
        app_previews_path: options[:app_previews_path],
        preview_frame_time_code: options[:preview_frame_time_code],
        overwrite_preview_videos: options[:overwrite_preview_videos]
      ).and_return(previews_double)
      expect(previews_double).to receive(:sync_from_path)

      runner.upload_metadata
    end

    it 'does not invoke SyncAppPreviews when app_previews_path is not provided' do
      options.delete(:app_previews_path)
      expect(Deliver::SyncAppPreviews).not_to receive(:new)
      runner.upload_metadata
    end

    it 'uses SyncScreenshots when sync_screenshots is true' do
      options[:sync_screenshots] = true
      screenshots_double = instance_double(Deliver::SyncScreenshots)
      expect(Deliver::SyncScreenshots).to receive(:new).with(
        app: Deliver.cache[:app],
        platform: Spaceship::ConnectAPI::Platform.map(options[:platform]),
        processing_timeout: options[:screenshot_processing_timeout]
      ).and_return(screenshots_double)
      expect(screenshots_double).to receive(:sync).with([])
      expect(fake_upload_screenshots).not_to receive(:upload)

      runner.upload_metadata
    end

    it 'uses UploadScreenshots when sync_screenshots is false or nil' do
      options[:sync_screenshots] = nil
      expect(Deliver::SyncScreenshots).not_to receive(:new)
      expect(fake_upload_screenshots).to receive(:upload).with(options, [])

      runner.upload_metadata
    end
  end

  describe :reject_version_if_possible do
    let(:app) { double('app') }
    let(:items_only_submission) { double('items_only_submission', id: 'page-review', includes_app_store_version?: false) }
    let(:app_version_submission) { double('app_version_submission', id: 'version-review', includes_app_store_version?: true) }
    let(:api_platform) { Spaceship::ConnectAPI::Platform::IOS }

    before do
      allow(Deliver).to receive(:cache).and_return({ app: app })
      allow(runner).to receive(:sleep)
    end

    it 'cancels the app-version review and leaves an items-only review running' do
      expect(app).to receive(:get_in_progress_review_submissions)
        .with(platform: api_platform)
        .exactly(3).times.and_return(
          [items_only_submission, app_version_submission],
          [items_only_submission, app_version_submission],
          [items_only_submission]
        )
      expect(items_only_submission).not_to receive(:cancel_submission)
      expect(app_version_submission).to receive(:cancel_submission)
      expect(runner).to receive(:sleep).with(15).once

      runner.reject_version_if_possible
    end

    it 'does nothing when only an items-only review is in progress' do
      expect(app).to receive(:get_in_progress_review_submissions).once.and_return([items_only_submission])
      expect(items_only_submission).not_to receive(:cancel_submission)
      expect(runner).not_to receive(:sleep)

      runner.reject_version_if_possible
    end

    it 'keeps waiting if cancellation takes longer than ten polls' do
      pending_reviews = Array.new(12) { [app_version_submission] }
      expect(app).to receive(:get_in_progress_review_submissions)
        .with(platform: api_platform)
        .exactly(13).times.and_return(*pending_reviews, [])
      expect(app_version_submission).to receive(:cancel_submission)
      expect(runner).to receive(:sleep).with(15).exactly(11).times

      runner.reject_version_if_possible
    end

    it 'does not cancel a review with missing app-version linkage' do
      submission = Spaceship::ConnectAPI::ReviewSubmission.new('unknown-review', {})
      response = Spaceship::ConnectAPI::Response.new(body: {
        'data' => [{ 'type' => 'reviewSubmissionItems', 'id' => 'unknown-item' }]
      })
      allow(Spaceship::ConnectAPI).to receive(:get_review_submission_items)
        .with(review_submission_id: submission.id, includes: 'appStoreVersion').and_return(response)
      expect(app).to receive(:get_in_progress_review_submissions)
        .with(platform: api_platform).and_return([submission])
      expect(submission).not_to receive(:cancel_submission)

      runner.reject_version_if_possible
    end

    it 'does nothing when no review is in progress' do
      expect(app).to receive(:get_in_progress_review_submissions).once.and_return([])
      expect(runner).not_to receive(:sleep)

      runner.reject_version_if_possible
    end
  end

  describe :run do
    context 'with custom_product_page_id' do
      let(:fake_upload_screenshots) { instance_double(Deliver::UploadScreenshots) }
      let(:fake_cpp_upload) { instance_double(Deliver::UploadCustomProductPageScreenshots) }
      let(:screenshots) { [double('Deliver::AppScreenshot')] }

      before do
        options[:custom_product_page_id] = 'cpp-123'
        options[:submit_for_review] = true
        allow(Deliver::UploadScreenshots).to receive(:new).and_return(fake_upload_screenshots)
        allow(fake_upload_screenshots).to receive(:collect_screenshots).with(options).and_return(screenshots)
        allow(Deliver::UploadCustomProductPageScreenshots).to receive(:new).and_return(fake_cpp_upload)
      end

      it 'uploads the screenshots to the custom product page and does nothing else' do
        expect(fake_cpp_upload).to receive(:upload).with(options, screenshots)

        expect(runner).not_to receive(:verify_version)
        expect(runner).not_to receive(:upload_metadata)
        expect(runner).not_to receive(:upload_binary)
        expect(runner).not_to receive(:precheck_app)
        expect(runner).not_to receive(:submit_for_review)
        expect(fake_upload_screenshots).not_to receive(:upload)

        runner.run
      end
    end
  end
end

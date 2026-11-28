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

  describe :upload_metadata do
    let(:fake_upload_metadata) { instance_double(Deliver::UploadMetadata, load_from_filesystem: nil, assign_defaults: nil, upload: nil) }
    let(:fake_upload_screenshots) { instance_double(Deliver::UploadScreenshots, collect_screenshots: [], upload: nil) }
    let(:fake_html_generator) { instance_double(Deliver::HtmlGenerator, run: nil) }

    before do
      allow(Deliver::UploadMetadata).to receive(:new).and_return(fake_upload_metadata)
      allow(Deliver::UploadScreenshots).to receive(:new).and_return(fake_upload_screenshots)
      allow(Deliver::HtmlGenerator).to receive(:new).and_return(fake_html_generator)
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
        platform: Spaceship::ConnectAPI::Platform.map(options[:platform])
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
        .and_return([items_only_submission, app_version_submission])
      expect(app).to receive(:get_in_progress_review_submissions)
        .with(platform: api_platform, include_canceling: true)
        .twice.and_return([items_only_submission, app_version_submission], [items_only_submission])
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

    it 'fails if the app-version review stays in progress after cancellation' do
      expect(app).to receive(:get_in_progress_review_submissions)
        .with(platform: api_platform).and_return([app_version_submission])
      expect(app).to receive(:get_in_progress_review_submissions)
        .with(platform: api_platform, include_canceling: true)
        .exactly(11).times.and_return([app_version_submission])
      expect(app_version_submission).to receive(:cancel_submission)
      expect(runner).to receive(:sleep).with(15).exactly(10).times

      expect { runner.reject_version_if_possible }.to raise_error(
        FastlaneCore::Interface::FastlaneError,
        'Timed out waiting for the review submission cancellation to take effect.'
      )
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
end

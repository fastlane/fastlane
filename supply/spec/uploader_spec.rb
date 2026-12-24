require 'fileutils'

describe Supply do
  describe Supply::Uploader do
    describe "#verify_config!" do
      let(:subject) { Supply::Uploader.new }

      it "raises error if empty config" do
        Supply.config = {}
        expect do
          subject.verify_config!
        end.to raise_error("No local metadata, apks, aab, or track to promote were found, make sure to run `fastlane supply init` to setup supply")
      end

      it "raises error if only track" do
        Supply.config = {
          track: 'alpha'
        }
        expect do
          subject.verify_config!
        end.to raise_error("No local metadata, apks, aab, or track to promote were found, make sure to run `fastlane supply init` to setup supply")
      end

      it "raises error if only track_promote_to" do
        Supply.config = {
          track_promote_to: 'beta'
        }
        expect do
          subject.verify_config!
        end.to raise_error("No local metadata, apks, aab, or track to promote were found, make sure to run `fastlane supply init` to setup supply")
      end

      it "does not raise error if only track and release_status halted" do
        Supply.config = {
          track: 'alpha',
          release_status: Supply::ReleaseStatus::HALTED
        }
        subject.verify_config!
      end

      it "does not raise error if only metadata" do
        Supply.config = {
          metadata_path: 'some/path',
          skip_upload_changelogs: true
        }
        subject.verify_config!
      end

      describe "changelogs without a version code" do
        let(:changelog_error) { "Cannot upload changelogs because no version code given - please specify :version_code, or use :skip_upload_changelogs" }

        it "raises error when no binary is uploaded and no version code is given" do
          Supply.config = { metadata_path: 'some/path', skip_upload_changelogs: false, aab: 'some/path/app.aab', skip_upload_aab: true }
          expect { subject.verify_config! }.to raise_error(changelog_error)
        end

        {
          "a version code" => { version_code: 1 },
          "version codes to retain" => { version_codes_to_retain: [1] },
          "an apk" => { apk: 'some/path/app.apk' },
          "aab_paths" => { aab_paths: ['some/path/app.aab'] },
          "skip_upload_changelogs" => { skip_upload_changelogs: true }
        }.each do |description, config|
          it "does not raise error with #{description}" do
            Supply.config = { metadata_path: 'some/path', skip_upload_changelogs: false }.merge(config)
            subject.verify_config!
          end
        end
      end

      it "does not raise error if only apk" do
        Supply.config = {
          apk: 'some/path/app.apk'
        }
        subject.verify_config!
      end

      it "does not raise error if only apk_paths" do
        Supply.config = {
          apk_paths: ['some/path/app1.apk', 'some/path/app2.apk']
        }
        subject.verify_config!
      end

      it "does not raise error if only aab" do
        Supply.config = {
          aab: 'some/path/app1.aab'
        }
        subject.verify_config!
      end

      it "does not raise error if only aab_paths" do
        Supply.config = {
          aab_paths: ['some/path/app1.aab', 'some/path/app2.aab']
        }
        subject.verify_config!
      end

      it "does not raise error if only track and track_promote_to" do
        Supply.config = {
          track: 'alpha',
          track_promote_to: 'beta'
        }
        subject.verify_config!
      end
    end

    describe "files to upload" do
      let(:subject) { Supply::Uploader.new }

      around do |example|
        Dir.mktmpdir do |dir|
          @dir = dir
          example.run
        end
      end

      def existing(name)
        File.join(@dir, name).tap { |path| File.write(path, "") }
      end

      def missing(name)
        File.join(@dir, name)
      end

      it "doesn't check the aab when skip_upload_aab is set" do
        Supply.config = { aab: missing("app.aab"), skip_upload_aab: true }
        expect { subject.verify_files_to_upload_exist! }.not_to raise_error
      end

      it "doesn't check the apks when skip_upload_apk is set" do
        Supply.config = { apk_paths: [missing("app.apk")], skip_upload_apk: true }
        expect { subject.verify_files_to_upload_exist! }.not_to raise_error
      end

      it "raises when an aab to upload is missing" do
        Supply.config = { aab_paths: [existing("a.aab"), missing("b.aab")] }
        expect { subject.verify_files_to_upload_exist! }.to raise_error("Could not find aab file at path '#{missing('b.aab')}'")
      end

      it "raises when an apk to upload is missing" do
        Supply.config = { apk: missing("app.apk") }
        expect { subject.verify_files_to_upload_exist! }.to raise_error("Could not find apk file at path '#{missing('app.apk')}'")
      end

      it "raises when the mapping of an uploaded binary is missing" do
        Supply.config = { aab: existing("app.aab"), mapping: missing("mapping.txt") }
        expect { subject.verify_files_to_upload_exist! }.to raise_error("Could not find mapping file at path '#{missing('mapping.txt')}'")
      end

      it "doesn't check the mapping when no binary is uploaded" do
        Supply.config = { aab: missing("app.aab"), skip_upload_aab: true, mapping_paths: [missing("mapping.txt")] }
        expect { subject.verify_files_to_upload_exist! }.not_to raise_error
      end

      it "accepts a missing path in the options" do
        expect do
          FastlaneCore::Configuration.create(Supply::Options.available_options, { aab: missing("app.aab"), mapping: missing("mapping.txt"), skip_upload_aab: true })
        end.not_to raise_error
      end

      it "raises before uploading to internal app sharing when a file is missing" do
        Supply.config = { package_name: "com.example", apk: existing("app.apk"), aab: missing("app.aab") }
        expect(subject).not_to receive(:client)
        expect { subject.perform_upload_to_internal_app_sharing }.to raise_error("Could not find aab file at path '#{missing('app.aab')}'")
      end
    end

    describe "#find_obbs" do
      let(:subject) { Supply::Uploader.new }

      before(:all) do
        @obb_dir = Dir.mktmpdir('supply')
        @apk_path = File.join(@obb_dir, 'my.apk')

      end

      def create_obb(name)
        path = "#{@obb_dir}/#{name}"
        FileUtils.touch(path)
        path
      end

      before do
        FileUtils.rm_rf(Dir.glob("#{@obb_dir}/*.obb"))
      end

      def find_obbs
        subject.send(:find_obbs, @apk_path)
      end

      it "finds no obb when there's none to find" do
        expect(find_obbs.count).to eq(0)
      end

      it "skips unrecognized obbs" do
        main_obb = create_obb('unknown.obb')
        expect(find_obbs.count).to eq(0)
      end

      it "finds one match and one patch obb" do
        main_obb = create_obb('main.obb')
        patch_obb = create_obb('patch.obb')
        obbs = find_obbs
        expect(obbs.count).to eq(2)
        expect(obbs).to eq({ 'main' => main_obb, 'patch' => patch_obb })
      end

      it "finds zero obb if too main mains" do
        create_obb('main.obb')
        create_obb('other.main.obb')
        obbs = find_obbs
        expect(obbs.count).to eq(0)
      end

      it "finds zero obb if too many patches" do
        create_obb('patch.obb')
        create_obb('patch.other.obb')
        obbs = find_obbs
        expect(obbs.count).to eq(0)
      end
    end

    describe 'metadata encoding' do
      it 'prints a user friendly error message if metadata is not UTF-8 encoded' do
        fake_config = +'fake config'
        allow(fake_config).to receive(:[]).and_return('fake config value')
        Supply.config = fake_config

        allow(File).to receive(:exist?).and_return(true)
        allow(File).to receive(:read).and_return("fake content")

        fake_listing = +"listing"
        Supply::AVAILABLE_METADATA_FIELDS.each do |field|
          allow(fake_listing).to receive("#{field}=".to_sym)
        end

        expect(fake_listing).to receive(:save).and_raise(Encoding::InvalidByteSequenceError)
        expect(FastlaneCore::UI).to receive(:user_error!).with(/Metadata must be UTF-8 encoded./)

        Supply::Uploader.new.upload_metadata('en-US', fake_listing)
      end
    end

    describe 'release notes' do
      it 'leaves out the languages whose changelog is missing or empty' do
        Dir.mktmpdir do |metadata_path|
          {
            'en-US' => { '1.txt' => "Fixes" },
            'fr-FR' => {},
            'de-DE' => { '1.txt' => "" },
            'ja-JP' => { '1.txt' => "\n" },
            'es-ES' => { 'default.txt' => "Default notes" }
          }.each do |language, files|
            changelogs = File.join(metadata_path, language, Supply::CHANGELOGS_FOLDER_NAME)
            FileUtils.mkdir_p(changelogs)
            files.each { |name, text| File.write(File.join(changelogs, name), text) }
          end
          Supply.config = { metadata_path: metadata_path, skip_upload_metadata: true, skip_upload_images: true, skip_upload_screenshots: true }

          uploader = Supply::Uploader.new
          allow(uploader).to receive(:client).and_return(double('client', listing_for_language: nil))
          queue = Queue.new
          worker = uploader.send(:create_meta_upload_worker)
          worker.batch_enqueue(%w(en-US fr-FR de-DE ja-JP es-ES).map { |language| Supply::Uploader::UploadJob.new(language, 1, queue) })
          worker.start

          notes = Array.new(queue.size) { queue.pop }
          expect(notes.map { |note| [note.language, note.text] }).to contain_exactly(["en-US", "Fixes"], ["es-ES", "Default notes"])
        end
      end
    end

    describe 'all_languages' do
      it 'only grabs directories' do
        Supply.config = {
          metadata_path: 'supply/spec/fixtures/metadata/android'
        }

        only_directories = Supply::Uploader.new.send(:all_languages)
        expect(only_directories).to eq(['en-US', 'fr-FR', 'ja-JP'])
      end
    end

    describe 'promote_track' do
      subject { Supply::Uploader.new.promote_track }

      let(:client) { double('client') }
      let(:version_codes) { [1, 2, 3] }
      let(:config) {
        {
          release_status: Supply::ReleaseStatus::COMPLETED,
          track_promote_release_status: Supply::ReleaseStatus::COMPLETED,
          track: 'alpha',
          track_promote_to: 'beta'
        }
      }
      let(:track) { double('alpha') }
      let(:release) { double('release1') }

      before do
        Supply.config = config
        allow(Supply::Client).to receive(:make_from_config).and_return(client)
        allow(client).to receive(:tracks).and_return([track])
        allow(track).to receive(:releases).and_return([release])
        allow(track).to receive(:releases=)

        allow(client).to receive(:track_version_codes).and_return(version_codes)
        allow(client).to receive(:update_track).with(config[:track], 0.1, nil)
        allow(client).to receive(:update_track).with(config[:track_promote_to], 0.1, version_codes)

        allow(release).to receive(:status).and_return(Supply::ReleaseStatus::COMPLETED)
      end

      it 'should only update track once' do
        expect(release).to receive(:status=).with(Supply::ReleaseStatus::COMPLETED)
        expect(release).to receive(:user_fraction=).with(nil)

        expect(client).not_to(receive(:update_track).with(config[:track], anything))
        expect(client).to receive(:update_track).with(config[:track_promote_to], track).once
        subject
      end

      it 'fails with a user error when the source track has no release' do
        allow(track).to receive(:releases).and_return(nil)

        expect { subject }.to raise_error(FastlaneCore::Interface::FastlaneError, /doesn't have any releases/)
      end

      context 'when promoting an in-progress release as halted' do
        let(:config) {
          {
            release_status: Supply::ReleaseStatus::IN_PROGRESS,
            track_promote_release_status: Supply::ReleaseStatus::HALTED,
            track: 'alpha',
            track_promote_to: 'beta'
          }
        }
        let(:release) { AndroidPublisher::TrackRelease.new(status: Supply::ReleaseStatus::IN_PROGRESS, user_fraction: 0.3, version_codes: ['1']) }

        before do
          allow(release).to receive(:status).and_call_original
        end

        it 'keeps the rollout fraction the release has on the source track' do
          promoted_releases = nil
          allow(track).to receive(:releases=) { |releases| promoted_releases = releases }

          expect(client).to receive(:update_track).with(config[:track_promote_to], track).once
          subject

          expect(promoted_releases.size).to eq(1)
          expect(promoted_releases.first.status).to eq(Supply::ReleaseStatus::HALTED)
          expect(promoted_releases.first.user_fraction).to eq(0.3)
        end

        it 'fails with a user error when the release has no rollout fraction' do
          release.user_fraction = nil

          expect(client).not_to(receive(:update_track))
          expect { subject }.to raise_error(FastlaneCore::Interface::FastlaneError, /has no rollout fraction/)
        end
      end

      context 'when :track_promote_force is set' do
        let(:config) {
          {
            release_status: Supply::ReleaseStatus::COMPLETED,
            track_promote_release_status: Supply::ReleaseStatus::COMPLETED,
            track: 'alpha',
            track_promote_to: 'beta',
            track_promote_force: true,
            version_code: 1,
            version_name: '1.0.0'
          }
        }

        it 'promotes a version code that is no longer returned for the source track' do
          promoted_releases = nil
          allow(track).to receive(:releases=) { |releases| promoted_releases = releases }

          # The release found on the source track must be left untouched
          expect(release).not_to(receive(:name=))
          expect(release).not_to(receive(:version_codes=))

          expect(client).to receive(:update_track).with(config[:track_promote_to], track).once
          subject

          expect(promoted_releases.size).to eq(1)
          expect(promoted_releases.first.name).to eq('1.0.0')
          expect(promoted_releases.first.version_codes).to eq(['1'])
          expect(promoted_releases.first.status).to eq(Supply::ReleaseStatus::COMPLETED)
        end

        it 'fails when :version_code is missing' do
          Supply.config = config.merge(version_code: nil)

          expect { subject }.to raise_error(FastlaneCore::Interface::FastlaneError, /mandatory to enter the :version_code/)
        end

        it 'fails when :version_name is missing' do
          Supply.config = config.merge(version_name: nil)

          expect { subject }.to raise_error(FastlaneCore::Interface::FastlaneError, /mandatory to enter the :version_name/)
        end
      end
    end

    describe '#perform_upload with release_status halted and no rollout' do
      subject { Supply::Uploader.new.perform_upload }

      let(:client) { double('client') }
      let(:track) { AndroidPublisher::Track.new }
      let(:in_progress_release) { AndroidPublisher::TrackRelease.new(status: Supply::ReleaseStatus::IN_PROGRESS, user_fraction: 0.1, version_codes: ['2']) }
      let(:completed_release) { AndroidPublisher::TrackRelease.new(status: Supply::ReleaseStatus::COMPLETED, version_codes: ['1']) }
      let(:releases) { [completed_release, in_progress_release] }
      let(:config) do
        {
          package_name: 'com.example.app',
          track: 'alpha',
          release_status: Supply::ReleaseStatus::HALTED,
          rollout: nil,
          skip_upload_apk: true,
          skip_upload_aab: true,
          skip_upload_metadata: true,
          skip_upload_changelogs: true,
          skip_upload_images: true,
          skip_upload_screenshots: true,
          metadata_path: 'supply/spec/fixtures/metadata/android'
        }
      end

      before do
        Supply.config = config
        track.releases = releases
        allow(Supply::Client).to receive(:make_from_config).and_return(client)
        allow(client).to receive(:begin_edit)
        allow(client).to receive(:commit_current_edit!)
        allow(client).to receive(:tracks).with('alpha').and_return([track])
      end

      it 'halts the release in progress and keeps its rollout' do
        expect(client).to receive(:update_track).with('alpha', track).once do |_, track_param|
          expect(track_param.releases).to eq([in_progress_release])
          expect(in_progress_release.status).to eq(Supply::ReleaseStatus::HALTED)
          expect(in_progress_release.user_fraction).to eq(0.1)
        end

        subject
      end

      context 'when version_code is the release in progress' do
        let(:config) { super().merge(version_code: 2) }

        it 'halts that release' do
          expect(client).to receive(:update_track).with('alpha', track).once

          subject
          expect(in_progress_release.status).to eq(Supply::ReleaseStatus::HALTED)
        end
      end

      context 'when version_codes_to_retain is given' do
        let(:config) { super().merge(version_code: 2, version_codes_to_retain: [1, 2]) }

        it 'halts the release instead of updating the track with the retained version codes' do
          uploader = Supply::Uploader.new
          expect(uploader).not_to receive(:update_track)
          expect(client).to receive(:update_track).with('alpha', track).once

          uploader.perform_upload
          expect(in_progress_release.status).to eq(Supply::ReleaseStatus::HALTED)
          expect(in_progress_release.user_fraction).to eq(0.1)
        end
      end

      context 'when version_code is a completed release' do
        let(:config) { super().merge(version_code: 1) }

        it 'raises an error and does not update the track' do
          expect(client).not_to receive(:update_track)

          expect { subject }.to raise_error(FastlaneCore::Interface::FastlaneError, "Unable to find a release with status 'inProgress' for version code '1' in track 'alpha'")
          expect(completed_release.status).to eq(Supply::ReleaseStatus::COMPLETED)
        end
      end

      context 'when the track does not exist' do
        before do
          allow(client).to receive(:tracks).with('alpha').and_return([])
        end

        it 'raises an error' do
          expect(client).not_to receive(:update_track)

          expect { subject }.to raise_error(FastlaneCore::Interface::FastlaneError, "Unable to find the requested track 'alpha'")
        end
      end

      context 'when the track has no releases' do
        let(:releases) { nil }

        it 'raises an error' do
          expect(client).not_to receive(:update_track)

          expect { subject }.to raise_error(FastlaneCore::Interface::FastlaneError, "Unable to find a release with status 'inProgress' in track 'alpha'")
        end
      end

      context 'when more than one release is in progress' do
        let(:releases) { [in_progress_release, AndroidPublisher::TrackRelease.new(status: Supply::ReleaseStatus::IN_PROGRESS, user_fraction: 0.5, version_codes: ['3'])] }

        it 'raises an error' do
          expect(client).not_to receive(:update_track)

          expect { subject }.to raise_error(FastlaneCore::Interface::FastlaneError, /More than one release found in this track/)
        end
      end

      context 'when rollout is given' do
        let(:config) { super().merge(rollout: '0.2') }

        it 'leaves the release to update_rollout' do
          uploader = Supply::Uploader.new
          expect(uploader).to receive(:update_rollout).once
          expect(uploader).not_to receive(:halt_track)

          uploader.perform_upload
        end
      end
    end

    # add basic == functionality to LocalizedText class for testing purpose
    class AndroidPublisher::LocalizedText
      def ==(other)
        self.language == other.language && self.text == other.text
      end
    end

    shared_examples 'run supply to upload metadata' do |version_codes:, with_explicit_changelogs:|
      let(:languages) { ['en-US', 'fr-FR', 'ja-JP'] }
      subject(:release) { double('release', version_codes: version_codes) }
      let(:client) { double('client') }
      let(:config) { { apk_paths: version_codes.map { |v_code| "some/path/app-v#{v_code}.apk" }, metadata_path: 'supply/spec/fixtures/metadata/android', track: 'track-name' } }

      before do
        Supply.config = config
        allow(Supply::Client).to receive(:make_from_config).and_return(client)
        version_codes.each do |version_code|
          allow(client).to receive(:upload_apk).with("some/path/app-v#{version_code}.apk").and_return(version_code) # newly uploaded version code
        end
        allow(client).to receive(:upload_changelogs).and_return(nil)
        allow(client).to receive(:tracks).with('track-name').and_return([double('tracks', releases: [ release ])])
        languages.each do |lang|
          allow(client).to receive(:listing_for_language).with(lang).and_return(Supply::Listing.new(client, lang))
        end
        allow(client).to receive(:begin_edit).and_return(nil)
        allow(client).to receive(:commit_current_edit!).and_return(nil)
        allow_any_instance_of(Supply::Uploader).to receive(:verify_files_to_upload_exist!)
      end

      it 'should update track with correct version codes and optional changelog' do
        uploader = Supply::Uploader.new
        expect(uploader).to receive(:update_track).with(version_codes).once
        version_codes.each do |version_code|
          expected_notes = languages.map do |lang|
            AndroidPublisher::LocalizedText.new(
              language: lang,
              text: "#{lang} changelog #{with_explicit_changelogs ? version_code : -1}"
            )
          end.uniq
          # check if at least one of the assignments of release_notes is what we expect
          expect(release).to receive(:release_notes=).with(match_array(expected_notes))
          # check if the listings are updated for each language with text data from disk
          languages.each do |lang|
            expect(client).to receive(:update_listing_for_language).with({ language: lang, full_description: "#{lang} full description", short_description: "#{lang} short description", title: "#{lang} title", video: "#{lang} video" })
          end
        end

        uploader.perform_upload
      end
    end

    describe '#perform_upload with metadata' do
      it_behaves_like 'run supply to upload metadata', version_codes: [1, 2], with_explicit_changelogs: true
      it_behaves_like 'run supply to upload metadata', version_codes: [3], with_explicit_changelogs: false
    end

    describe '#perform_upload_meta' do
      let(:subject) { Supply::Uploader.new }
      let(:client) { double('client') }
      let(:metadata_dir) { Dir.mktmpdir }
      let(:track) { AndroidPublisher::Track.new(releases: []) }

      before do
        # track_promote_to makes perform_upload pass another track than :track
        Supply.config = { track: 'internal', track_promote_to: 'production', metadata_path: metadata_dir }
        allow(Supply::Client).to receive(:make_from_config).and_return(client)
      end

      after { FileUtils.rm_rf(metadata_dir) }

      it 'names the track it looked for when that track is missing' do
        allow(client).to receive(:tracks).with('production').and_return([])
        expect { subject.perform_upload_meta([1], 'production') }.to raise_error("Unable to find the requested track 'production'")
      end

      it 'names the track it looked in when the release is missing' do
        allow(client).to receive(:tracks).with('production').and_return([track])
        expect { subject.perform_upload_meta([1], 'production') }.to raise_error("Could not find release for version code '1' in track 'production' to update changelog")
      end

      it 'uploads screenshots without a version code when changelogs are skipped' do
        Supply.config = { track: 'production', metadata_path: metadata_dir, skip_upload_metadata: true, skip_upload_images: true, skip_upload_changelogs: true }
        FileUtils.mkdir_p(File.join(metadata_dir, 'en-US'))
        release = AndroidPublisher::TrackRelease.new(version_codes: ['1'])
        allow(client).to receive(:tracks).with('production').and_return([AndroidPublisher::Track.new(releases: [release])])
        allow(client).to receive(:listing_for_language).with('en-US')
        expect(subject).to receive(:upload_screenshots).with('en-US')

        subject.perform_upload_meta([], 'production')
      end
    end

    describe '#perform_upload with version_codes_to_retain in promote-only mode' do
      let(:client) { double('client') }
      let(:config) do
        {
          package_name: 'com.example.app',
          track: 'internal',
          track_promote_to: 'production',
          skip_upload_apk: true,
          skip_upload_aab: true,
          skip_upload_metadata: true,
          skip_upload_images: true,
          skip_upload_screenshots: true,
          skip_upload_changelogs: true,
          version_codes_to_retain: [1_775_721_088],
          version_code: 1_776_275_968,
          rollout: nil,
          release_status: Supply::ReleaseStatus::COMPLETED,
          track_promote_release_status: Supply::ReleaseStatus::COMPLETED,
          validate_only: false,
          metadata_path: nil
        }
      end

      before do
        Supply.config = config
      end

      it 'calls promote_track instead of update_track when skip_upload_apk and skip_upload_aab are true' do
        uploader = Supply::Uploader.new
        allow(uploader).to receive(:client).and_return(client)
        allow(client).to receive(:begin_edit)
        allow(client).to receive(:commit_current_edit!)

        # THE CRITICAL ASSERTION: promote_track must be called, update_track must NOT
        expect(uploader).to receive(:promote_track).once
        expect(uploader).not_to receive(:update_track)

        uploader.perform_upload
      end

      it 'does NOT call update_track with only version_codes_to_retain when no binaries uploaded' do
        uploader = Supply::Uploader.new
        allow(uploader).to receive(:client).and_return(client)
        allow(client).to receive(:begin_edit)
        allow(client).to receive(:commit_current_edit!)
        allow(uploader).to receive(:promote_track)

        # update_track must never be called in promote-only mode
        expect(uploader).not_to receive(:update_track)

        uploader.perform_upload
      end
    end

    describe '#perform_upload with version_codes_to_retain when uploading new binaries' do
      let(:client) { double('client') }
      let(:config) do
        {
          package_name: 'com.example.app',
          track: 'internal',
          track_promote_to: nil,
          skip_upload_apk: true,
          skip_upload_aab: false,
          aab: '/tmp/app.aab',
          aab_paths: nil,
          skip_upload_metadata: true,
          skip_upload_images: true,
          skip_upload_screenshots: true,
          skip_upload_changelogs: true,
          version_codes_to_retain: [1_775_721_088],
          version_code: 1_776_275_968,
          rollout: nil,
          release_status: Supply::ReleaseStatus::COMPLETED,
          track_promote_release_status: Supply::ReleaseStatus::COMPLETED,
          validate_only: false,
          metadata_path: nil
        }
      end

      before do
        Supply.config = config
      end

      it 'calls update_track with both new version code and retained codes when uploading' do
        uploader = Supply::Uploader.new
        allow(uploader).to receive(:client).and_return(client)
        allow(client).to receive(:begin_edit)
        allow(client).to receive(:commit_current_edit!)
        # Simulate AAB upload returning a new version code
        allow(uploader).to receive(:upload_bundles).and_return([1_776_275_968])
        allow(uploader).to receive(:upload_mapping)
        allow(uploader).to receive(:verify_files_to_upload_exist!)

        # update_track must be called with BOTH the new version AND the retained code
        expect(uploader).to receive(:update_track).with([1_776_275_968, 1_775_721_088])
        expect(uploader).not_to receive(:promote_track)

        uploader.perform_upload
      end
    end

    describe '#upload_mapping' do
      let(:client) { double('client') }

      def write_bundle(path, entries)
        require 'zip'
        Zip::OutputStream.open(path) do |zip|
          entries.each do |entry|
            zip.put_next_entry(entry)
            zip.write('content')
          end
        end
      end

      def upload_mapping_with(mapping_name, bundle_entries)
        Dir.mktmpdir do |dir|
          aab = File.join(dir, 'app.aab')
          write_bundle(aab, bundle_entries)
          mapping = File.join(dir, mapping_name)
          File.write(mapping, 'mapping')
          Supply.config = { aab: aab, mapping: mapping }
          allow(Supply::Client).to receive(:make_from_config).and_return(client)
          expect(client).to receive(:upload_mapping).with(mapping, 42)

          Supply::Uploader.new.upload_mapping([42])
          aab
        end
      end

      it 'warns, and still uploads, when the app bundle already contains the mapping file' do
        expect(FastlaneCore::UI).to receive(:important).with(/app\.aab' already contains its mapping file.*only needed for APKs/)
        upload_mapping_with('mapping.txt', ['BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map', 'base/dex/classes.dex'])
      end

      it "doesn't warn when the app bundle has no mapping file" do
        expect(FastlaneCore::UI).not_to receive(:important)
        upload_mapping_with('mapping.txt', ['base/dex/classes.dex'])
      end

      it "doesn't warn for native debug symbols" do
        expect(FastlaneCore::UI).not_to receive(:important)
        upload_mapping_with('native-debug-symbols.zip', ['BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map'])
      end
    end

    describe '#upload_screenshots' do
      it 'uploads the framed copy of a screenshot instead of both' do
        Dir.mktmpdir do |metadata_path|
          folder = File.join(metadata_path, 'en-US', Supply::IMAGES_FOLDER_NAME, 'phoneScreenshots')
          FileUtils.mkdir_p(folder)
          %w[1.png 1_framed.png 2.png].each { |name| File.write(File.join(folder, name), '') }
          Supply.config = { metadata_path: metadata_path }
          client = double('client')
          allow(Supply::Client).to receive(:make_from_config).and_return(client)

          expect(client).to receive(:clear_screenshots).with(image_type: 'phoneScreenshots', language: 'en-US')
          uploaded = []
          allow(client).to receive(:upload_image) { |image_path:, **| uploaded << File.basename(image_path) }

          Supply::Uploader.new.upload_screenshots('en-US')

          expect(uploaded).to eq(%w[1_framed.png 2.png])
        end
      end

      [false, true].each do |sync_image_upload|
        it "deletes only the listed screenshot types that have no local screenshots (sync_image_upload: #{sync_image_upload})" do
          Dir.mktmpdir do |metadata_path|
            folder = File.join(metadata_path, 'en-US', Supply::IMAGES_FOLDER_NAME, 'phoneScreenshots')
            FileUtils.mkdir_p(folder)
            File.write(File.join(folder, '1.png'), '')
            Supply.config = FastlaneCore::Configuration.create(Supply::Options.available_options, metadata_path: metadata_path, sync_image_upload: sync_image_upload,
                                                                                                 clear_missing_screenshot_types: %w[phoneScreenshots sevenInchScreenshots])
            client = double('client', upload_image: nil, fetch_images: [], clear_screenshot: nil)
            allow(Supply::Client).to receive(:make_from_config).and_return(client)
            cleared = []
            allow(client).to receive(:clear_screenshots) { |image_type:, language:| cleared << [image_type, language] }

            Supply::Uploader.new.upload_screenshots('en-US')

            expected = [['sevenInchScreenshots', 'en-US']]
            expected.unshift(['phoneScreenshots', 'en-US']) unless sync_image_upload
            expect(cleared).to eq(expected)
          end
        end
      end
    end

    describe 'clear_missing_screenshot_types' do
      it 'rejects an unknown screenshot type' do
        expect do
          FastlaneCore::Configuration.create(Supply::Options.available_options, clear_missing_screenshot_types: ['sevenInch'])
        end.to raise_error(FastlaneCore::Interface::FastlaneError, /Unknown screenshot types: sevenInch/)
      end

      it 'reads a comma-separated list from the environment' do
        FastlaneSpec::Env.with_env_values('SUPPLY_CLEAR_MISSING_SCREENSHOT_TYPES' => 'sevenInchScreenshots,tvScreenshots') do
          config = FastlaneCore::Configuration.create(Supply::Options.available_options, {})
          expect(config[:clear_missing_screenshot_types]).to eq(%w[sevenInchScreenshots tvScreenshots])
        end
      end
    end

    context 'when sync_image_upload is set' do
      let(:client) { double('client') }
      let(:language) { 'pt-BR' }
      let(:config) { { metadata_path: 'spec_metadata', sync_image_upload: true } }

      before do
        Supply.config = config
        allow(Supply::Client).to receive(:make_from_config).and_return(client)
        expect(client).not_to receive(:clear_screenshots)
      end

      describe '#upload_images' do
        it 'should upload and replace image if sha256 does not match remote image' do
          allow(Digest::SHA256).to receive(:file) { |file| instance_double(Digest::SHA256, hexdigest: "sha256-of-#{file}") }
          allow(Dir).to receive(:glob).and_return(['image.png'])
          remote_images = [Supply::ImageListing.new('id123', '_unused_', 'different-remote-sha256', '_unused_')]

          Supply::IMAGES_TYPES.each do |image_type|
            allow(client).to receive(:fetch_images).with(image_type: image_type, language: language).and_return(remote_images)
            expect(client).to receive(:upload_image).with(image_path: File.expand_path('image.png'), image_type: image_type, language: language)
          end

          uploader = Supply::Uploader.new
          uploader.upload_images(language)
        end

        it 'should skip image upload if sha256 matches remote image' do
          allow(Digest::SHA256).to receive(:file) { |file| instance_double(Digest::SHA256, hexdigest: "sha256-of-#{file}") }
          allow(Dir).to receive(:glob).and_return(['image.png'])
          remote_images = [Supply::ImageListing.new('id123', '_unused_', 'sha256-of-image.png', '_unused_')]

          Supply::IMAGES_TYPES.each do |image_type|
            allow(client).to receive(:fetch_images).with(image_type: image_type, language: language).and_return(remote_images)
            expect(client).not_to receive(:upload_image).with(image_path: File.expand_path('image.png'), image_type: image_type, language: language)
          end

          uploader = Supply::Uploader.new
          uploader.upload_images(language)
        end
      end

      describe '#upload_screenshots' do
        it 'should upload and replace all screenshots if no sha256 matches any remote screenshot' do
          allow(Digest::SHA256).to receive(:file) { |file| instance_double(Digest::SHA256, hexdigest: "local-sha256-of-#{file}") }
          local_images = %w[image1.png image2.png image3.png]
          allow(Dir).to receive(:glob).and_return(local_images)
          remote_images = [1, 2, 3].map do |idx|
            Supply::ImageListing.new("id_#{idx}", '_unused_', "remote-sha256-#{idx}", '_unused_')
          end

          Supply::SCREENSHOT_TYPES.each do |screenshot_type|
            allow(client).to receive(:fetch_images).with(image_type: screenshot_type, language: language).and_return(remote_images)
            remote_images.each do |image|
              expect(client).to receive(:clear_screenshot).with(image_type: screenshot_type, language: language, image_id: image.id)
            end
            local_images.each do |path|
              expect(client).to receive(:upload_image).with(image_path: File.expand_path(path), image_type: screenshot_type, language: language)
            end
          end

          uploader = Supply::Uploader.new
          uploader.upload_screenshots(language)
        end

        it 'should skip all screenshots if all sha256 matches the remote screenshots' do
          allow(Digest::SHA256).to receive(:file) { |file| instance_double(Digest::SHA256, hexdigest: "common-sha256-of-#{file}") }
          local_images = %w[image1.png image2.png image3.png]
          allow(Dir).to receive(:glob).and_return(local_images)
          remote_images = local_images.map do |path|
            Supply::ImageListing.new("id_#{path}", '_unused_', "common-sha256-of-#{path}", '_unused_')
          end

          Supply::SCREENSHOT_TYPES.each do |screenshot_type|
            allow(client).to receive(:fetch_images).with(image_type: screenshot_type, language: language).and_return(remote_images)
            remote_images.each do |image|
              expect(client).not_to receive(:clear_screenshot).with(image_type: screenshot_type, language: language, image_id: image.id)
            end
            local_images.each do |path|
              expect(client).not_to receive(:upload_image).with(image_path: File.expand_path(path), image_type: screenshot_type, language: language)
            end
          end

          uploader = Supply::Uploader.new
          uploader.upload_screenshots(language)
        end

        it 'names the locale and screenshot type when checking and deleting screenshots' do
          allow(Digest::SHA256).to receive(:file) { |file| instance_double(Digest::SHA256, hexdigest: "local-sha256-of-#{file}") }
          allow(Dir).to receive(:glob).and_return(['image1.png'])
          allow(client).to receive(:fetch_images).and_return([Supply::ImageListing.new('id_1', '_unused_', 'remote-sha256', '_unused_')])
          allow(client).to receive(:clear_screenshot)
          allow(client).to receive(:upload_image)
          allow(UI).to receive(:message)
          expect(UI).to receive(:message).with('🔍 Checking pt-BR sevenInchScreenshots checksums...')
          expect(UI).to receive(:message).with('🚮 Deleting pt-BR sevenInchScreenshots screenshot id #id_1 as it does not exist locally or is out of order...')

          Supply::Uploader.new.upload_screenshots(language)
        end

        it 'should delete and re-upload screenshots that changed locally, as long as start of list is in order' do
          allow(Digest::SHA256).to receive(:file) { |file| instance_double(Digest::SHA256, hexdigest: "sha256-of-#{file}") }
          local_images = %w[image0.png image1.png new-image2.png new-image3.png]
          allow(Dir).to receive(:glob).and_return(local_images)

          remote_images = %w[image0.png image1.png old-image2.png old-image3.png].map.with_index do |path, idx|
            Supply::ImageListing.new("id_#{idx}", '_unused_', "sha256-of-#{path}", '_unused_')
          end

          Supply::SCREENSHOT_TYPES.each do |screenshot_type|
            allow(client).to receive(:fetch_images).with(image_type: screenshot_type, language: language).and_return(remote_images)
            local_images[0..1].each_with_index do |path, idx|
              expect(client).not_to receive(:clear_screenshot).with(image_type: screenshot_type, language: language, image_id: "id_#{idx}")
              expect(client).not_to receive(:upload_image).with(image_path: File.expand_path(path), image_type: screenshot_type, language: language)
            end
            local_images[2..3].each_with_index do |path, idx|
              expect(client).to receive(:clear_screenshot).with(image_type: screenshot_type, language: language, image_id: "id_#{idx + 2}")
              expect(client).to receive(:upload_image).with(image_path: File.expand_path(path), image_type: screenshot_type, language: language)
            end
          end

          uploader = Supply::Uploader.new
          uploader.upload_screenshots(language)
        end

        it 'should delete remote screenshots that are no longer present locally' do
          allow(Digest::SHA256).to receive(:file) { |file| instance_double(Digest::SHA256, hexdigest: "common-sha256-of-#{file}") }
          local_images = %w[image1.png image2.png image3.png]
          allow(Dir).to receive(:glob).and_return(local_images)

          same_remote_images = local_images.map do |path|
            Supply::ImageListing.new("id_#{path}", '_unused_', "common-sha256-of-#{path}", '_unused_')
          end
          extra_remote_image = Supply::ImageListing.new("id_extra", '_unused_', "common-sha256-of-extra-image", '_unused_')
          remote_images = [same_remote_images[0], extra_remote_image, same_remote_images[1], same_remote_images[2]]

          Supply::SCREENSHOT_TYPES.each do |screenshot_type|
            allow(client).to receive(:fetch_images).with(image_type: screenshot_type, language: language).and_return(remote_images)
            same_remote_images.each do |image|
              expect(client).not_to receive(:clear_screenshot).with(image_type: screenshot_type, language: language, image_id: image.id)
            end
            expect(client).to receive(:clear_screenshot).with(image_type: screenshot_type, language: language, image_id: extra_remote_image.id)
            local_images.each do |path|
              expect(client).not_to receive(:upload_image).with(image_path: File.expand_path(path), image_type: screenshot_type, language: language)
            end
          end

          uploader = Supply::Uploader.new
          uploader.upload_screenshots(language)
        end

        it 'should delete screenshots that are out of order and re-upload them in the correct order' do
          allow(Digest::SHA256).to receive(:file) { |file| instance_double(Digest::SHA256, hexdigest: "sha256-of-#{file}") }
          local_images = %w[image0.png image1.png image2.png image4.png image3.png image5.png image6.png] # those will be sorted after Dir.glob
          allow(Dir).to receive(:glob).and_return(local_images)

          # Record the mocked deletions and uploads in list of remote images to check the final state at the end
          final_remote_images_ids = {}
          allow(client).to receive(:clear_screenshot) do |**args|
            image_type = args[:image_id].split('_')[1]
            final_remote_images_ids[image_type].delete(args[:image_id])
          end
          allow(client).to receive(:upload_image) do |**args|
            path = File.basename(args[:image_path])
            image_type = args[:image_type]
            final_remote_images_ids[image_type] << "new-id_#{image_type}_#{path}"
          end

          Supply::SCREENSHOT_TYPES.each do |screenshot_type|
            remote_images = local_images.map do |path|
              Supply::ImageListing.new("id_#{screenshot_type}_#{path}", '_unused_', "sha256-of-#{path}", '_unused_')
            end # remote images will be in order 0124356 though
            allow(client).to receive(:fetch_images).with(image_type: screenshot_type, language: language).and_return(remote_images)

            final_remote_images_ids[screenshot_type] = remote_images.map(&:id)

            # We should skip image0, image1, image2 from remote as they are the same as the first local images,
            # But also skip image3 (which was after image4 in remote listing, but is still present in local images)
            # While deleting image4 (because it was in-between image2 and image3 in the `remote_images`, so out of order)
            # And finally deleting image5 and image6, before re-uploading image4, image5 and image6 in the right order
            local_images.sort[0..3].each do |path|
              expect(client).not_to receive(:clear_screenshot).with(image_type: screenshot_type, language: language, image_id: "id_#{screenshot_type}_#{path}")
              expect(client).not_to receive(:upload_image).with(image_path: File.expand_path(path), image_type: screenshot_type, language: language)
            end
            local_images.sort[4..6].each do |path|
              expect(client).to receive(:clear_screenshot).with(image_type: screenshot_type, language: language, image_id: "id_#{screenshot_type}_#{path}")
              expect(client).to receive(:upload_image).with(image_path: File.expand_path(path), image_type: screenshot_type, language: language)
            end
          end

          uploader = Supply::Uploader.new
          uploader.upload_screenshots(language)

          # Check the final order of the remote images after the whole skip/delete/upload dance
          Supply::SCREENSHOT_TYPES.each do |screenshot_type|
            expected_final_images_ids = %W[
              id_#{screenshot_type}_image0.png
              id_#{screenshot_type}_image1.png
              id_#{screenshot_type}_image2.png
              id_#{screenshot_type}_image3.png
              new-id_#{screenshot_type}_image4.png
              new-id_#{screenshot_type}_image5.png
              new-id_#{screenshot_type}_image6.png
            ]
            expect(final_remote_images_ids[screenshot_type]).to eq(expected_final_images_ids)
          end
        end
      end
    end

    describe '#update_rollout' do
      let(:subject) { Supply::Uploader.new }
      let(:client) { double('client') }
      let(:version_code) { 123 }
      let(:config) { { track: 'alpha' } }
      let(:release) { AndroidPublisher::TrackRelease.new }
      let(:track) { AndroidPublisher::Track.new }

      before do
        Supply.config = config
        allow(Supply::Client).to receive(:make_from_config).and_return(client)
        allow(client).to receive(:tracks).with('alpha').and_return([track])
        allow(release).to receive(:version_codes).and_return([version_code])
        allow(client).to receive(:update_track)
      end

      shared_examples 'updates track with correct status and rollout' do |rollout:, release_status:, expected_status:, expected_user_fraction:|
        before do
          release.status = Supply::ReleaseStatus::IN_PROGRESS
          track.releases = [release]
          config[:rollout] = rollout
          config[:release_status] = release_status
        end

        it "sets status to #{expected_status} and user_fraction to #{expected_user_fraction.inspect}" do
          expect(client).to receive(:update_track).with('alpha', track) do |_, track_param|
            expect(track_param.releases).to eq([release])
            expect(track_param.releases.first.status).to eq(expected_status)
            expect(track_param.releases.first.user_fraction).to eq(expected_user_fraction)
          end
          subject.update_rollout
        end
      end

      shared_examples 'raises error for invalid rollout' do |rollout:, release_status:, expected_error:|
        before do
          release.status = Supply::ReleaseStatus::IN_PROGRESS
          track.releases = [release]
          config[:rollout] = rollout
          config[:release_status] = release_status
        end

        it 'raises an error' do
          expect { subject.update_rollout }.to raise_error(expected_error)
        end
      end

      context 'when rollout is nil' do
        context 'when release_status is DRAFT' do
          include_examples 'updates track with correct status and rollout',
            rollout: nil,
            release_status: Supply::ReleaseStatus::DRAFT,
            expected_status: Supply::ReleaseStatus::DRAFT,
            expected_user_fraction: nil
        end

        context 'when release_status is IN_PROGRESS' do
          include_examples 'raises error for invalid rollout',
            rollout: nil,
            release_status: Supply::ReleaseStatus::IN_PROGRESS,
            expected_error: /You need to provide a rollout value when release_status is set to 'inProgress'/
        end

        context 'when release_status is COMPLETED' do
          include_examples 'updates track with correct status and rollout',
            rollout: nil,
            release_status: Supply::ReleaseStatus::COMPLETED,
            expected_status: Supply::ReleaseStatus::COMPLETED,
            expected_user_fraction: nil
        end
      end

      context 'when rollout is 0.5' do
        context 'when release_status is DRAFT' do
          include_examples 'updates track with correct status and rollout',
            rollout: 0.5,
            release_status: Supply::ReleaseStatus::DRAFT,
            expected_status: Supply::ReleaseStatus::DRAFT,
            expected_user_fraction: nil # user_fraction is only valid for IN_PROGRESS or HALTED status
        end

        context 'when release_status is IN_PROGRESS' do
          include_examples 'updates track with correct status and rollout',
            rollout: 0.5,
            release_status: Supply::ReleaseStatus::IN_PROGRESS,
            expected_status: Supply::ReleaseStatus::IN_PROGRESS,
            expected_user_fraction: 0.5
        end

        context 'when release_status is COMPLETED' do
          include_examples 'updates track with correct status and rollout',
            rollout: 0.5,
            release_status: Supply::ReleaseStatus::COMPLETED,
            # We want to ensure the implementation forces status of IN_PROGRESS when explicit rollout < 1.0 is provided
            expected_status: Supply::ReleaseStatus::IN_PROGRESS,
            expected_user_fraction: 0.5
        end
      end

      context 'when rollout is 1.0' do
        context 'when release_status is DRAFT' do
          include_examples 'updates track with correct status and rollout',
            rollout: 1.0,
            release_status: Supply::ReleaseStatus::DRAFT,
            expected_status: Supply::ReleaseStatus::DRAFT,
            expected_user_fraction: nil # user_fraction is only valid for IN_PROGRESS or HALTED status
        end

        context 'when release_status is IN_PROGRESS' do
          include_examples 'updates track with correct status and rollout',
            rollout: 1.0,
            release_status: Supply::ReleaseStatus::IN_PROGRESS,
            # We want to ensure the implementation forces status of COMPLETED when explicit rollout = 1.0 is provided
            expected_status: Supply::ReleaseStatus::COMPLETED,
            expected_user_fraction: nil
        end

        context 'when release_status is COMPLETED' do
          include_examples 'updates track with correct status and rollout',
            rollout: 1.0,
            release_status: Supply::ReleaseStatus::COMPLETED,
            expected_status: Supply::ReleaseStatus::COMPLETED,
            expected_user_fraction: nil
        end
      end

      context 'when track is not found' do
        before do
          allow(client).to receive(:tracks).with('alpha').and_return([])
        end

        it 'raises an error' do
          expect { subject.update_rollout }.to raise_error(/Unable to find the requested track/)
        end
      end

      context 'when release is not found' do
        before do
          allow(track).to receive(:releases).and_return([])
        end

        it 'raises an error' do
          expect { subject.update_rollout }.to raise_error("Unable to find a release with status 'inProgress' or 'draft' in track 'alpha'")
        end

        it 'names the requested version code' do
          config[:version_code] = version_code
          expect { subject.update_rollout }.to raise_error("Unable to find a release with status 'inProgress' or 'draft' for version code '123' in track 'alpha'")
        end
      end

      context 'when track releases is nil' do
        before do
          allow(track).to receive(:releases).and_return(nil)
        end

        it 'does not crash and raises an error about missing release' do
          expect { subject.update_rollout }.to raise_error(/Unable to find a release with status/)
        end
      end
    end
  end
end

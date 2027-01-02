describe Match do
  describe Match::Storage::GitLabSecureFiles do
    subject { described_class.new(private_token: 'abc123', project_id: 'fake-project') }
    let(:working_directory) { '/fake/path/to/files' }

    before do
      allow(subject).to receive(:working_directory).and_return(working_directory)
    end

    describe '.configure' do
      describe 'api_v4_url' do
        it 'sets the value to CI_API_V4_URL when supplied' do
          stub_const('ENV', ENV.to_hash.merge('CI_API_V4_URL' => 'https://gitlab.com/api/v4'))

          storage = described_class.configure({})

          expect(storage.api_v4_url).to eq('https://gitlab.com/api/v4')
        end

        it 'sets the value based on the gitlab_host param' do
          storage = described_class.configure(gitlab_host: 'http://gitlab.foo.com')

          expect(storage.api_v4_url).to eq('http://gitlab.foo.com/api/v4')
        end
      end
    end

    describe '#upload_files' do
      let(:files_to_upload) do
        [
          "#{working_directory}/ABCDEFG/certs/development/ABCDEFG.cer",
          "#{working_directory}/ABCDEFG/certs/development/ABCDEFG.p12"
        ]
      end

      let!(:file) { class_double('File', read: 'body').as_stubbed_const }

      it 'reads the correct files from local storage' do
        files_to_upload.each do |file_name|
          expect(file).to receive(:open).with(file_name)
        end

        subject.upload_files(files_to_upload: files_to_upload)
      end

      it 'uploads files to the correct path in remote storage' do
        expect(subject.gitlab_client).to receive(:upload_file).with("#{working_directory}/ABCDEFG/certs/development/ABCDEFG.cer", 'ABCDEFG/certs/development/ABCDEFG.cer')
        expect(subject.gitlab_client).to receive(:upload_file).with("#{working_directory}/ABCDEFG/certs/development/ABCDEFG.p12", 'ABCDEFG/certs/development/ABCDEFG.p12')
        subject.upload_files(files_to_upload: files_to_upload)
      end
    end

    describe '#save_changes!' do
      let(:secure_files_url) { 'https://gitlab.example.com/api/v4/projects/sample%2Fproject/secure_files' }
      let(:list_url) { "#{secure_files_url}?per_page=100" }

      it 'deletes and re-uploads existing profiles and match_version.txt' do
        storage = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project',
          private_token: 'abc123'
        )
        profile_rel_path = 'TEAMID/profiles/appstore/AppStore_com.example.app.provisionprofile'
        events = []

        stub_request(:get, list_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 200, body: [
            { id: 1, name: profile_rel_path },
            { id: 2, name: 'match_version.txt' }
          ].to_json)

        stub_request(:delete, "#{secure_files_url}/1").
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return do
            events << [:delete, 1]
            { status: 204, body: '' }
          end

        stub_request(:delete, "#{secure_files_url}/2").
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return do
            events << [:delete, 2]
            { status: 204, body: '' }
          end

        next_id = 10
        stub_request(:post, secure_files_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return do |req|
            uploaded_name = req.body[/name="name"\r\n\r\n([^\r\n]+)/, 1]
            events << [:post, uploaded_name]
            next_id += 1
            { status: 201, body: { id: next_id, name: uploaded_name }.to_json }
          end

        Dir.mktmpdir do |parent|
          wd = File.join(parent, 'wd')
          profile_path = File.join(wd, profile_rel_path)
          FileUtils.mkdir_p(File.dirname(profile_path))
          File.write(profile_path, 'new-profile-data')
          File.write(File.join(wd, 'match_version.txt'), '0.0.1')

          storage.working_directory = wd
          storage.save_changes!(files_to_commit: [profile_path])
        end

        expect(events).to eq([
                               [:delete, 1],
                               [:post, profile_rel_path],
                               [:delete, 2],
                               [:post, 'match_version.txt']
                             ])
      end
    end

    describe '#delete_files' do
      let(:file_names) do
        [
          'ABCDEFG/certs/development/ABCDEFG.cer',
          'ABCDEFG/certs/development/ABCDEFG.p12'
        ]
      end

      let(:secure_files) do
        file_names.map.with_index do |file_name, index|
          Match::Storage::GitLab::SecureFile.new(file: { id: index, name: file_name }, client: subject.gitlab_client)
        end
      end

      let(:files_to_delete) do
        file_names.map do |file_name|
          "#{working_directory}/#{file_name}"
        end
      end

      it 'deletes files with correct paths' do
        secure_files.each_with_index do |secure_file, index|
          expect(subject.gitlab_client).to receive(:find_file_by_name).with(file_names[index]).and_return(secure_file)
          expect(secure_file.file.name).to eq(file_names[index])
          expect(secure_file).to receive(:delete)
        end

        subject.delete_files(files_to_delete: files_to_delete)
      end
    end

    describe '#download' do
      let(:file_names) do
        [
          'ABCDEFG/certs/development/ABCDEFG.cer',
          'ABCDEFG/certs/development/ABCDEFG.p12'
        ]
      end

      let(:secure_files) do
        file_names.map.with_index do |file_name, index|
          Match::Storage::GitLab::SecureFile.new(file: { id: index, name: file_name }, client: subject.gitlab_client)
        end
      end

      it 'downloads to correct working directory' do
        expect(subject.gitlab_client).to receive(:files).and_return(secure_files)

        secure_files.each_with_index do |secure_file, index|
          expect(secure_file.file.name).to eq(file_names[index])
          expect(secure_file).to receive(:download).with(working_directory)
        end

        subject.download
      end
    end

    describe '#human_readable_description' do
      it 'returns the correct human readable description for the configured storage mode' do
        expect(subject.human_readable_description).to eq('GitLab Secure Files Storage [fake-project]')
      end
    end

    describe '#generate_matchfile_content' do
      it 'returns the correct match file contents for the configured storage mode and project path' do
        expect(FastlaneCore::UI).to receive(:input).once.and_return("fake-project")
        expect(FastlaneCore::UI).to receive(:input).once.and_return(nil)

        expect(subject.generate_matchfile_content).to eq('gitlab_project("fake-project")')
      end

      it 'returns the correct match file contents for the configured storage mode and project path and gitlab host' do
        expect(FastlaneCore::UI).to receive(:input).once.and_return("fake-project")
        expect(FastlaneCore::UI).to receive(:input).once.and_return("https://gitlab.example.com")

        expect(subject.generate_matchfile_content).to eq("gitlab_project(\"fake-project\")\ngitlab_host(\"https://gitlab.example.com\")")
      end
    end
  end

  describe 'Runner Configuration' do
    let(:available_options) { Match::Options.available_options }
    let(:base_options) {
      {
        storage_mode: 'gitlab_secure_files',
        gitlab_project: 'test/project',
        readonly: true,
        skip_provisioning_profiles: true,
        app_identifier: 'fake-app-identifier'
      }
    }
    let(:configuration) {
      FastlaneCore::Configuration.create(available_options, base_options)
    }
    let(:runner) {
      Match::Runner.new.run(configuration)
    }

    before do
      allow_any_instance_of(Match::Runner).to receive(:fetch_certificate)
      expect(Match::Storage::GitLab::Client).to receive_message_chain(:new, :prompt_for_access_token)
      expect(Match::Storage::GitLab::Client).to receive_message_chain(:new, :files).and_return([])
    end

    it 'allows the optional job_token param' do
      base_options[:job_token] = 'foo'

      expect(runner).to be true
      expect(configuration.fetch(:storage_mode)).to eq('gitlab_secure_files')
      expect(configuration.fetch(:job_token)).to eq('foo')
      expect(configuration.fetch(:private_token)).to be nil
    end

    it 'allows the optional private_token param' do
      base_options[:private_token] = 'bar'

      expect(runner).to be true
      expect(configuration.fetch(:storage_mode)).to eq('gitlab_secure_files')
      expect(configuration.fetch(:job_token)).to be nil
      expect(configuration.fetch(:private_token)).to eq('bar')
    end

    it 'uses the PRIVATE_TOKEN ENV variable when supplied' do
      stub_const('ENV', ENV.to_hash.merge('PRIVATE_TOKEN' => 'env-private'))

      expect(runner).to be true
      expect(configuration.fetch(:storage_mode)).to eq('gitlab_secure_files')
      expect(configuration.fetch(:job_token)).to be nil
      expect(configuration.fetch(:private_token)).to eq('env-private')
    end

    it 'uses the CI_JOB_TOKEN ENV variable when supplied' do
      stub_const('ENV', ENV.to_hash.merge('CI_JOB_TOKEN' => 'env-job'))

      expect(runner).to be true
      expect(configuration.fetch(:storage_mode)).to eq('gitlab_secure_files')
      expect(configuration.fetch(:job_token)).to eq('env-job')
      expect(configuration.fetch(:private_token)).to be nil
    end
  end
end

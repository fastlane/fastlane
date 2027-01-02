describe Match do
  describe Match::Storage::GitLab::Client do
    subject {
      described_class.new(
        api_v4_url: 'https://gitlab.example.com/api/v4',
        project_id: 'sample/project',
        private_token: 'abc123'
    )
    }

    let(:secure_files_url) { 'https://gitlab.example.com/api/v4/projects/sample%2Fproject/secure_files' }
    let(:list_url) { "#{secure_files_url}?per_page=100" }

    describe '#base_url' do
      it 'returns the expected base_url for the given configuration' do
        expect(subject.base_url).to eq('https://gitlab.example.com/api/v4/projects/sample%2Fproject/secure_files')
      end
    end

    describe '#authentication_key' do
      it 'returns the job_token header key if job_token defined' do
        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project',
          job_token: 'abc123'
        )
        expect(client.authentication_key).to eq('JOB-TOKEN')
      end

      it 'returns private_token header key if private_key defined and job_token is not defined' do
        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project',
          private_token: 'xyz123'
        )
        expect(client.authentication_key).to eq('PRIVATE-TOKEN')
      end

      it 'returns the job_token header key if both job_token and private_token are defined, and prints a warning to the logs' do
        expect_any_instance_of(FastlaneCore::Shell).to receive(:important).with("JOB_TOKEN and PRIVATE_TOKEN both defined, using JOB_TOKEN to execute this job.")

        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project',
          job_token: 'abc123',
          private_token: 'xyz123'
        )
        expect(client.authentication_key).to eq('JOB-TOKEN')
      end

      it 'returns nil if job_token and private_token are both undefined' do
        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project'
        )
        expect(client.authentication_key).to be_nil
      end
    end

    describe '#authentication_value' do
      it 'returns the job_token value if job_token defined' do
        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project',
          job_token: 'abc123'
        )
        expect(client.authentication_value).to eq('abc123')
      end

      it 'returns private_token value if private_key defined and job_token is not defined' do
        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project',
          private_token: 'xyz123'
        )
        expect(client.authentication_value).to eq('xyz123')
      end

      it 'returns the job_token value if both job_token and private_token are defined, and prints a warning to the logs' do
        expect_any_instance_of(FastlaneCore::Shell).to receive(:important).with("JOB_TOKEN and PRIVATE_TOKEN both defined, using JOB_TOKEN to execute this job.")

        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project',
          job_token: 'abc123',
          private_token: 'xyz123'
        )
        expect(client.authentication_value).to eq('abc123')
      end

      it 'returns nil if job_token and private_token are both undefined' do
        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project'
        )
        expect(client.authentication_value).to be_nil
      end
    end

    describe '#files' do
      it 'returns an array of secure files for a project' do
        response = [
          { id: 1, name: 'file1' },
          { id: 2, name: 'file2' }
        ].to_json

        stub_request(:get, /gitlab\.example\.com/).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 200, body: response)

        files = subject.files
        expect(files.count).to be(2)
        expect(files.first.file.name).to eq('file1')
      end

      it 'returns an empty array if there are results' do
        stub_request(:get, /gitlab\.example\.com/).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 200, body: [].to_json)

        expect(subject.files.count).to be(0)
      end

      it 'requests 100 files from the API' do
        stub_request(:get, /gitlab\.example\.com/).
          to_return(status: 200, body: [].to_json)

        files = subject.files

        assert_requested(:get, /gitlab\.example\.com/, query: "per_page=100")
      end

      it 'raises an exception for a non-json response' do
        stub_request(:get, /gitlab\.example\.com/).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 200, body: 'foo')

        expect { subject.files }.to raise_error(JSON::ParserError)
      end
    end

    describe '#upload_file' do
      it 'uploads a new file without sending a delete request and caches it' do
        stub_request(:get, list_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 200, body: [{ id: 1, name: 'other.cer' }].to_json)

        stub_request(:post, secure_files_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 201, body: { id: 2, name: 'TEAMID/certs/development/NEW.cer' }.to_json)

        Dir.mktmpdir do |dir|
          local_path = File.join(dir, 'NEW.cer')
          File.write(local_path, 'cert-content')

          subject.upload_file(local_path, 'TEAMID/certs/development/NEW.cer')
        end

        assert_not_requested(:delete, %r{gitlab\.example\.com/api/v4/projects/sample%2Fproject/secure_files/\d+})
        assert_requested(:post, secure_files_url, times: 1) do |req|
          req.body.include?('TEAMID/certs/development/NEW.cer') && req.body.include?('cert-content')
        end
        expect(subject.find_file_by_name('TEAMID/certs/development/NEW.cer').file.id).to eq(2)
        assert_requested(:get, list_url, times: 1)
      end

      it 'deletes an existing remote file before uploading and tracks the new ID across repeated updates' do
        target_name = 'TEAMID/profiles/appstore/AppStore_com.example.app.provisionprofile'
        request_order = []

        stub_request(:get, list_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return do
            request_order << :get
            { status: 200, body: [{ id: 10, name: target_name }].to_json }
          end

        stub_request(:delete, "#{secure_files_url}/10").
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return do
            request_order << [:delete, 10]
            { status: 204, body: '' }
          end

        stub_request(:delete, "#{secure_files_url}/11").
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return do
            request_order << [:delete, 11]
            { status: 204, body: '' }
          end

        next_id = 10
        stub_request(:post, secure_files_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return do
            request_order << :post
            next_id += 1
            { status: 201, body: { id: next_id, name: target_name }.to_json }
          end

        Dir.mktmpdir do |dir|
          local_path = File.join(dir, 'profile.provisionprofile')
          File.write(local_path, 'updated-profile')

          subject.upload_file(local_path, target_name)
          subject.upload_file(local_path, target_name)
        end

        expect(request_order).to eq([:get, [:delete, 10], :post, [:delete, 11], :post])
        expect(subject.find_file_by_name(target_name).file.id).to eq(12)
        assert_requested(:get, list_url, times: 1)
      end

      it 'invalidates the cached file list when the upload response has no JSON file payload' do
        stub_request(:get, list_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(
            { status: 200, body: [].to_json },
            { status: 200, body: [{ id: 99, name: 'foo.cer' }].to_json }
          )

        stub_request(:post, secure_files_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 201, body: '')

        Dir.mktmpdir do |dir|
          local_path = File.join(dir, 'foo.cer')
          File.write(local_path, 'cert')

          subject.upload_file(local_path, 'foo.cer')
        end

        expect(subject.find_file_by_name('foo.cer').file.id).to eq(99)
        assert_requested(:get, list_url, times: 2)
      end

      it 'invalidates the cached file list when the upload returns a non-fatal name-taken error' do
        stub_request(:get, list_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(
            { status: 200, body: [].to_json },
            { status: 200, body: [{ id: 77, name: 'raced.cer' }].to_json }
          )

        stub_request(:post, secure_files_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 400, body: { message: { name: ['has already been taken'] } }.to_json)

        expect(UI).to receive(:error).with(/raced\.cer already exists/)

        Dir.mktmpdir do |dir|
          local_path = File.join(dir, 'raced.cer')
          File.write(local_path, 'cert')

          subject.upload_file(local_path, 'raced.cer')
        end

        expect(subject.find_file_by_name('raced.cer').file.id).to eq(77)
        assert_requested(:get, list_url, times: 2)
      end

      it 'does not delete the remote file when the local file cannot be opened' do
        stub_request(:get, list_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 200, body: [{ id: 42, name: 'existing.cer' }].to_json)

        subject.files

        Dir.mktmpdir do |dir|
          missing_path = File.join(dir, 'missing.cer')

          expect { subject.upload_file(missing_path, 'existing.cer') }.to raise_error(Errno::ENOENT)
        end

        assert_not_requested(:delete, "#{secure_files_url}/42")
        assert_not_requested(:post, secure_files_url)
      end

      it 'does not upload or evict the cached entry when deleting the existing file fails' do
        stub_request(:get, list_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 200, body: [{ id: 42, name: 'existing.cer' }].to_json)

        stub_request(:delete, "#{secure_files_url}/42").
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 500, body: 'server error')

        Dir.mktmpdir do |dir|
          local_path = File.join(dir, 'existing.cer')
          File.write(local_path, 'cert')

          expect { subject.upload_file(local_path, 'existing.cer') }.to raise_error(FastlaneCore::Interface::FastlaneError, /500: server error/)
        end

        assert_not_requested(:post, secure_files_url)
        expect(subject.find_file_by_name('existing.cer').file.id).to eq(42)
      end
    end

    describe '#delete_file' do
      it 'removes the deleted file from the cached files list' do
        stub_request(:get, list_url).
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 200, body: [{ id: 1, name: 'a.cer' }, { id: 2, name: 'b.cer' }].to_json)

        stub_request(:delete, "#{secure_files_url}/1").
          with(headers: { 'PRIVATE-TOKEN' => 'abc123' }).
          to_return(status: 204, body: '')

        subject.find_file_by_name('a.cer').delete

        expect(subject.find_file_by_name('a.cer')).to be_nil
        expect(subject.find_file_by_name('b.cer').file.id).to eq(2)
        assert_requested(:get, list_url, times: 1)
      end
    end

    describe '#prompt_for_access_token' do
      it 'prompts the users for an access token if authentication is not supplied' do
        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project'
        )
        expect(UI).to receive(:input).with('Please supply a GitLab personal or project access token: ')
        client.prompt_for_access_token
      end

      it 'does not prompt the user for an access token when a job token is supplied' do
        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project',
          job_token: 'abc123'
        )
        expect(UI).not_to receive(:input)
        client.prompt_for_access_token
      end

      it 'does not prompt the user for an access token when a private token is supplied' do
        client = described_class.new(
          api_v4_url: 'https://gitlab.example.com/api/v4',
          project_id: 'sample/project',
          private_token: 'xyz123'
        )
        expect(UI).not_to receive(:input)
        client.prompt_for_access_token
      end
    end

    def error_response_formatter(string, file = nil)
      if file
        "GitLab storage error: #{string} (File: #{file}, API: https://gitlab.example.com/api/v4)"
      else
        "GitLab storage error: #{string} (API: https://gitlab.example.com/api/v4)"
      end
    end

    describe '#handle_response_error' do
      it 'returns a non-fatal error message when the file name has already been taken' do
        expected_error = "foo already exists in GitLab project sample/project, file not uploaded"
        expected_error_type = :error

        response_body = { message: { name: ["has already been taken" ] } }.to_json
        response = OpenStruct.new(code: "400", body: response_body)
        target_file = 'foo'

        expect(UI).to receive(expected_error_type).with(error_response_formatter(expected_error, target_file))

        subject.handle_response_error(response, target_file)
      end

      it 'returns a fatal error message when an unexpected JSON response is supplied with a target file' do
        expected_error = "500: {\"message\":{\"bar\":\"baz\"}}"
        expected_error_type = :user_error!

        response_body = { message: { bar: "baz" } }.to_json
        response = OpenStruct.new(code: "500", body: response_body)
        target_file = 'foo'

        expect(UI).to receive(expected_error_type).with(error_response_formatter(expected_error, target_file))

        subject.handle_response_error(response, target_file)
      end

      it 'returns a fatal error message when an unexpected JSON response is supplied without a target file' do
        expected_error = "500: {\"message\":{\"bar\":\"baz\"}}"
        expected_error_type = :user_error!

        response_body = { message: { bar: "baz" } }.to_json
        response = OpenStruct.new(code: "500", body: response_body)
        target_file = 'foo'

        expect(UI).to receive(expected_error_type).with(error_response_formatter(expected_error))

        subject.handle_response_error(response)
      end

      it 'returns a fatal error message when a non-JSON response is supplied with a target file' do
        expected_error = "500: a generic error message"
        expected_error_type = :user_error!

        response = OpenStruct.new(code: "500", body: "a generic error message")
        target_file = 'foo'

        expect(UI).to receive(expected_error_type).with(error_response_formatter(expected_error, target_file))

        subject.handle_response_error(response, target_file)
      end

      it 'returns a fatal error message when a non-JSON response is supplied without a target file' do
        expected_error = "500: a generic error message"
        expected_error_type = :user_error!

        response = OpenStruct.new(code: "500", body: "a generic error message")
        target_file = 'foo'

        expect(UI).to receive(expected_error_type).with(error_response_formatter(expected_error))

        subject.handle_response_error(response)
      end

    end
  end
end

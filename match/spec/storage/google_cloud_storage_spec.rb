describe Match::Storage::GoogleCloudStorage do
  # Waits until `count` transfers are in progress, which never happens when they run one at a time.
  def wait_for_each_other(in_flight, count)
    in_flight << Thread.current
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    sleep(0.01) while in_flight.size < count && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
    raise("only #{in_flight.size} of #{count} transfers ran at the same time") if in_flight.size < count
  end

  describe '#download' do
    # Skips initialize, which logs in to Google Cloud.
    subject { described_class.allocate }
    let(:bucket) { double('Google::Cloud::Storage::Bucket', files: listing(*pages)) }

    def remote_file(name)
      double('Google::Cloud::Storage::File', name: name).tap do |file|
        allow(file).to receive(:download) { |path| File.write(path, name) }
      end
    end

    # A listing as the Google Cloud gem returns it: one page, which fetches the next one when asked.
    def listing(page, *next_pages)
      Google::Cloud::Storage::File::List.new(page).tap do |list|
        allow(list).to receive(:next?).and_return(!next_pages.empty?)
        allow(list).to receive(:next) { listing(*next_pages) }
      end
    end

    around do |example|
      Dir.mktmpdir do |dir|
        @parent = dir
        @working_directory = File.join(dir, 'wd')
        Dir.mkdir(@working_directory)
        example.run
      end
    end

    before do
      allow(Dir).to receive(:mktmpdir).and_return(@working_directory)
      allow(subject).to receive(:bucket).and_return(bucket)
    end

    context 'with names inside the working directory' do
      let(:pages) { [[remote_file('TEAMID/certs/distribution/CERTID.p12')]] }

      it 'downloads them there' do
        subject.download

        expect(File.read(File.join(@working_directory, 'TEAMID/certs/distribution/CERTID.p12'))).to eq('TEAMID/certs/distribution/CERTID.p12')
      end
    end

    context 'with a listing of two pages' do
      let(:pages) { [[remote_file('TEAMID/certs/distribution/CERTID.p12')], [remote_file('TEAMID/profiles/appstore/AppStore_com.example.app.mobileprovision')]] }

      it 'downloads the files of every page' do
        subject.download

        expect(File.exist?(File.join(@working_directory, 'TEAMID/certs/distribution/CERTID.p12'))).to be(true)
        expect(File.exist?(File.join(@working_directory, 'TEAMID/profiles/appstore/AppStore_com.example.app.mobileprovision'))).to be(true)
      end
    end

    context 'with folders created in the Google Cloud console' do
      let(:folders) { [remote_file('TEAMID/'), remote_file('TEAMID/certs/')] }
      let(:pages) { [[*folders, remote_file('TEAMID/certs/distribution/CERTID.p12')]] }

      it 'downloads the files and skips the folders' do
        folders.each { |folder| expect(folder).not_to receive(:download) }

        subject.download

        expect(File.read(File.join(@working_directory, 'TEAMID/certs/distribution/CERTID.p12'))).to eq('TEAMID/certs/distribution/CERTID.p12')
      end
    end

    context 'with two threads' do
      let(:pages) { [[remote_file('TEAMID/certs/distribution/CERTID.p12'), remote_file('TEAMID/certs/development/CERTID.p12')]] }

      before { stub_const('FastlaneCore::QueueWorker::NUMBER_OF_THREADS', 2) }

      it 'downloads the files at the same time' do
        in_flight = Queue.new
        pages.flatten.each do |file|
          allow(file).to receive(:download) do |path|
            wait_for_each_other(in_flight, 2)
            File.write(path, file.name)
          end
        end

        subject.download

        expect(File.exist?(File.join(@working_directory, 'TEAMID/certs/distribution/CERTID.p12'))).to be(true)
        expect(File.exist?(File.join(@working_directory, 'TEAMID/certs/development/CERTID.p12'))).to be(true)
      end
    end

    context 'with a name that resolves outside the working directory' do
      let(:pages) { [[remote_file('TEAMID/../../outside.p12')]] }

      it 'fails without writing it' do
        expect { subject.download }.to raise_error(FastlaneCore::Interface::FastlaneError, /Refusing to download/)
        expect(File.exist?(File.join(@parent, 'outside.p12'))).to be(false)
      end
    end
  end

  describe 'with two threads' do
    # Skips initialize, which logs in to Google Cloud.
    subject { described_class.allocate }
    let(:bucket) { double('Google::Cloud::Storage::Bucket') }
    let(:local_files) { ['/wd/TEAMID/certs/distribution/CERTID.p12', '/wd/TEAMID/certs/development/CERTID.p12'] }
    let(:in_flight) { Queue.new }

    before do
      stub_const('FastlaneCore::QueueWorker::NUMBER_OF_THREADS', 2)
      subject.working_directory = '/wd'
      expect(subject).to receive(:bucket).once.and_return(bucket)
    end

    it 'uploads the files at the same time' do
      uploaded = Queue.new
      allow(bucket).to receive(:create_file) do |local_path, remote_path|
        wait_for_each_other(in_flight, 2)
        uploaded << [local_path, remote_path]
      end

      subject.upload_files(files_to_upload: local_files)

      expect(Array.new(uploaded.size) { uploaded.pop }).to contain_exactly(
        [local_files[0], 'TEAMID/certs/distribution/CERTID.p12'],
        [local_files[1], 'TEAMID/certs/development/CERTID.p12']
      )
    end

    it 'deletes the files at the same time' do
      deleted = Queue.new
      allow(bucket).to receive(:file) do |remote_path|
        double('Google::Cloud::Storage::File').tap do |file|
          allow(file).to receive(:delete) do
            wait_for_each_other(in_flight, 2)
            deleted << remote_path
          end
        end
      end

      subject.delete_files(files_to_delete: local_files)

      expect(Array.new(deleted.size) { deleted.pop }).to contain_exactly('TEAMID/certs/distribution/CERTID.p12', 'TEAMID/certs/development/CERTID.p12')
    end
  end
end

describe Match::Storage::GoogleCloudStorage do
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

    context 'with a name that resolves outside the working directory' do
      let(:pages) { [[remote_file('TEAMID/../../outside.p12')]] }

      it 'fails without writing it' do
        expect { subject.download }.to raise_error(FastlaneCore::Interface::FastlaneError, /Refusing to download/)
        expect(File.exist?(File.join(@parent, 'outside.p12'))).to be(false)
      end
    end
  end
end

describe Spaceship::UploadFile do
  describe '.remove_alpha_channel' do
    let(:original) { File.join('fastlane', 'spec', 'fixtures', 'screenshots', 'screenshot1.png') }

    around do |example|
      Dir.mktmpdir("upload_file_spec-") do |dir|
        @tmpdir = dir
        FastlaneSpec::Env.with_env_values('TMPDIR' => dir) { example.run }
      end
    end

    before do
      allow(described_class).to receive(:mac?).and_return(false)
    end

    it 'copies the image into a fresh temporary directory' do
      copy = described_class.remove_alpha_channel(original)

      expect(copy).to start_with(@tmpdir)
      expect(copy).not_to eq(File.join(@tmpdir, "#{Digest::MD5.hexdigest(original)}.png"))
      expect(File.basename(copy)).to eq('screenshot1.png')
      expect(File.binread(copy)).to eq(File.binread(original))
    end

    context 'when running on macOS' do
      before do
        allow(described_class).to receive(:mac?).and_return(true)
      end

      it 'converts the copy to bmp and back to png via sips' do
        ok = instance_double(Process::Status, success?: true)
        expect(Open3).to receive(:capture2e).with('sips', '-s', 'format', 'bmp', start_with(@tmpdir)).ordered.and_return(["", ok])
        expect(Open3).to receive(:capture2e).with('sips', '-s', 'format', 'png', start_with(@tmpdir)).ordered.and_return(["", ok])

        copy = described_class.remove_alpha_channel(original)

        expect(copy).to start_with(@tmpdir)
        expect(File.basename(copy)).to eq('screenshot1.png')
      end

      it 'raises when the first sips conversion fails and skips the second call' do
        failed = instance_double(Process::Status, success?: false)
        expect(Open3).to receive(:capture2e)
          .with('sips', '-s', 'format', 'bmp', start_with(@tmpdir))
          .and_return(["Error: Cannot extract image from file.\nError 13: an unknown error occurred\n", failed])
        expect(Open3).not_to receive(:capture2e).with('sips', '-s', 'format', 'png', anything)

        expect do
          described_class.remove_alpha_channel(original)
        end.to raise_error(RuntimeError, /Failed to convert '#{Regexp.escape(original)}' to bmp via sips: Error: Cannot extract image from file\./)
      end

      it 'raises when the second sips conversion fails' do
        ok = instance_double(Process::Status, success?: true)
        failed = instance_double(Process::Status, success?: false)
        expect(Open3).to receive(:capture2e).with('sips', '-s', 'format', 'bmp', start_with(@tmpdir)).ordered.and_return(["", ok])
        expect(Open3).to receive(:capture2e)
          .with('sips', '-s', 'format', 'png', start_with(@tmpdir))
          .ordered
          .and_return(["Error 13: an unknown error occurred\n", failed])

        expect do
          described_class.remove_alpha_channel(original)
        end.to raise_error(RuntimeError, /Failed to convert '#{Regexp.escape(original)}' to png via sips: Error 13: an unknown error occurred/)
      end
    end
  end
end

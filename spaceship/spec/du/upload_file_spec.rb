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
        expect(FastlaneCore::CommandExecutor).to receive(:run).with('sips', '-s', 'format', 'bmp', start_with(@tmpdir), print_command: false).ordered.and_return('')
        expect(FastlaneCore::CommandExecutor).to receive(:run).with('sips', '-s', 'format', 'png', start_with(@tmpdir), print_command: false).ordered.and_return('')

        copy = described_class.remove_alpha_channel(original)

        expect(copy).to start_with(@tmpdir)
        expect(File.basename(copy)).to eq('screenshot1.png')
      end

      it 'passes paths containing apostrophes as a separate argument' do
        source = File.join(@tmpdir, "user's screenshot.png")
        FileUtils.copy(original, source)

        expect(FastlaneCore::CommandExecutor).to receive(:run).with('sips', '-s', 'format', 'bmp', end_with("user's screenshot.png"), print_command: false).ordered.and_return('')
        expect(FastlaneCore::CommandExecutor).to receive(:run).with('sips', '-s', 'format', 'png', end_with("user's screenshot.png"), print_command: false).ordered.and_return('')

        copy = described_class.remove_alpha_channel(source)

        expect(copy).to start_with(@tmpdir)
        expect(File.basename(copy)).to eq("user's screenshot.png")
      end

      it 'raises when the first sips conversion fails and skips the second call' do
        expect(FastlaneCore::CommandExecutor).to receive(:run)
          .with('sips', '-s', 'format', 'bmp', start_with(@tmpdir), print_command: false)
          .and_raise(FastlaneCore::Interface::FastlaneError.new.exception("`sips -s format bmp` failed with exit status 13:\nError: Cannot extract image from file.\nError 13: an unknown error occurred\n"))
        expect(FastlaneCore::CommandExecutor).not_to receive(:run).with('sips', '-s', 'format', 'png', any_args)

        expect do
          described_class.remove_alpha_channel(original)
        end.to raise_error(FastlaneCore::Interface::FastlaneError, /Error: Cannot extract image from file\./)
      end

      it 'raises when the second sips conversion fails' do
        expect(FastlaneCore::CommandExecutor).to receive(:run).with('sips', '-s', 'format', 'bmp', start_with(@tmpdir), print_command: false).ordered.and_return('')
        expect(FastlaneCore::CommandExecutor).to receive(:run)
          .with('sips', '-s', 'format', 'png', start_with(@tmpdir), print_command: false)
          .ordered
          .and_raise(FastlaneCore::Interface::FastlaneError.new.exception("`sips -s format png` failed with exit status 13:\nError 13: an unknown error occurred\n"))

        expect do
          described_class.remove_alpha_channel(original)
        end.to raise_error(FastlaneCore::Interface::FastlaneError, /Error 13: an unknown error occurred/)
      end
    end
  end
end

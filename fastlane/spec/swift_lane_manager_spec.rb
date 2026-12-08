describe Fastlane::SwiftLaneManager do
  describe '.cruise_lane' do
    it 'measures the lane duration with the monotonic clock when the wall clock jumps' do
      wall_time = Time.at(1000)
      allow(Time).to receive(:now) { wall_time }
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(0.0, 360.0)

      socket_values = { ready: true, exit_reason: :success, exception: nil }
      socket_thread = double('socket thread', value: nil)
      allow(socket_thread).to receive(:[]) { |key| socket_values[key] }
      allow(described_class).to receive(:ensure_runner_built!)
      allow(described_class).to receive(:warn_if_runner_outdated)
      allow(described_class).to receive(:runner_sends_token?).and_return(true)
      allow(described_class).to receive(:start_socket_thread).and_return(socket_thread)
      allow(described_class).to receive(:cruise_swift_lane_in_thread) { wall_time = Time.at(500) }
      expect(described_class).to receive(:finish_fastlane).with(nil, 6, nil, skip_message: false)

      described_class.cruise_lane('empty', nil, disable_runner_upgrades: true)
    end
  end

  describe '.ensure_runner_built!' do
    let(:built_at) { Time.now - 3600 }

    around do |example|
      Dir.mktmpdir do |dir|
        @folder = dir
        FileUtils.mkdir_p(File.join(dir, 'swift'))
        example.run
      end
    end

    before do
      allow(FastlaneCore::FastlaneFolder).to receive(:path).and_return(@folder)
      allow(described_class).to receive(:link_user_configs_to_project).and_return(false)
    end

    # Creates the file with this modification time
    def file(relative_path, modified_at)
      path = File.join(@folder, relative_path)
      FileUtils.touch(path)
      File.utime(modified_at, modified_at, path)
    end

    def build_runner(runner_files_modified_at:, fastfile_modified_at: built_at - 60)
      file('FastlaneRunner', built_at)
      file('Fastfile.swift', fastfile_modified_at)
      file('swift/RubyCommandable.swift', runner_files_modified_at)
      file('swift/Gymfile.swift', built_at - 60)
    end

    it 'does not rebuild a runner newer than all its sources' do
      build_runner(runner_files_modified_at: built_at - 60)
      expect(described_class).not_to receive(:build_runner!)

      described_class.ensure_runner_built!
    end

    it 'rebuilds the runner when the Fastfile changed' do
      build_runner(runner_files_modified_at: built_at - 60, fastfile_modified_at: built_at + 60)
      expect(described_class).to receive(:build_runner!)

      described_class.ensure_runner_built!
    end

    it 'rebuilds the runner when one of its own files changed, as after pulling an upgraded runner' do
      build_runner(runner_files_modified_at: built_at + 60)
      expect(described_class).to receive(:build_runner!)

      described_class.ensure_runner_built!
    end
  end

  describe '.warn_if_runner_outdated' do
    let(:runner) { Tempfile.new('FastlaneRunner') }

    before { allow(FastlaneCore::FastlaneFolder).to receive(:swift_runner_path).and_return(runner.path) }
    after { runner.close! }

    # A built runner: machine code around the marker main.swift compiles in
    def build_runner(marker)
      File.binwrite(runner.path, "\xCF\xFA\xED\xFE\x00#{marker}\x00\x90".b)
    end

    it 'warns about a runner from before the protocol version' do
      build_runner('')
      expect(FastlaneCore::UI).to receive(:important).with(/FastlaneRunner is outdated/)

      described_class.warn_if_runner_outdated
    end

    it 'does not warn about a runner with the current protocol version' do
      build_runner("FastlaneRunnerProtocolVersion [#{described_class::RUNNER_PROTOCOL_VERSION}]")
      expect(FastlaneCore::UI).not_to receive(:important)

      described_class.warn_if_runner_outdated
    end

    it 'reads the protocol version that main.swift compiles in' do
      main = File.read(File.expand_path('../swift/main.swift', __dir__))
      expect(main[described_class::RUNNER_PROTOCOL_VERSION_REGEX, 1].to_i).to be == described_class::RUNNER_PROTOCOL_VERSION
    end
  end

  # The runner is run through /bin/sh
  describe '.cruise_swift_lane_in_thread', unless: FastlaneCore::Helper.windows? do
    around do |example|
      Dir.mktmpdir('runner') do |dir|
        @dir = dir
        example.run
      end
    end

    # A runner that records the arguments it received, one per line, run by a shell as sh does on a real run
    def run_lane(lane, parameters)
      runner = File.join(@dir, 'FastlaneRunner')
      args_file = File.join(@dir, 'args')
      File.write(runner, "#!/bin/sh\nprintf '%s\\n' \"$@\" > #{args_file.shellescape}\n")
      File.chmod(0o700, runner)
      allow(FastlaneCore::FastlaneFolder).to receive(:swift_runner_path).and_return(runner)
      allow(Fastlane::Actions).to receive(:sh) { |command| `/bin/sh -c #{command.shellescape}` }

      described_class.cruise_swift_lane_in_thread(lane, parameters, 2000, File.join(@dir, 'token file')).join
      File.read(args_file).lines(chomp: true)
    end

    it 'passes each option value to the runner as one argument, as written' do
      args = run_lane('beta', { branch: 'feature/x y;"$(true)"`true`' })

      expect(args).to eq(['lane', 'beta', 'branch', 'feature/x y;"$(true)"`true`', 'swiftServerPort', '2000', 'swiftServerTokenFile', File.join(@dir, 'token file')])
    end

    it 'passes the lane name and option values as written in verbose mode' do
      allow(FastlaneCore::Globals).to receive(:verbose?).and_return(true)

      args = run_lane('beta lane', { notes: "it's; done" })

      expect(args.first(4)).to eq(['lane', 'beta lane', 'notes', "it's; done"])
    end
  end
end

require 'screengrab/commands_generator'
require 'tmpdir'

describe Screengrab::CommandsGenerator do
  let(:available_options) { Screengrab::Options.available_options }

  describe ":run option handling" do
    def expect_runner_run_with(android_home)
      allow(Screengrab::DetectValues).to receive(:set_additional_default_values)
      expect(Screengrab::AndroidEnvironment).to receive(:new).with(android_home, nil)
      allow(Screengrab::DependencyChecker).to receive(:check)
      expect(Screengrab::Runner).to receive_message_chain(:new, :run)
    end

    it "can use the android_home short flag from tool options" do
      # leaving out the command name defaults to 'run'
      stub_commander_runner_args(['-n', 'home/path'])

      expect_runner_run_with('home/path')

      Screengrab::CommandsGenerator.start
    end

    it "can use the output_directory flag from tool options" do
      # leaving out the command name defaults to 'run'
      stub_commander_runner_args(['-n', 'home/path', '--output_directory', 'output/dir'])

      expect_runner_run_with('home/path')

      Screengrab::CommandsGenerator.start

      expect(Screengrab.config[:output_directory]).to eq('output/dir')
    end
  end

  describe ":run with report_only" do
    it "writes screenshots.html from output_directory without the package name or Android SDK" do
      Dir.mktmpdir do |dir|
        folder = File.join(dir, "en-US", "images", "phoneScreenshots")
        FileUtils.mkdir_p(folder)
        File.write(File.join(folder, "01Main.png"), "")
        stub_commander_runner_args(['--report_only', '--output_directory', dir, '--skip_open_summary'])

        expect(Screengrab::DependencyChecker).not_to receive(:check)

        Screengrab::CommandsGenerator.start

        expect(File.read(File.join(dir, "screenshots.html"))).to include("en-US/images/phoneScreenshots/01Main.png")
      end
    end

    it "writes screenshots.html when the APK paths from the command line do not exist" do
      Dir.mktmpdir do |dir|
        folder = File.join(dir, "en-US", "images", "phoneScreenshots")
        FileUtils.mkdir_p(folder)
        File.write(File.join(folder, "01Main.png"), "")
        missing_app_apk = File.join(dir, "missing-app.apk")
        missing_tests_apk = File.join(dir, "missing-tests.apk")
        stub_commander_runner_args(['--report_only', '--output_directory', dir, '--skip_open_summary', '--app_apk_path', missing_app_apk, '--tests_apk_path', missing_tests_apk])

        expect(Screengrab::DependencyChecker).not_to receive(:check)

        Screengrab::CommandsGenerator.start

        expect(File.read(File.join(dir, "screenshots.html"))).to include("en-US/images/phoneScreenshots/01Main.png")
      end
    end

    it "writes screenshots.html when the APK paths from the Screengrabfile do not exist" do
      Dir.mktmpdir do |dir|
        folder = File.join(dir, "en-US", "images", "phoneScreenshots")
        FileUtils.mkdir_p(folder)
        File.write(File.join(folder, "01Main.png"), "")
        File.write(File.join(dir, "Screengrabfile"), <<~RUBY)
          app_apk_path '#{File.join(dir, 'missing-app.apk')}'
          tests_apk_path '#{File.join(dir, 'missing-tests.apk')}'
        RUBY
        stub_commander_runner_args(['--report_only', '--output_directory', dir, '--skip_open_summary'])

        expect(Screengrab::DependencyChecker).not_to receive(:check)

        Dir.chdir(dir) do
          Screengrab::CommandsGenerator.start
        end

        expect(File.read(File.join(dir, "screenshots.html"))).to include("en-US/images/phoneScreenshots/01Main.png")
      end
    end
  end

  # :init is not tested here because it does not use any tool options
end

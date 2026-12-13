require 'deliver/commands_generator'
require 'deliver/setup'

describe Deliver::CommandsGenerator do
  def expect_runner_run_with(expected_options)
    fake_runner = +"runner"
    expect_runner_new_with(expected_options).and_return(fake_runner)
    expect(fake_runner).to receive(:run)
  end

  def expect_runner_new_with(expected_options)
    expect(Deliver::Runner).to receive(:new) do |actual_options|
      expect(expected_options._values).to eq(actual_options._values)
    end
  end

  describe ":run option handling" do
    it "can use the username short flag from tool options" do
      # leaving out the command name defaults to 'run'
      stub_commander_runner_args(['--description', '{"en-US": "My description"}', '-u', 'me@it.com'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        description: { "en-US" => "My description" },
        username: 'me@it.com'
      })

      expect_runner_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end

    it "can use the app_identifier flag from tool options" do
      # leaving out the command name defaults to 'run'
      stub_commander_runner_args(['--description', '{"en-US": "My description"}', '--app_identifier', 'abcd'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        description: { "en-US" => "My description" },
        app_identifier: 'abcd'
      })

      expect_runner_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end
  end

  describe ":submit_build option handling" do
    it "can use the username short flag from tool options" do
      stub_commander_runner_args(['submit_build', '--description', '{"en-US": "My description"}', '-u', 'me@it.com'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        description: { "en-US" => "My description" },
        username: 'me@it.com',
        submit_for_review: true,
        build_number: 'latest'
      })

      expect_runner_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end

    it "can use the app_identifier flag from tool options" do
      stub_commander_runner_args(['submit_build', '--description', '{"en-US": "My description"}', '--app_identifier', 'abcd'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        description: { "en-US" => "My description" },
        app_identifier: 'abcd',
        submit_for_review: true,
        build_number: 'latest'
      })

      expect_runner_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end
  end

  describe ":init option handling" do
    def expect_setup_run_with(expected_options)
      fake_setup = +"setup"
      expect(Deliver::Setup).to receive(:new).and_return(fake_setup)
      expect(fake_setup).to receive(:run) do |actual_options|
        expect(expected_options._values).to eq(actual_options._values)
      end
    end

    it "can use the username short flag from tool options" do
      stub_commander_runner_args(['init', '--description', '{"en-US": "My description"}', '-u', 'me@it.com'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        description: { "en-US" => "My description" },
        username: 'me@it.com',
        run_precheck_before_submit: false
      })

      expect_runner_new_with(expected_options)
      expect_setup_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end

    it "can use the app_identifier flag from tool options" do
      stub_commander_runner_args(['init', '--description', '{"en-US": "My description"}', '--app_identifier', 'abcd'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        description: { "en-US" => "My description" },
        app_identifier: 'abcd',
        run_precheck_before_submit: false
      })

      expect_runner_new_with(expected_options)
      expect_setup_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end
  end

  describe ":generate_summary option handling" do
    def expect_generate_summary_run_with(expected_options)
      fake_generate_summary = +"generate_summary"
      expect(Deliver::GenerateSummary).to receive(:new).and_return(fake_generate_summary)
      expect(fake_generate_summary).to receive(:run) do |actual_options|
        expect(expected_options._values).to eq(actual_options._values)
      end
    end

    it "can use the username short flag from tool options" do
      stub_commander_runner_args(['generate_summary', '-u', 'me@it.com', '-f', 'true'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        username: 'me@it.com',
        force: true
      })

      expect_runner_new_with(expected_options)
      expect_generate_summary_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end

    it "can use the app_identifier flag from tool options" do
      stub_commander_runner_args(['generate_summary', '--app_identifier', 'abcd', '-f', 'true'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        app_identifier: 'abcd',
        force: true
      })

      expect_runner_new_with(expected_options)
      expect_generate_summary_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end

    it "opens the report with its path as one argument" do
      stub_commander_runner_args(['generate_summary', '--app_identifier', 'abcd'])
      html_path = "/Users/me/Kaldi's Kafe/fastlane/Preview.html"

      allow(Deliver::Runner).to receive(:new)
      expect(Deliver::GenerateSummary).to receive(:new).and_return(double(run: html_path))
      expect_any_instance_of(Deliver::CommandsGenerator).to receive(:system).with("open", html_path)

      Deliver::CommandsGenerator.start
    end
  end

  describe ":download_screenshots option handling" do
    def expect_download_screenshots_run_with(expected_options)
      expect(Deliver::DownloadScreenshots).to receive(:run) do |actual_options, screenshots_path|
        expect(expected_options._values).to eq(actual_options._values)
        expect(screenshots_path).to eq('screenshots/path')
      end
    end

    it "can use the username short flag from tool options" do
      stub_commander_runner_args(['download_screenshots', '-u', 'me@it.com', '-w', 'screenshots/path'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        username: 'me@it.com',
        screenshots_path: 'screenshots/path'
      })

      expect_runner_new_with(expected_options)
      expect_download_screenshots_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end

    it "can use the app_identifier flag from tool options" do
      stub_commander_runner_args(['download_screenshots', '--app_identifier', 'abcd', '-w', 'screenshots/path'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        app_identifier: 'abcd',
        screenshots_path: 'screenshots/path'
      })

      expect_runner_new_with(expected_options)
      expect_download_screenshots_run_with(expected_options)

      Deliver::CommandsGenerator.start
    end
  end

  describe ":download_metadata option handling" do
    let(:latest_version) do
      double('version',
             version_string: "1.0.0")
    end

    it "can use the app_identifier flag from tool options" do
      stub_commander_runner_args(['download_metadata', '--app_identifier', 'abcd', '-m', 'metadata/path', '--force'])

      expected_options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
        app_identifier: 'abcd',
        metadata_path: 'metadata/path',
        force: true
      })

      fake_app = +"fake_app"
      expect(fake_app).to receive(:get_latest_app_store_version).and_return(latest_version)

      expect(Deliver::Runner).to receive(:new) do |actual_options|
        expect(expected_options._values).to eq(actual_options._values)
        # ugly workaround to do the work that DetectValues would normally do
        Deliver.cache[:app] = fake_app
      end

      fake_setup = +"fake_setup"
      expect(Deliver::Setup).to receive(:new).and_return(fake_setup)
      expect(fake_setup).to receive(:generate_metadata_files) do |app, version, metadata_path|
        expect(app).to eq(fake_app)
        expect(version).to eq(latest_version)
        expect(metadata_path).to eq('metadata/path')
      end

      Deliver::CommandsGenerator.start
    end

    it "downloads the live version with use_live_version" do
      stub_commander_runner_args(['download_metadata', '--app_identifier', 'abcd', '-m', 'metadata/path', '--force', '--use_live_version', 'true'])
      live_version = double('live version', version_string: "0.9.0")

      fake_app = +"fake_app"
      allow(fake_app).to receive(:get_latest_app_store_version).and_return(latest_version)
      expect(fake_app).to receive(:get_live_app_store_version).and_return(live_version)
      expect(Deliver::Runner).to receive(:new) { Deliver.cache[:app] = fake_app }

      fake_setup = +"fake_setup"
      expect(Deliver::Setup).to receive(:new).and_return(fake_setup)
      expect(fake_setup).to receive(:generate_metadata_files) do |app, version|
        expect(version).to eq(live_version)
      end

      Deliver::CommandsGenerator.start
    end

    it "fails clearly with use_live_version when there is no live version" do
      stub_commander_runner_args(['download_metadata', '--app_identifier', 'abcd', '-m', 'metadata/path', '--force', '--use_live_version', 'true'])

      fake_app = +"fake_app"
      allow(fake_app).to receive(:get_latest_app_store_version).and_return(latest_version)
      expect(fake_app).to receive(:get_live_app_store_version).and_return(nil)
      expect(Deliver::Runner).to receive(:new) { Deliver.cache[:app] = fake_app }
      expect(Deliver::Setup).not_to receive(:new)

      expect do
        Deliver::CommandsGenerator.start
      end.to raise_error(SystemExit, /Could not find a live version on App Store Connect/)
    end

    it "fails clearly when the platform has no version at all" do
      stub_commander_runner_args(['download_metadata', '--app_identifier', 'abcd', '-m', 'metadata/path', '--force', '--platform', 'xros'])

      fake_app = +"fake_app"
      expect(fake_app).to receive(:get_latest_app_store_version).with(platform: Spaceship::ConnectAPI::Platform::VISION_OS).and_return(nil)
      expect(Deliver::Runner).to receive(:new) { Deliver.cache[:app] = fake_app }
      expect(Deliver::Setup).not_to receive(:new)

      expect do
        Deliver::CommandsGenerator.start
      end.to raise_error(SystemExit, /Could not find any version of the app for platform 'xros' on App Store Connect/)
    end

    it "says why it does not download when it cannot overwrite" do
      stub_commander_runner_args(['download_metadata', '--app_identifier', 'abcd', '-m', 'metadata/path'])
      allow(FastlaneCore::UI).to receive(:interactive?).and_return(false)
      allow(FastlaneCore::UI).to receive(:message)

      expect(Deliver::Runner).to receive(:new)
      expect(FastlaneCore::UI).to receive(:message).with("Will not overwrite existing metadata (answered no, or tty not detected). To override: use --force option")
      expect(Deliver::Setup).not_to receive(:new)

      Deliver::CommandsGenerator.start
    end

    describe "force overwriting metadata" do
      it "forces overwriting metadata if force is set" do
        options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
          force: true
        })
        expect(Deliver::CommandsGenerator.force_overwrite_metadata?(options, "an/ignored/path")).to be_truthy
      end

      it "forces overwriting metadata if DELIVER_FORCE_OVERWRITE is set" do
        FastlaneSpec::Env.with_env_values('DELIVER_FORCE_OVERWRITE' => '1') do
          expect(Deliver::CommandsGenerator.force_overwrite_metadata?({}, "an/ignored/path")).to be_truthy
        end
      end

      it "does not force overwriting metadata if DELIVER_FORCE_OVERWRITE is false" do
        expect(UI).to receive(:interactive?).and_return(false)
        FastlaneSpec::Env.with_env_values('DELIVER_FORCE_OVERWRITE' => 'false') do
          expect(Deliver::CommandsGenerator.force_overwrite_metadata?({}, "an/ignored/path")).to be_falsy
        end
      end

      it "fails forcing overwriting metadata if DELIVER_FORCE_OVERWRITE isn't set, force isn't set and user answers no in interactive mode" do
        options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
          force: false
        })
        expect(UI).to receive(:interactive?).and_return(true)
        expect(UI).to receive(:confirm).and_return(false)
        expect(Deliver::CommandsGenerator.force_overwrite_metadata?(options, "an/ignored/path")).to be_falsy
      end

      it "forces overwriting metadata if DELIVER_FORCE_OVERWRITE isn't set, force isn't set and user answers yes in interactive mode" do
        options = FastlaneCore::Configuration.create(Deliver::Options.available_options, {
          force: false
        })
        expect(UI).to receive(:interactive?).and_return(true)
        expect(UI).to receive(:confirm).and_return(true)
        expect(Deliver::CommandsGenerator.force_overwrite_metadata?(options, "an/ignored/path")).to be_truthy
      end
    end
  end
end

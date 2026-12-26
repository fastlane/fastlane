describe Screengrab::Runner do
  let(:config) { { tests_package_name: "com.package.app", test_instrumentation_runner: "Runner" } }
  let(:ui) { Screengrab::UI }
  let(:mock_android_environment) { double(Screengrab.android_environment) }
  let(:mock_executor) { class_double('FastlaneCore::CommandExecutor') }

  before do
    @runner = Screengrab::Runner.new(mock_executor, config, mock_android_environment)
  end

  def mock_adb_response_for_command(command, mock_response)
    expect(mock_executor).to receive(:execute)
      .with(hash_including(command: command))
      .and_return(mock_response)
  end

  def mock_adb_response(mock_response)
    expect(mock_executor).to receive(:execute)
      .and_return(mock_response)
  end

  def screengrab_config(values = {})
    FastlaneCore::Configuration.create(
      Screengrab::Options.available_options,
      { tests_package_name: "com.package.app", test_instrumentation_runner: "Runner" }.merge(values)
    )
  end

  def mock_display_metrics(size_output:, density_output:)
    expect(mock_executor).to receive(:execute)
      .with(hash_including(command: "adb -s device_serial shell wm size"))
      .and_return(size_output)
    expect(mock_executor).to receive(:execute)
      .with(hash_including(command: "adb -s device_serial shell wm density"))
      .and_return(density_output)
  end

  describe :run do
    let(:device_serial) { 'device_serial' }
    let(:configured_device_type) { nil }
    let(:config) do
      values = {
        app_apk_path: @app_apk_path,
        tests_apk_path: @tests_apk_path,
        app_package_name: 'com.example.app',
        tests_package_name: 'com.example.app.test',
        locales: ['en-US'],
        output_directory: @output_directory,
        clear_previous_screenshots: true,
        use_adb_root: false
      }
      values[:device_type] = configured_device_type if configured_device_type
      screengrab_config(values)
    end

    around do |example|
      FastlaneSpec::Env.with_env_values('SCREENGRAB_DEVICE_TYPE' => nil) do
        Dir.mktmpdir do |dir|
          @output_directory = File.join(dir, 'metadata')
          @app_apk_path = File.join(dir, 'app.apk')
          @tests_apk_path = File.join(dir, 'tests.apk')
          FileUtils.touch(@app_apk_path)
          FileUtils.touch(@tests_apk_path)
          example.run
        end
      end
    end

    before do
      allow(mock_android_environment).to receive(:adb_path).and_return("adb")
      allow(@runner).to receive(:select_device).and_return(device_serial)
      allow(@runner).to receive(:determine_external_screenshots_path).and_return([])
      allow(@runner).to receive(:determine_internal_screenshots_paths).and_return([])
      allow(@runner).to receive(:clear_device_previous_screenshots)
      allow(Screengrab::ReportsGenerator).to receive(:new).and_return(double(generate: true))
    end

    it 'uses the inferred device type for the screenshots folder' do
      mock_display_metrics(size_output: "Physical size: 2560x1600\n", density_output: "Physical density: 320\n")

      expect(@runner).to receive(:clear_local_previous_screenshots).with('tenInchScreenshots')
      expect(@runner).to receive(:run_tests)
        .with('tenInchScreenshots', device_serial, @app_apk_path, @tests_apk_path, nil, nil, nil)
        .and_return(0)

      @runner.run
    end

    context 'when device_type is explicitly phone' do
      let(:configured_device_type) { 'phone' }

      it 'uses the explicit device type without reading display metrics' do
        expect(mock_executor).not_to receive(:execute)
        expect(@runner).to receive(:clear_local_previous_screenshots).with('phoneScreenshots')
        expect(@runner).to receive(:run_tests)
          .with('phoneScreenshots', device_serial, @app_apk_path, @tests_apk_path, nil, nil, nil)
          .and_return(0)

        @runner.run
      end
    end
  end

  describe :run_tests_for_locale do
    let(:device_serial) { 'device_serial' }
    let(:test_classes_to_use) { nil }
    let(:test_packages_to_use) { nil }

    before do
      expect(mock_android_environment).to receive(:adb_path).and_return("adb")
    end

    context "when launch arguments are specified" do
      before do
        config[:launch_arguments] = ["username hjanuschka", "build_type x500"]
        config[:locales] = %w(en-US)
        config[:use_timestamp_suffix] = true
      end
      it 'sets custom launch_arguments' do
        # Don't actually try to pull screenshot from device
        allow(@runner).to receive(:pull_screenshots_from_device)

        expect(mock_executor).to receive(:execute)
          .with(hash_including(command: "adb -s device_serial shell am instrument --no-window-animation -w \\\n-e testLocale en-US \\\n-e appendTimestamp true \\\n-e username hjanuschka -e build_type x500 \\\ncom.package.app/Runner"))
        @runner.run_tests_for_locale('device', 'en-US', device_serial, test_classes_to_use, test_packages_to_use, config[:launch_arguments], 27)
      end
    end

    context 'when a locale is specified' do
      before do
        config[:locales] = %w(en-US)
      end

      context 'when tests produce a failure' do
        before do
          mock_adb_response('FAILURES!!!')
        end

        context 'when exit_on_test_failure is true' do
          before do
            config[:exit_on_test_failure] = true
          end

          it 'prints an error and exits the program' do
            # Don't actually try to pull screenshot from device
            allow(@runner).to receive(:pull_screenshots_from_device)

            expect(ui).to receive(:test_failure!).with("Tests failed for locale en-US on device #{device_serial}").and_call_original

            expect { @runner.run_tests_for_locale('device', 'en-US', device_serial, test_classes_to_use, test_packages_to_use, nil, 27) }.to raise_fastlane_test_failure
          end
        end

        context 'when exit_on_test_failure is false' do
          before do
            config[:exit_on_test_failure] = false
          end

          it 'prints an error and does not exit the program' do
            # Don't actually try to pull screenshot from device
            allow(@runner).to receive(:pull_screenshots_from_device)

            expect(ui).to receive(:error).with("Tests failed").and_call_original

            @runner.run_tests_for_locale('device', 'en-US', device_serial, test_classes_to_use, test_packages_to_use, nil, 27)
          end
        end
      end
    end

    context 'when using use_timestamp_suffix' do
      context 'when set to false' do
        before do
          @runner = Screengrab::Runner.new(
            mock_executor,
            FastlaneCore::Configuration.create(Screengrab::Options.available_options, { use_timestamp_suffix: false, tests_package_name: "com.package.app", test_instrumentation_runner: "Runner" }),
            mock_android_environment
          )
        end
        it 'sets appendTimestamp as false' do
          # Don't actually try to pull screenshot from device
          allow(@runner).to receive(:pull_screenshots_from_device)

          expect(mock_executor).to receive(:execute)
            .with(hash_including(command: "adb -s device_serial shell am instrument --no-window-animation -w \\\n-e testLocale en-US \\\n-e appendTimestamp false \\\ncom.package.app/Runner"))
          @runner.run_tests_for_locale('device', 'en-US', device_serial, test_classes_to_use, test_packages_to_use, nil, 27)
        end
      end

      context 'use_timestamp_suffix is not specified' do
        before do
          @runner = Screengrab::Runner.new(
            mock_executor,
            FastlaneCore::Configuration.create(Screengrab::Options.available_options, { tests_package_name: "com.package.app", test_instrumentation_runner: "Runner" }),
            mock_android_environment
          )
        end
        it 'should set appendTimestamp by default' do
          # Don't actually try to pull screenshot from device
          allow(@runner).to receive(:pull_screenshots_from_device)

          expect(mock_executor).to receive(:execute)
            .with(hash_including(command: "adb -s device_serial shell am instrument --no-window-animation -w \\\n-e testLocale en-US \\\n-e appendTimestamp true \\\ncom.package.app/Runner"))
          @runner.run_tests_for_locale('device', 'en-US', device_serial, test_classes_to_use, test_packages_to_use, nil, 27)
        end
      end
    end

    context 'when sdk_version is >= 28' do
      before do
        @runner = Screengrab::Runner.new(
          mock_executor,
          FastlaneCore::Configuration.create(Screengrab::Options.available_options, { tests_package_name: "com.package.app", test_instrumentation_runner: "Runner" }),
          mock_android_environment
        )
      end
      it 'disables hidden api checks' do
        # Don't actually try to pull screenshot from device
        allow(@runner).to receive(:pull_screenshots_from_device)

        expect(mock_executor).to receive(:execute)
          .with(hash_including(command: "adb -s device_serial shell am instrument --no-window-animation -w \\\n-e testLocale en-US \\\n--no-hidden-api-checks \\\n-e appendTimestamp true \\\ncom.package.app/Runner"))
        @runner.run_tests_for_locale('device', 'en-US', device_serial, test_classes_to_use, test_packages_to_use, nil, 28)
      end
    end
  end

  describe :run_tests do
    let(:config) { { reinstall_app: true, locales: ['en-US', 'fr-FR'], app_package_name: 'com.example.app', tests_package_name: 'com.example.app.test' } }

    it "enables the clean status bar after each reinstall" do
      allow(@runner).to receive(:device_api_version).and_return(30)
      allow(@runner).to receive(:run_tests_for_locale).and_return(0)
      2.times do
        expect(@runner).to receive(:uninstall_apks).ordered
        expect(@runner).to receive(:install_apks).ordered
        expect(@runner).to receive(:grant_permissions).ordered
        expect(@runner).to receive(:enable_clean_status_bar).with('serial', 30).ordered
      end

      @runner.run_tests('dir', 'serial', 'app.apk', 'tests.apk', nil, nil, nil)
    end
  end

  describe :uninstall_existing do
    let(:device_serial) { 'device_serial' }
    let(:app_package_name) { 'tools.fastlane.dev' }
    let(:test_package_name) { 'tools.fastlane.dev.test' }
    let(:adb_list_packages_command) { "adb -s #{device_serial} shell pm list packages" }

    context 'app and test package installed' do
      before do
        expect(mock_android_environment).to receive(:adb_path).and_return("adb").exactly(3).times

        adb_response = strip_heredoc(<<-ADB_OUTPUT)
          package:android
          package:com.android.contacts
          package:com.google.android.webview
          package:tools.fastlane.dev
          package:tools.fastlane.dev.test

        ADB_OUTPUT

        mock_adb_response_for_command(adb_list_packages_command, adb_response)
      end

      it 'uninstalls app and test package' do
        expect(mock_executor).to receive(:execute).with(hash_including(command: "adb -s #{device_serial} uninstall #{app_package_name}"))
        expect(mock_executor).to receive(:execute).with(hash_including(command: "adb -s #{device_serial} uninstall #{test_package_name}"))
        @runner.uninstall_apks(device_serial, app_package_name, test_package_name)
      end
    end

    context 'app and test package not installed' do
      before do
        expect(mock_android_environment).to receive(:adb_path).and_return("adb")

        adb_response = strip_heredoc(<<-ADB_OUTPUT)
          package:android
          package:com.android.contacts
          package:com.google.android.webview

        ADB_OUTPUT

        mock_adb_response_for_command(adb_list_packages_command, adb_response)
      end

      it 'skips uninstall of app' do
        expect(mock_executor).not_to(receive(:execute)).with(hash_including(command: "adb -s #{device_serial} uninstall #{app_package_name}"))
        expect(mock_executor).not_to(receive(:execute)).with(hash_including(command: "adb -s #{device_serial} uninstall #{test_package_name}"))
        @runner.uninstall_apks(device_serial, app_package_name, test_package_name)
      end
    end
  end

  describe :installed_packages do
    let(:device_serial) { 'device_serial' }
    let(:adb_list_packages_command) { "adb -s #{device_serial} shell pm list packages" }

    before do
      expect(mock_android_environment).to receive(:adb_path).and_return("adb")
    end

    it 'returns installed packages' do
      adb_response = strip_heredoc(<<-ADB_OUTPUT)
        package:android
        package:com.android.contacts
        package:com.google.android.webview
        package:tools.fastlane.dev
        package:tools.fastlane.dev.test

      ADB_OUTPUT

      mock_adb_response_for_command(adb_list_packages_command, adb_response)
      expect(@runner.installed_packages(device_serial)).to eq(['android', 'com.android.contacts', 'com.google.android.webview', 'tools.fastlane.dev', 'tools.fastlane.dev.test'])
    end
  end

  describe :run_adb_command do
    before do
      expect(mock_android_environment).to receive(:adb_path).and_return("adb")
    end

    it 'filters out lines which are ADB warnings' do
      adb_response = strip_heredoc(<<-ADB_OUTPUT)
            adb: /home/me/rubystack-2.3.1-4/common/lib/libcrypto.so.1.0.0: no version information available (required by adb)
            List of devices attached
            e1dbf228               device usb:1-1.2 product:a33gdd model:SM_A270H device:a33g

          ADB_OUTPUT

      mock_adb_response_for_command("adb test", adb_response)

      expect(@runner.run_adb_command("test").lines.any? { |line| line.start_with?('adb: ') }).to eq(false)
    end
  end

  describe :if_device_path_exists do
    let(:device_serial) { 'device_serial' }
    let(:app_package_name) { 'tools.fastlane.dev' }
    let(:device_path) { '/data/data/tools.fastlane.dev/app_screengrab/en-US/images/screenshots' }

    before do
      expect(mock_android_environment).to receive(:adb_path).and_return("adb")
    end

    it 'checks missing paths without printing expected adb failures' do
      expect(mock_executor).to receive(:execute)
        .with(hash_including(
                command: "adb -s #{device_serial} shell run-as #{app_package_name} ls #{device_path}",
                print_all: false,
                print_command: false,
                suppress_error_output: true
              ))
        .and_return("ls: #{device_path}: No such file or directory")

      expect do |probe|
        @runner.if_device_path_exists(app_package_name, device_serial, device_path, true, &probe)
      end.not_to yield_control
    end
  end

  describe :pull_screenshots_from_device do
    let(:locale) { 'en-US' }
    let(:device_serial) { 'device_serial' }
    let(:device_type_dir_name) { 'phoneScreenshots' }

    before do
      config[:app_package_name] = 'tools.fastlane.dev'
      config[:clear_previous_screenshots] = false
      config[:output_directory] = Dir.mktmpdir

      existing_screenshots_dir = File.join(config[:output_directory], locale, 'images', device_type_dir_name)
      FileUtils.mkdir_p(existing_screenshots_dir)
      FileUtils.touch(File.join(existing_screenshots_dir, 'screenshot.png'))

      allow(@runner).to receive(:determine_external_screenshots_path).and_return([])
      allow(@runner).to receive(:determine_internal_screenshots_paths).and_return([])
      allow(@runner).to receive(:move_pulled_screenshots).and_return(1)
    end

    after do
      FileUtils.remove_entry(config[:output_directory])
    end

    it 'returns the number of screenshots copied even when existing files are overwritten' do
      expect(@runner.pull_screenshots_from_device(locale, device_serial, device_type_dir_name)).to eq(1)
    end

    context 'when adb pull is denied permission' do
      let(:device_path) { "/data/data/tools.fastlane.dev/app_screengrab/#{locale}/images/screenshots" }

      around do |example|
        Dir.mktmpdir('pull dir') do |pull_dir|
          @pull_dir = pull_dir
          example.run
        end
      end

      before do
        allow(mock_android_environment).to receive(:adb_path).and_return("adb")
        allow(@runner).to receive(:if_device_path_exists).and_yield(device_path)
        allow(Dir).to receive(:mktmpdir).and_yield(@pull_dir)
        expect(mock_executor).to receive(:execute)
          .with(hash_including(command: "adb -s #{device_serial} pull #{device_path} #{@pull_dir.shellescape}"))
          .and_return("adb: error: failed to stat remote object: Permission denied")
      end

      it 'streams a tar archive with exec-out using run-as for internal paths' do
        allow(@runner).to receive(:determine_internal_screenshots_paths).and_return([[device_path, true]])

        expect(mock_executor).to receive(:execute)
          .with(hash_including(command: "adb -s #{device_serial} exec-out run-as tools.fastlane.dev tar -cC #{File.dirname(device_path)} screenshots | tar -xv -f- -C #{@pull_dir.shellescape}"))
          .and_return("")

        @runner.pull_screenshots_from_device(locale, device_serial, device_type_dir_name)
      end

      it 'streams a tar archive with exec-out without run-as for external paths' do
        allow(@runner).to receive(:determine_external_screenshots_path).and_return([[device_path, false]])

        expect(mock_executor).to receive(:execute)
          .with(hash_including(command: "adb -s #{device_serial} exec-out tar -cC #{File.dirname(device_path)} screenshots | tar -xv -f- -C #{@pull_dir.shellescape}"))
          .and_return("")

        @runner.pull_screenshots_from_device(locale, device_serial, device_type_dir_name)
      end
    end
  end

  describe :move_pulled_screenshots do
    let(:locale) { 'en-US' }
    let(:device_type_dir_name) { 'phoneScreenshots' }

    before do
      config[:output_directory] = Dir.mktmpdir
    end

    after do
      FileUtils.remove_entry(config[:output_directory])
    end

    it 'returns the number of screenshots copied' do
      Dir.mktmpdir do |pull_dir|
        screenshots_dir = File.join(pull_dir, 'screenshots')
        FileUtils.mkdir_p(screenshots_dir)
        FileUtils.touch(File.join(screenshots_dir, 'first.png'))
        FileUtils.touch(File.join(screenshots_dir, 'second.png'))

        copied_count = @runner.move_pulled_screenshots(locale, pull_dir, device_type_dir_name)
        destination_dir = File.join(config[:output_directory], locale, 'images', device_type_dir_name)

        expect(copied_count).to eq(2)
        expect(Dir.glob(File.join(destination_dir, '*.png')).length).to eq(2)
      end
    end
  end

  describe :resolve_device_type do
    let(:device_serial) { 'device_serial' }
    let(:config) { screengrab_config }

    around do |example|
      FastlaneSpec::Env.with_env_values('SCREENGRAB_DEVICE_TYPE' => nil) { example.run }
    end

    before do
      allow(mock_android_environment).to receive(:adb_path).and_return("adb")
    end

    it 'infers a phone from the Pixel 5 metrics in the issue' do
      mock_display_metrics(size_output: "Physical size: 1080x2340\n", density_output: "Physical density: 440\n")

      expect(ui).to receive(:message).with("Using device type: phone")
      expect(@runner.resolve_device_type(device_serial)).to eq('phone')
    end

    it 'infers tenInch from the Pixel Tablet metrics in the issue' do
      mock_display_metrics(size_output: "Physical size: 2560x1600\n", density_output: "Physical density: 320\n")

      expect(@runner.resolve_device_type(device_serial)).to eq('tenInch')
    end

    it 'infers sevenInch at a smallest width of 600dp' do
      mock_display_metrics(size_output: "Physical size: 1920x1200\n", density_output: "Physical density: 320\n")

      expect(@runner.resolve_device_type(device_serial)).to eq('sevenInch')
    end

    it 'infers tenInch at a smallest width of 720dp' do
      mock_display_metrics(size_output: "Physical size: 720x1280\n", density_output: "Physical density: 160\n")

      expect(@runner.resolve_device_type(device_serial)).to eq('tenInch')
    end

    it 'uses override size and density when both are present' do
      mock_display_metrics(
        size_output: "Physical size: 1080x2400\nOverride size: 1920x1200\n",
        density_output: "Physical density: 440\nOverride density: 320\n"
      )

      expect(@runner.resolve_device_type(device_serial)).to eq('sevenInch')
    end

    it 'uses an explicitly passed device_type without reading display metrics' do
      @runner = Screengrab::Runner.new(mock_executor, screengrab_config(device_type: 'wear'), mock_android_environment)

      expect(mock_executor).not_to receive(:execute)
      expect(@runner.resolve_device_type(device_serial)).to eq('wear')
    end

    it 'uses a device_type from the Screengrabfile without reading display metrics' do
      config.config_file_options = { device_type: 'tenInch' }

      expect(mock_executor).not_to receive(:execute)
      expect(@runner.resolve_device_type(device_serial)).to eq('tenInch')
    end

    {
      'both metrics are unavailable' => ["", ""],
      'size is unavailable' => ["", "Physical density: 320\n"],
      'density is unavailable' => ["Physical size: 1920x1200\n", ""],
      'size is malformed' => ["Physical size: unknown\n", "Physical density: 320\n"],
      'density is malformed' => ["Physical size: 1920x1200\n", "Physical density: unknown\n"],
      'size is zero' => ["Physical size: 0x1200\n", "Physical density: 320\n"],
      'density is zero' => ["Physical size: 1920x1200\n", "Physical density: 0\n"],
      'override size is malformed' => ["Physical size: 1080x2400\nOverride size: unknown\n", "Physical density: 320\n"]
    }.each do |description, (size_output, density_output)|
      it "falls back to phone when #{description}" do
        mock_display_metrics(size_output: size_output, density_output: density_output)

        expect(@runner.resolve_device_type(device_serial)).to eq('phone')
      end
    end
  end

  describe :select_device do
    it 'connects to host if specified' do
      config[:adb_host] = "device_farm"

      mock_helper = double('mock helper')
      device = Fastlane::Helper::AdbDevice.new(serial: 'e1dbf228')

      expect(mock_android_environment).to receive(:adb_path).and_return("adb")
      expect(Fastlane::Helper::AdbHelper).to receive(:new).with(adb_path: 'adb', adb_host: 'device_farm').and_return(mock_helper)
      expect(mock_helper).to receive(:load_all_devices).and_return([device])

      expect(@runner.select_device).to eq('e1dbf228')
    end
  end

  it "passes each expanded APK path to adb as one argument" do
    expect(@runner).to receive(:run_adb_command).twice do |command, **_options|
      expect(Shellwords.split(command).last).to start_with(File.join(Dir.home, "My App/"))
      "Success"
    end
    @runner.send(:install_apks, "device", "~/My App/app.apk", "~/My App/tests.apk")
  end
end

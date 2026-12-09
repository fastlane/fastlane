describe Screengrab::DetectValues do
  def configuration(values: {}, config_file: {})
    config = FastlaneCore::Configuration.create(Screengrab::Options.available_options, values)
    config.config_file_options = config_file
    config
  end

  def existing_apk(name)
    path = File.join(@dir, "#{name}.apk")
    FileUtils.touch(path)
    path
  end

  def missing_apk(name)
    File.join(@dir, "missing-#{name}.apk")
  end

  def validate(config)
    described_class.validate_apk_paths(config)
  end

  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  it "rejects a missing tests APK path when the app APK exists" do
    app_apk = existing_apk('app')
    tests_apk = missing_apk('tests')
    config = configuration(values: { app_apk_path: app_apk, tests_apk_path: tests_apk })

    expect(FastlaneCore::UI).not_to receive(:error)
    expect { validate(config) }.to raise_error(FastlaneCore::Interface::FastlaneError, "Could not find APK file at path '#{tests_apk}' for option 'tests_apk_path'")
  end

  it "uses command-line APK paths before environment and Screengrabfile values" do
    app_apk = existing_apk('app')
    tests_apk = existing_apk('tests')
    config_file = { app_apk_path: missing_apk('config-app'), tests_apk_path: missing_apk('config-tests') }
    env = {
      'SCREENGRAB_APP_APK_PATH' => missing_apk('env-app'),
      'SCREENGRAB_TESTS_APK_PATH' => missing_apk('env-tests')
    }

    FastlaneSpec::Env.with_env_values(env) do
      config = configuration(values: { app_apk_path: app_apk, tests_apk_path: tests_apk }, config_file: config_file)
      expect { validate(config) }.not_to raise_error
    end
  end

  it "rejects missing command-line APK paths even when environment and Screengrabfile values exist" do
    app_apk = existing_apk('app')
    tests_apk = existing_apk('tests')
    missing_app = missing_apk('cli-app')
    missing_tests = missing_apk('cli-tests')
    config_file = { app_apk_path: app_apk, tests_apk_path: tests_apk }
    env = {
      'SCREENGRAB_APP_APK_PATH' => app_apk,
      'SCREENGRAB_TESTS_APK_PATH' => tests_apk
    }

    FastlaneSpec::Env.with_env_values(env) do
      config = configuration(values: { app_apk_path: missing_app, tests_apk_path: missing_tests }, config_file: config_file)
      expect(FastlaneCore::UI).not_to receive(:error)
      expect { validate(config) }.to raise_error(FastlaneCore::Interface::FastlaneError, "Could not find APK file at path '#{missing_app}' for option 'app_apk_path'")
    end
  end

  it "uses environment APK paths before Screengrabfile values" do
    app_apk = existing_apk('app')
    tests_apk = existing_apk('tests')
    config_file = { app_apk_path: missing_apk('config-app'), tests_apk_path: missing_apk('config-tests') }
    env = {
      'SCREENGRAB_APP_APK_PATH' => app_apk,
      'SCREENGRAB_TESTS_APK_PATH' => tests_apk
    }

    FastlaneSpec::Env.with_env_values(env) do
      config = configuration(config_file: config_file)
      expect { validate(config) }.not_to raise_error
    end
  end

  it "rejects missing environment APK paths even when Screengrabfile values exist" do
    app_apk = existing_apk('app')
    tests_apk = existing_apk('tests')
    missing_app = missing_apk('env-app')
    missing_tests = missing_apk('env-tests')
    config_file = { app_apk_path: app_apk, tests_apk_path: tests_apk }
    env = {
      'SCREENGRAB_APP_APK_PATH' => missing_app,
      'SCREENGRAB_TESTS_APK_PATH' => missing_tests
    }

    FastlaneSpec::Env.with_env_values(env) do
      config = configuration(config_file: config_file)
      expect(FastlaneCore::UI).not_to receive(:error)
      expect { validate(config) }.to raise_error(FastlaneCore::Interface::FastlaneError, "Could not find APK file at path '#{missing_app}' for option 'app_apk_path'")
    end
  end

  it "uses Screengrabfile APK paths when no command-line or environment values exist" do
    app_apk = existing_apk('app')
    tests_apk = existing_apk('tests')
    config = configuration(config_file: { app_apk_path: app_apk, tests_apk_path: tests_apk })

    expect { validate(config) }.not_to raise_error
  end
end

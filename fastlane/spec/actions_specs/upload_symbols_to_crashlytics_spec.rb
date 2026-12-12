describe Fastlane do
  describe Fastlane::FastFile do
    describe "upload_symbols_to_crashlytics" do
      before :each do
        allow(FastlaneCore::FastlaneFolder).to receive(:path).and_return(nil)
      end

      it "uploads dSYM files with app_id" do
        binary_path = './spec/fixtures/screenshots/screenshot1.png'
        dsym_path = './spec/fixtures/dSYM/Themoji.dSYM'
        app_id = '0:000000000000:ios:0f0000000ff0ff0'

        command = []
        command << File.expand_path(File.join("fastlane", binary_path)).shellescape
        command << "-ai #{app_id}"
        command << "-p ios"
        command << File.expand_path(File.join("fastlane", dsym_path)).shellescape

        expect(Fastlane::Actions).to receive(:sh).with(command.join(" "), log: false)

        Fastlane::FastFile.new.parse("lane :test do
          upload_symbols_to_crashlytics(
            dsym_path: 'fastlane/#{dsym_path}',
            app_id: '#{app_id}',
            binary_path: 'fastlane/#{binary_path}')
        end").runner.execute(:test)
      end

      it "uploads dSYM files with api_token" do
        binary_path = './spec/fixtures/screenshots/screenshot1.png'
        dsym_path = './spec/fixtures/dSYM/Themoji.dSYM'
        gsp_path = './spec/fixtures/plist/With Space.plist'

        command = []
        command << File.expand_path(File.join("fastlane", binary_path)).shellescape
        command << "-a something123"
        command << "-p ios"
        command << File.expand_path(File.join("fastlane", dsym_path)).shellescape

        expect(Fastlane::Actions).to receive(:sh).with(command.join(" "), log: false)

        Fastlane::FastFile.new.parse("lane :test do
          upload_symbols_to_crashlytics(
            dsym_path: 'fastlane/#{dsym_path}',
            api_token: 'something123',
            binary_path: 'fastlane/#{binary_path}')
        end").runner.execute(:test)
      end

      it "uploads dSYM files with gsp_path" do
        binary_path = './spec/fixtures/screenshots/screenshot1.png'
        dsym_path = './spec/fixtures/dSYM/Themoji.dSYM'
        gsp_path = './spec/fixtures/plist/With Space.plist'

        command = []
        command << File.expand_path(File.join("fastlane", binary_path)).shellescape
        command << "-gsp #{File.expand_path(File.join('fastlane', gsp_path)).shellescape}"
        command << "-p ios"
        command << File.expand_path(File.join("fastlane", dsym_path)).shellescape

        expect(Fastlane::Actions).to receive(:sh).with(command.join(" "), log: false)

        Fastlane::FastFile.new.parse("lane :test do
          upload_symbols_to_crashlytics(
            dsym_path: 'fastlane/#{dsym_path}',
            gsp_path: 'fastlane/#{gsp_path}',
            binary_path: 'fastlane/#{binary_path}')
        end").runner.execute(:test)
      end

      it "uploads dSYM files with auto-finding gsp_path" do
        binary_path = './spec/fixtures/screenshots/screenshot1.png'
        dsym_path = './spec/fixtures/dSYM/Themoji.dSYM'
        gsp_path = './spec/fixtures/plist/GoogleService-Info.plist'

        command = []
        command << File.expand_path(File.join("fastlane", binary_path)).shellescape
        command << "-gsp #{File.expand_path(File.join('fastlane', gsp_path)).shellescape}"
        command << "-p ios"
        command << File.expand_path(File.join("fastlane", dsym_path)).shellescape

        expect(Fastlane::Actions).to receive(:sh).with(command.join(" "), log: false)

        Fastlane::FastFile.new.parse("lane :test do
          upload_symbols_to_crashlytics(
            dsym_path: 'fastlane/#{dsym_path}',
            binary_path: 'fastlane/#{binary_path}')
        end").runner.execute(:test)
      end

      it "uploads dSYM files with platform and debug params" do
        dsym_path = './spec/fixtures/dSYM/Themoji.dSYM'
        binary_path = './spec/fixtures/screenshots/screenshot1.png'
        gsp_path = './spec/fixtures/plist/GoogleService-Info.plist'

        command = []
        command << File.expand_path(File.join("fastlane", binary_path)).shellescape
        command << "-d"
        command << "-gsp #{File.expand_path(File.join('fastlane', gsp_path)).shellescape}"
        command << "-p tvos"
        command << File.expand_path(File.join("fastlane", dsym_path)).shellescape

        expect(Fastlane::Actions).to receive(:sh).with(command.join(" "), log: true)

        Fastlane::FastFile.new.parse("lane :test do
          upload_symbols_to_crashlytics(
            dsym_path: 'fastlane/#{dsym_path}',
            binary_path: 'fastlane/#{binary_path}',
            platform: 'appletvos',
            debug: true)
        end").runner.execute(:test)
      end

      it "raises exception if no api access is given" do
        allow(Fastlane::Actions::UploadSymbolsToCrashlyticsAction).to receive(:find_gsp_path).and_return(nil)

        binary_path = './spec/fixtures/screenshots/screenshot1.png'
        dsym_path = './spec/fixtures/dSYM/Themoji.dSYM'

        expect do
          result = Fastlane::FastFile.new.parse("lane :test do
            upload_symbols_to_crashlytics(
              dsym_path: 'fastlane/#{dsym_path}',
              binary_path: 'fastlane/#{binary_path}')
          end").runner.execute(:test)
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it "raises exception if given gsp_path is not found" do
        gsp_path = './spec/fixtures/plist/_Not Exist_.plist'
        expect do
          Fastlane::FastFile.new.parse("lane :test do
            upload_symbols_to_crashlytics(
              gsp_path: 'fastlane/#{gsp_path}',
              api_token: 'something123')
          end").runner.execute(:test)
        end.to raise_error(FastlaneCore::Interface::FastlaneError)
      end

      it "does not search the project for dSYMs when its options are built" do
        expect(Dir).not_to receive(:[]).with("./**/*.dSYM")

        Fastlane::Actions::UploadSymbolsToCrashlyticsAction.available_options
      end

      describe "finding upload-symbols from Swift Package Manager" do
        let(:action) { Fastlane::Actions::UploadSymbolsToCrashlyticsAction }
        let(:spm_binary) { "SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/upload-symbols" }

        def create_binary(path)
          FileUtils.mkdir_p(File.dirname(path))
          FileUtils.touch(path)
          File.expand_path(path)
        end

        around do |example|
          Dir.mktmpdir do |dir|
            @derived_data = File.join(dir, "DerivedData")
            Dir.chdir(FileUtils.mkdir_p(File.join(dir, "project")).first) do
              FileUtils.mkdir_p("App.xcworkspace")
              example.run
            end
          end
        end

        before do
          allow(Fastlane::Actions::ClearDerivedDataAction).to receive(:xcode_preferences).and_return({ "IDECustomDerivedDataLocation" => @derived_data })
        end

        it "uses the binary in this project's folder of Xcode's derived data" do
          binary = create_binary(File.join(@derived_data, "App-abcdef", spm_binary))

          expect(action.find_binary_path({})).to eq(binary)
        end

        it "prefers the binary in Pods over the one in derived data" do
          binary = create_binary("Pods/FirebaseCrashlytics/upload-symbols")
          create_binary(File.join(@derived_data, "App-abcdef", spm_binary))

          expect(action.find_binary_path({})).to eq(binary)
        end

        it "does not use another project's binary" do
          create_binary(File.join(@derived_data, "Other-abcdef", spm_binary))

          expect do
            action.find_binary_path({})
          end.to raise_error(FastlaneCore::Interface::FastlaneError, /Failed to find Fabric's upload_symbols binary/)
        end

        it "uses the binary in the given derived_data_path" do
          binary = create_binary(spm_binary)

          expect(action.find_binary_path({ derived_data_path: "." })).to eq(binary)
        end
      end

      it "uploads the most recent dSYM in the project when no dsym_path is given" do
        binary_path = File.expand_path('./fastlane/spec/fixtures/screenshots/screenshot1.png')
        app_id = '0:000000000000:ios:0f0000000ff0ff0'

        Dir.mktmpdir do |dir|
          Dir.chdir(dir) do
            FileUtils.mkdir_p(["old/App.dSYM", "new/App.dSYM"])
            File.utime(Time.now - 60, Time.now - 60, "old/App.dSYM")

            expect(Fastlane::Actions).to receive(:sh).with("#{binary_path.shellescape} -ai #{app_id} -p ios #{File.expand_path('new/App.dSYM').shellescape}", log: false)

            Fastlane::FastFile.new.parse("lane :test do
              upload_symbols_to_crashlytics(
                app_id: '#{app_id}',
                binary_path: '#{binary_path}')
            end").runner.execute(:test)
          end
        end
      end

      context "with dsym_paths" do
        before :each do
          # dsym_path option to be nil
          ENV[Fastlane::Actions::SharedValues::DSYM_OUTPUT_PATH.to_s] = nil
          Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::DSYM_PATHS] = nil
          allow(Dir).to receive(:[]).and_return([])
        end

        it "uploads dSYM files with gsp_path" do
          binary_path = './spec/fixtures/screenshots/screenshot1.png'
          dsym_1_path = './spec/fixtures/dSYM/Themoji.dSYM'
          dsym_2_path = './spec/fixtures/dSYM/Themoji2.dSYM'
          gsp_path = './spec/fixtures/plist/With Space.plist'

          command = []
          command << File.expand_path(File.join("fastlane", binary_path)).shellescape
          command << "-gsp #{File.expand_path(File.join('fastlane', gsp_path)).shellescape}"
          command << "-p ios"
          command_1 = command + [File.expand_path(File.join("fastlane", dsym_1_path)).shellescape]
          command_2 = command + [File.expand_path(File.join("fastlane", dsym_2_path)).shellescape]

          expect(Fastlane::Actions).to receive(:sh).with(command_1.join(" "), log: false)
          expect(Fastlane::Actions).to receive(:sh).with(command_2.join(" "), log: false)

          Fastlane::FastFile.new.parse("lane :test do
            upload_symbols_to_crashlytics(
              dsym_paths: ['fastlane/#{dsym_1_path}', 'fastlane/#{dsym_2_path}'],
              gsp_path: 'fastlane/#{gsp_path}',
              binary_path: 'fastlane/#{binary_path}')
          end").runner.execute(:test)
        end

        it "raises exception if a dsym_paths not found" do
          binary_path = './spec/fixtures/screenshots/screenshot1.png'
          dsym_1_path = './spec/fixtures/dSYM/Themoji.dSYM'
          dsym_not_here_path = './spec/fixtures/dSYM/Themoji_not_here.dSYM'
          gsp_path = './spec/fixtures/plist/With Space.plist'

          expect do
            Fastlane::FastFile.new.parse("lane :test do
              upload_symbols_to_crashlytics(
                dsym_paths: ['fastlane/#{dsym_1_path}', 'fastlane/#{dsym_not_here_path}'],
                gsp_path: 'fastlane/#{gsp_path}',
                binary_path: 'fastlane/#{binary_path}')
            end").runner.execute(:test)
          end.to raise_error(FastlaneCore::Interface::FastlaneError)
        end

        it "raises an error if all uploads fail" do
          binary_path = './spec/fixtures/screenshots/screenshot1.png'
          dsym_path = './spec/fixtures/dSYM/Themoji.dSYM'
          app_id = '0:000000000000:ios:0f0000000ff0ff0'

          expect(Fastlane::Actions).to receive(:sh).and_raise("some error")
          expect(UI).to receive(:success).with("Driving the lane 'test' 🚀")
          expect(UI).to receive(:error).with("some error")
          expect(UI).to receive(:user_error!).with("Service failed to upload any dSYM files to Crashlytics")

          Fastlane::FastFile.new.parse("lane :test do
            upload_symbols_to_crashlytics(
              dsym_path: 'fastlane/#{dsym_path}',
              app_id: '#{app_id}',
              binary_path: 'fastlane/#{binary_path}')
          end").runner.execute(:test)
        end

        it "raises the upload error if fail_on_error is true and an upload fails" do
          binary_path = './spec/fixtures/screenshots/screenshot1.png'
          dsym_path = './spec/fixtures/dSYM/Themoji.dSYM'
          app_id = '0:000000000000:ios:0f0000000ff0ff0'

          expect(Fastlane::Actions).to receive(:sh).and_raise("some error")
          expect(UI).to receive(:error).with("some error")

          expect do
            Fastlane::FastFile.new.parse("lane :test do
              upload_symbols_to_crashlytics(
                dsym_path: 'fastlane/#{dsym_path}',
                app_id: '#{app_id}',
                binary_path: 'fastlane/#{binary_path}',
                fail_on_error: true)
            end").runner.execute(:test)
          end.to raise_error("some error")
        end

        it "stops uploading remaining dSYM files if fail_on_error is true and an upload fails" do
          binary_path = './spec/fixtures/screenshots/screenshot1.png'
          dsym_1_path = './spec/fixtures/dSYM/Themoji.dSYM'
          dsym_2_path = './spec/fixtures/dSYM/Themoji2.dSYM'
          app_id = '0:000000000000:ios:0f0000000ff0ff0'

          expect(Fastlane::Actions).to receive(:sh).once.and_raise("some error")

          expect do
            Fastlane::FastFile.new.parse("lane :test do
              upload_symbols_to_crashlytics(
                dsym_paths: ['fastlane/#{dsym_1_path}', 'fastlane/#{dsym_2_path}'],
                app_id: '#{app_id}',
                binary_path: 'fastlane/#{binary_path}',
                fail_on_error: true)
            end").runner.execute(:test)
          end.to raise_error("some error")
        end

        it "continues uploading remaining dSYM files if fail_on_error is false and an upload fails" do
          binary_path = './spec/fixtures/screenshots/screenshot1.png'
          dsym_1_path = './spec/fixtures/dSYM/Themoji.dSYM'
          dsym_2_path = './spec/fixtures/dSYM/Themoji2.dSYM'
          app_id = '0:000000000000:ios:0f0000000ff0ff0'

          expect(Fastlane::Actions).to receive(:sh).and_raise("some error")
          expect(Fastlane::Actions).to receive(:sh).and_return("")

          expect(UI).to receive(:success).with("Driving the lane 'test' 🚀")
          expect(UI).to receive(:error).with("some error")
          expect(UI).to receive(:success).with("Successfully uploaded some dSYM files to Crashlytics 💯")
          expect(UI).to receive(:important).with("Some dSYM files failed to upload, see the errors above")

          Fastlane::FastFile.new.parse("lane :test do
            upload_symbols_to_crashlytics(
              dsym_paths: ['fastlane/#{dsym_1_path}', 'fastlane/#{dsym_2_path}'],
              app_id: '#{app_id}',
              binary_path: 'fastlane/#{binary_path}',
              fail_on_error: false)
          end").runner.execute(:test)
        end

        it "displays a warning if only some uploads fail" do
          binary_path = './spec/fixtures/screenshots/screenshot1.png'
          dsym_1_path = './spec/fixtures/dSYM/Themoji.dSYM'
          dsym_2_path = './spec/fixtures/dSYM/Themoji2.dSYM'
          app_id = '0:000000000000:ios:0f0000000ff0ff0'

          expect(Fastlane::Actions).to receive(:sh).and_return("")
          expect(Fastlane::Actions).to receive(:sh).and_raise("some error")

          expect(UI).to receive(:success).with("Driving the lane 'test' 🚀")
          expect(UI).to receive(:success).with("Successfully uploaded some dSYM files to Crashlytics 💯")
          expect(UI).to receive(:important).with("Some dSYM files failed to upload, see the errors above")
          expect(UI).to receive(:error).with("some error")

          Fastlane::FastFile.new.parse("lane :test do
            upload_symbols_to_crashlytics(
              dsym_paths: ['fastlane/#{dsym_1_path}', 'fastlane/#{dsym_2_path}'],
              app_id: '#{app_id}',
              binary_path: 'fastlane/#{binary_path}')
          end").runner.execute(:test)
        end
      end
    end
  end

  it "accepts a dSYM under the home directory" do
    Dir.mktmpdir do |home|
      FastlaneSpec::Env.with_env_values("HOME" => home) do
        FileUtils.mkdir(File.join(home, "My App.dSYM"))
        option = Fastlane::Actions::UploadSymbolsToCrashlyticsAction.available_options.find { |item| item.key == :dsym_path }
        expect { option.verify!("~/My App.dSYM") }.not_to raise_error
      end
    end
  end

  it "names the plist option when it is empty" do
    option = Fastlane::Actions::UploadSymbolsToCrashlyticsAction.available_options.find { |item| item.key == :gsp_path }
    expect { option.verify!("") }.to raise_error(FastlaneCore::Interface::FastlaneError, /gsp_path/)
  end

  [:binary_path, :dsym_path, :dsym_paths].each do |key|
    it "names #{key} when the path is empty" do
      option = Fastlane::Actions::UploadSymbolsToCrashlyticsAction.available_options.find { |item| item.key == key }
      expect { option.verify!(key == :dsym_paths ? [""] : "") }.to raise_error(FastlaneCore::Interface::FastlaneError, /#{key}/)
    end
  end
end

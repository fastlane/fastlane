describe Fastlane do
  describe Fastlane::FastFile do
    describe "Pod Lib Lint action" do
      before :each do
        allow(FastlaneCore::FastlaneFolder).to receive(:path).and_return(nil)
      end

      it "generates the correct pod lib lint command with no parameters" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint")
      end

      it "generates the correct pod lib lint command with a verbose parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(verbose: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --verbose")
      end

      it "generates the correct pod lib lint command with allow warnings parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(allow_warnings: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --allow-warnings")
      end

      it "generates the correct pod lib lint command with quick parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(quick: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --quick")
      end

      it "generates the correct pod lib lint command with private parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(private: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --private")
      end

      it "generates the correct pod lib lint command with fail-fast parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(fail_fast: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --fail-fast")
      end

      it "generates the correct pod lib lint command with use-libraries parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(use_libraries: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --use-libraries")
      end

      it "generates the correct pod lib lint command with swift-version parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(swift_version: '4.2')
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --swift-version=4.2")
      end

      it "generates the correct pod lib lint command with podspec parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(podspec: 'fastlane')
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint fastlane")
      end

      it "generates the correct pod lib lint command with subspec parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(subspec: 'test-subspec')
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --subspec='test-subspec'")
      end

      it "generates the correct pod lib lint command with use_modular_headers parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(use_modular_headers: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --use-modular-headers")
      end

      it "generates the correct pod lib lint command with include_podspecs parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(include_podspecs: '**/*.podspec')
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --include-podspecs=#{'**/*.podspec'.shellescape}")
      end

      it "generates the correct pod lib lint command with external_podspecs parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(external_podspecs: '**/*.podspec')
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --external-podspecs=#{'**/*.podspec'.shellescape}")
      end

      it "generates the correct pod lib lint command with no_clean parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(no_clean: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --no-clean")
      end

      it "generates the correct pod lib lint command with no_subspecs parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(no_subspecs: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --no-subspecs")
      end

      it "generates the correct pod lib lint command with platforms parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(platforms: 'ios,macos')
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --platforms=ios,macos")
      end

      it "generates the correct pod lib lint command with skip_import_validation parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(skip_import_validation: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --skip-import-validation")
      end

      it "generates the correct pod lib lint command with skip_tests parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(skip_tests: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --skip-tests")
      end

      it "generates the correct pod lib lint command with analyze parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(analyze: true)
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --analyze")
      end

      it "generates the correct pod lib lint command with configuration parameter" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(configuration: 'Debug')
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --configuration=Debug")
      end

      it "quotes a configuration name with a space" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(configuration: 'Debug Staging')
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint --configuration=#{'Debug Staging'.shellescape}")
      end

      it "leaves out an empty configuration, e.g. from an empty FL_POD_LIB_LINT_CONFIGURATION" do
        result = Fastlane::FastFile.new.parse("lane :test do
          pod_lib_lint(configuration: '')
        end").runner.execute(:test)

        expect(result).to eq("bundle exec pod lib lint")
      end
    end
  end

  it "passes include_podspecs under the home directory as one argument" do
    command = Fastlane::Actions::PodLibLintAction.run(include_podspecs: "~/App's Lib/*.podspec")

    expect(Shellwords.split(command)).to include("--include-podspecs=#{File.join(Dir.home, "App's Lib/*.podspec")}")
  end
end

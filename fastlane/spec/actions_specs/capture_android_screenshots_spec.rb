require 'tmpdir'

describe Fastlane do
  describe Fastlane::FastFile do
    describe "capture_android_screenshots" do
      it "only writes screenshots.html with report_only" do
        Dir.mktmpdir do |dir|
          folder = File.join(dir, "en-US", "images", "phoneScreenshots")
          FileUtils.mkdir_p(folder)
          File.write(File.join(folder, "01Main.png"), "")

          expect(Screengrab::DependencyChecker).not_to receive(:check)

          Fastlane::FastFile.new.parse("lane :test do
            capture_android_screenshots(report_only: true, output_directory: '#{dir}', skip_open_summary: true)
          end").runner.execute(:test)

          expect(File.read(File.join(dir, "screenshots.html"))).to include("en-US/images/phoneScreenshots/01Main.png")
        end
      end

      it "only writes screenshots.html with report_only when the APK paths do not exist" do
        Dir.mktmpdir do |dir|
          folder = File.join(dir, "en-US", "images", "phoneScreenshots")
          FileUtils.mkdir_p(folder)
          File.write(File.join(folder, "01Main.png"), "")
          missing_app_apk = File.join(dir, "missing-app.apk")
          missing_tests_apk = File.join(dir, "missing-tests.apk")

          expect(Screengrab::DependencyChecker).not_to receive(:check)

          Fastlane::FastFile.new.parse("lane :test do
            capture_android_screenshots(report_only: true, output_directory: '#{dir}', skip_open_summary: true, app_apk_path: '#{missing_app_apk}', tests_apk_path: '#{missing_tests_apk}')
          end").runner.execute(:test)

          expect(File.read(File.join(dir, "screenshots.html"))).to include("en-US/images/phoneScreenshots/01Main.png")
        end
      end

      it "still rejects a missing APK path when report_only is not set" do
        Dir.mktmpdir do |dir|
          missing_app_apk = File.join(dir, "missing-app.apk")

          expect do
            Fastlane::FastFile.new.parse("lane :test do
              capture_android_screenshots(app_apk_path: '#{missing_app_apk}')
            end").runner.execute(:test)
          end.to raise_error(FastlaneCore::Interface::FastlaneError, "Could not find APK file at path '#{missing_app_apk}' for option 'app_apk_path'")
        end
      end
    end
  end
end

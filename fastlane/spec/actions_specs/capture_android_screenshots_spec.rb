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
    end
  end
end

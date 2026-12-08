require 'tmpdir'

describe Fastlane do
  describe Fastlane::FastFile do
    describe "capture_ios_screenshots" do
      # The action does nothing outside macOS
      it "only writes screenshots.html with report_only", if: FastlaneCore::Helper.mac? do
        Dir.mktmpdir do |dir|
          FileUtils.mkdir_p(File.join(dir, "en-US"))
          File.write(File.join(dir, "en-US", "iPhone 15-01Main.png"), "")

          expect(FastlaneCore::Project).not_to receive(:detect_projects)
          expect(Snapshot::DependencyChecker).not_to receive(:check_simulators)

          Fastlane::FastFile.new.parse("lane :test do
            capture_ios_screenshots(report_only: true, output_directory: '#{dir}', skip_open_summary: true)
          end").runner.execute(:test)

          expect(File.read(File.join(dir, "screenshots.html"))).to include("en-US/iPhone 15-01Main.png")
        end
      end
    end
  end
end

describe Fastlane do
  describe Fastlane::FastFile do
    describe "bundle install action" do
      it "default use case" do
        expect(Fastlane::Actions::BundleInstallAction).to receive(:gemfile_exists?).and_return(true)

        result = Fastlane::FastFile.new.parse("lane :test do
          bundle_install
        end").runner.execute(:test)

        expect(result).to eq("bundle install")
      end
    end
  end

  it "passes path under the home directory as one argument" do
    allow(Fastlane::Actions::BundleInstallAction).to receive(:gemfile_exists?).and_return(true)
    command = Fastlane::Actions::BundleInstallAction.run(path: "~/App's Gems")

    expect(Shellwords.split(command)).to include(File.join(Dir.home, "App's Gems"))
  end

  it "passes the binstubs directory as a single expanded path" do
    allow(Fastlane::Actions::BundleInstallAction).to receive(:gemfile_exists?).and_return(true)
    command = Fastlane::Actions::BundleInstallAction.run(binstubs: "~/My Tools")

    expect(Shellwords.split(command).last(2)).to eq(["--binstubs", File.join(Dir.home, "My Tools")])
  end
end

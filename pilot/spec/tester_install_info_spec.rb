describe Pilot::TesterInstallInfo do
  let(:app) { +"fake app" }
  subject(:install_info) { Pilot::TesterInstallInfo.new(app: app) }

  before(:each) do
    allow(app).to receive(:id).and_return("123456789")
  end

  def tester(attributes)
    Spaceship::ConnectAPI::BetaTester.new("1", attributes)
  end

  def device(build_version, platform: "IOS")
    { "appBuildVersion" => build_version, "platform" => platform }
  end

  def installed(devices)
    tester(state: "INSTALLED", appDevices: devices)
  end

  describe "#install_for" do
    context "with public fields" do
      it "splits a combined version and build without a build lookup" do
        expect(Spaceship::ConnectAPI::Build).not_to(receive(:all))

        install = install_info.install_for(installed([device("1.2.3 (1234)")]))

        expect(install.version).to eq("1.2.3")
        expect(install.build).to eq("1234")
        expect(install.display_version).to eq("1.2.3 (1234)")
      end

      it "picks the highest build by numeric comparison" do
        install = install_info.install_for(installed([device("1.2.3 (999)"), device("1.2.3 (1000)")]))

        expect(install.display_version).to eq("1.2.3 (1000)")
      end

      it "picks the highest version when the build number restarts" do
        install = install_info.install_for(installed([device("1.0 (100)"), device("2.0 (1)")]))

        expect(install.display_version).to eq("2.0 (1)")
      end

      it "looks up every bare build number to pick the highest version" do
        expect(Spaceship::ConnectAPI::Build).to(receive(:all)
          .with(app_id: "123456789", build_number: "100", platform: "IOS")
          .and_return([double("build", app_version: "1.0")]))
        expect(Spaceship::ConnectAPI::Build).to(receive(:all)
          .with(app_id: "123456789", build_number: "1", platform: "IOS")
          .and_return([double("build", app_version: "2.0")]))

        install = install_info.install_for(installed([device("100"), device("1")]))

        expect(install.display_version).to eq("2.0 (1)")
      end

      it "sorts a bare build number with no matching build below a known version" do
        allow(Spaceship::ConnectAPI::Build).to(receive(:all).and_return([]))

        install = install_info.install_for(installed([device("500"), device("1.0 (1)")]))

        expect(install.display_version).to eq("1.0 (1)")
      end

      it "looks up the version of a bare build number" do
        expect(Spaceship::ConnectAPI::Build).to(receive(:all)
          .with(app_id: "123456789", build_number: "1234", platform: "IOS")
          .and_return([double("build", app_version: "1.2.3")]))

        install = install_info.install_for(installed([device("1234")]))

        expect(install.display_version).to eq("1.2.3 (1234)")
      end

      it "shows the build number alone when the lookup returns no build" do
        allow(Spaceship::ConnectAPI::Build).to(receive(:all).and_return([]))

        install = install_info.install_for(installed([device("1234")]))

        expect(install.version).to be_nil
        expect(install.display_version).to eq("1234")
      end

      it "looks up the same build and platform once per instance" do
        expect(Spaceship::ConnectAPI::Build).to(receive(:all).once.and_return([double("build", app_version: "1.2.3")]))

        first = install_info.install_for(installed([device("1234")]))
        second = install_info.install_for(installed([device("1234")]))

        expect(first.display_version).to eq("1.2.3 (1234)")
        expect(second.display_version).to eq("1.2.3 (1234)")
      end

      it "looks up the same build number once per platform" do
        expect(Spaceship::ConnectAPI::Build).to(receive(:all).once
          .with(app_id: "123456789", build_number: "1234", platform: "IOS")
          .and_return([double("build", app_version: "1.2.3")]))
        expect(Spaceship::ConnectAPI::Build).to(receive(:all).once
          .with(app_id: "123456789", build_number: "1234", platform: "MAC_OS")
          .and_return([double("build", app_version: "4.5.6")]))

        ios = install_info.install_for(installed([device("1234", platform: "IOS")]))
        mac = install_info.install_for(installed([device("1234", platform: "MAC_OS")]))
        ios_again = install_info.install_for(installed([device("1234", platform: "IOS")]))

        expect(ios.display_version).to eq("1.2.3 (1234)")
        expect(mac.display_version).to eq("4.5.6 (1234)")
        expect(ios_again.display_version).to eq("1.2.3 (1234)")
      end

      it "passes a nil platform to the lookup when the platform is not known" do
        expect(Spaceship::ConnectAPI::Build).to(receive(:all)
          .with(app_id: "123456789", build_number: "1234", platform: nil)
          .and_return([]))

        install_info.install_for(installed([device("1234", platform: "NEW_PLATFORM")]))
      end

      it "treats a numeric appBuildVersion as a bare build number" do
        allow(Spaceship::ConnectAPI::Build).to(receive(:all).and_return([]))

        install = install_info.install_for(installed([device(1234)]))

        expect(install.build).to eq("1234")
        expect(install.display_version).to eq("1234")
      end

      it "ignores an empty appBuildVersion" do
        expect(Spaceship::ConnectAPI::Build).not_to(receive(:all))

        install = install_info.install_for(installed([device(""), device("1.2.3 (1234)")]))

        expect(install.display_version).to eq("1.2.3 (1234)")
      end

      it "skips the lookup without an app" do
        expect(Spaceship::ConnectAPI::Build).not_to(receive(:all))

        install = Pilot::TesterInstallInfo.new(app: nil).install_for(installed([device("1234")]))

        expect(install.display_version).to eq("1234")
      end
    end

    context "with public fields and no build" do
      {
        "no devices" => [],
        "only an empty appBuildVersion" => [{ "appBuildVersion" => "", "platform" => "IOS" }],
        "no device with a build version" => [{ "platform" => "IOS" }],
        "appDevices absent" => nil
      }.each do |description, devices|
        it "returns an install without a build for an installed tester with #{description}" do
          attributes = { state: "INSTALLED" }
          attributes[:appDevices] = devices unless devices.nil?

          expect(install_info.install_for(tester(attributes))).to have_attributes(version: nil, build: nil)
        end
      end
    end

    context "with older attributes" do
      it "reads the installed version and build from the metrics-style fields" do
        expect(Spaceship::ConnectAPI::Build).not_to(receive(:all))

        install = install_info.install_for(tester(
                                             betaTesterState: "INSTALLED",
                                             installedCfBundleShortVersionString: "1.3.300",
                                             installedCfBundleVersion: "1113",
                                             appDevices: [device("9999")]
                                           ))

        expect(install.display_version).to eq("1.3.300 (1113)")
        expect(install.build).to eq("1113")
      end

      it "formats a missing version as the metrics fields did" do
        install = install_info.install_for(tester(betaTesterState: "INSTALLED", installedCfBundleVersion: "1113"))

        expect(install.display_version).to eq(" (1113)")
        expect(install.build).to eq("1113")
      end

      it "formats a missing version and build as the metrics fields did" do
        install = install_info.install_for(tester(betaTesterState: "INSTALLED"))

        expect(install.display_version).to eq(" ()")
        expect(install.build).to be_nil
      end

      it "returns nil when the tester is not installed" do
        expect(install_info.install_for(tester(betaTesterState: "INVITED"))).to be_nil
      end
    end

    context "without an install" do
      it "returns nil with no install fields" do
        expect(install_info.install_for(tester({}))).to be_nil
      end

      %w(INVITED ACCEPTED REVOKED).each do |state|
        it "returns nil for state #{state} even with devices" do
          expect(install_info.install_for(tester(state: state, appDevices: [device("1.2.3 (1234)")]))).to be_nil
        end
      end

      it "ignores devices without a build version" do
        install = install_info.install_for(installed([{ "platform" => "IOS" }, device("1.2.3 (1234)")]))

        expect(install.display_version).to eq("1.2.3 (1234)")
      end

      it "sorts a build that is not a valid version lowest without an error" do
        allow(Spaceship::ConnectAPI::Build).to(receive(:all).and_return([]))

        install = install_info.install_for(installed([device("abc"), device("1.2.3 (12)")]))

        expect(install.display_version).to eq("1.2.3 (12)")
      end
    end
  end
end

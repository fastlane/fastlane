require 'spaceship/client'

describe Match do
  describe Match::Portal::Fetcher do
    let(:default_sut) { Match::Portal::Fetcher }

    let(:portal_bundle_id) { double("portal_bundle_id") }
    let(:portal_device) { double("portal_device") }
    let(:portal_certificate) { double("portal_certificate") }

    let(:portal_profile) { double("portal_profile") }
    let(:portal_profile_udid) { double("portal_profile_udid") }

    let(:deviceClass) { Spaceship::ConnectAPI::Device::DeviceClass }
    let(:deviceStatus) { Spaceship::ConnectAPI::Device::Status }
    let(:certificateType) { Spaceship::ConnectAPI::Certificate::CertificateType }
    let(:profileState) { Spaceship::ConnectAPI::Profile::ProfileState }

    let(:default_device_all_params) do
      {
        filter: { platform: 'IOS', status: 'ENABLED' },
        client: nil
      }
    end

    let(:default_certificates_all_params) do
      {
        filter: { certificateType: anything }
      }
    end

    let(:default_profile_all_params) do
      {
        filter: { profileType: anything },
        includes: 'bundleId,devices,certificates'
      }
    end

    let(:default_bundle_id_all_params) do
      {
        filter: { identifier: anything }
      }
    end

    before do
      allow(portal_device).to receive(:device_class).and_return(deviceClass::IPHONE)
      allow(portal_device).to receive(:enabled?).and_return(true)

      allow(portal_certificate).to receive(:valid?).and_return(true)

      allow(portal_profile).to receive(:uuid).and_return(portal_profile_udid)
      allow(portal_profile).to receive(:profile_state).and_return(profileState::ACTIVE)
      allow(portal_profile).to receive(:devices).and_return([portal_device])
      allow(portal_profile).to receive(:certificates).and_return([portal_certificate])
    end

    before do
      allow(Spaceship::ConnectAPI::Device).to receive(:all).with(default_device_all_params).and_return([portal_device])
      allow(Spaceship::ConnectAPI::Certificate).to receive(:all).with(default_certificates_all_params).and_return([portal_certificate])
      allow(Spaceship::ConnectAPI::Profile).to receive(:all).with(default_profile_all_params).and_return([portal_profile])
      allow(Spaceship::ConnectAPI::BundleId).to receive(:all).with(default_bundle_id_all_params).and_return([portal_bundle_id])
    end

    describe "certificates" do
      it "fetches certificates" do
        # GIVEN
        sut = default_sut

        # WHEN
        portal_certificates = sut.certificates(platform: 'ios', profile_type: 'development', additional_cert_types: nil)

        # THEN
        expect(portal_certificates).to eq([portal_certificate])
      end

      it "asks for both Developer ID Installer types and leaves the caller's array alone" do
        additional_cert_types = ['developer_id_installer']

        2.times { default_sut.certificates(platform: 'macos', profile_type: 'MAC_APP_DIRECT', additional_cert_types: additional_cert_types) }

        expect(additional_cert_types).to eq(['developer_id_installer'])
        expect(Spaceship::ConnectAPI::Certificate).to have_received(:all)
          .with(filter: { certificateType: a_string_matching(/\bDEVELOPER_ID_INSTALLER,DEVELOPER_ID_INSTALLER_G2\b/) }).twice
      end
    end

    describe "devices" do
      it "fetches devices" do
        # GIVEN
        sut = default_sut

        # WHEN
        portal_devices = sut.devices(platform: 'ios')

        # THEN
        expect(portal_devices).to eq([portal_device])
      end
    end

    describe "bundle ids" do
      it "fetches bundle ids once if the filter length is less than the max" do
        # GIVEN
        sut = default_sut

        # WHEN
        portal_bundle_ids = sut.bundle_ids(bundle_id_identifiers: ['bundle_id_1', 'bundle_id_2'])

        # THEN
        expect(portal_bundle_ids).to eq([portal_bundle_id])
        # Check that the bundle ids are fetched only once.
        expect(Spaceship::ConnectAPI::BundleId).to have_received(:all)
          .with(filter: { identifier: 'bundle_id_1,bundle_id_2' }).exactly(1).times
      end

      it "fetches bundle ids multiple times if the filter length is greater than the max bundle id filter length" do
        # GIVEN
        sut = default_sut
        # Mock the bundle ids response to return several bundle ids for the first filter and one bundle id for the second filter.
        allow(Spaceship::ConnectAPI::BundleId).to receive(:all).with(filter: { identifier: 'bundle_id_1,bundle_id_2' }).and_return([portal_bundle_id, portal_bundle_id])
        allow(Spaceship::ConnectAPI::BundleId).to receive(:all).with(filter: { identifier: 'bundle_id_3' }).and_return([portal_bundle_id])

        # WHEN
        portal_bundle_ids = sut.bundle_ids(bundle_id_identifiers: ['bundle_id_1', 'bundle_id_2', 'bundle_id_3'], max_bundle_id_filter_length: 'bundle_id_1'.length * 2 + 3)

        # THEN
        expect(portal_bundle_ids).to eq([portal_bundle_id, portal_bundle_id, portal_bundle_id])
        # Check that the bundle ids are fetched multiple times.
        expect(Spaceship::ConnectAPI::BundleId).to have_received(:all)
          .with(filter: { identifier: 'bundle_id_1,bundle_id_2' }).exactly(1).times
        expect(Spaceship::ConnectAPI::BundleId).to have_received(:all)
          .with(filter: { identifier: 'bundle_id_3' }).exactly(1).times
      end

      it "makes no request for an empty list" do
        expect(default_sut.bundle_ids(bundle_id_identifiers: [])).to eq([])
        expect(Spaceship::ConnectAPI::BundleId).not_to have_received(:all)
      end
    end

    describe "profiles" do
      it "fetches profiles" do
        # GIVEN
        sut = default_sut

        # WHEN
        portal_profiles = sut.profiles(profile_type: 'profile_type', needs_profiles_devices: true, needs_profiles_certificate_content: false, name: nil)

        # THEN
        expect(portal_profiles).to eq([portal_profile])
      end

      it "fetches profiles with name" do
        # GIVEN
        sut = default_sut

        profile_params = default_profile_all_params
        profile_name = 'profile name'
        profile_params[:filter][:name] = profile_name

        allow(Spaceship::ConnectAPI::Profile).to receive(:all).with(profile_params).and_return([portal_profile])

        # WHEN
        portal_profiles = sut.profiles(profile_type: 'profile_type', needs_profiles_devices: true, needs_profiles_certificate_content: false, name: profile_name)

        # THEN
        expect(portal_profiles).to eq([portal_profile])
      end
    end
  end
end

describe Fastlane::Actions::UploadAppPrivacyDetailsToAppStoreAction do
  describe ".upload_app_data_usages" do
    let(:app) { double("app", id: "123") }
    let(:created) { [] }

    def remote_usage(category, purpose, data_protection)
      double("#{category} usage", category: double(id: category), purpose: double(id: purpose), data_protection: double(id: data_protection))
    end

    let(:advertising_usages) do
      [
        remote_usage("ADVERTISING_DATA", "THIRD_PARTY_ADVERTISING", "DATA_NOT_LINKED_TO_YOU"),
        remote_usage("ADVERTISING_DATA", "THIRD_PARTY_ADVERTISING", "DATA_USED_TO_TRACK_YOU")
      ]
    end
    let(:location_usage) { remote_usage("PRECISE_LOCATION", "APP_FUNCTIONALITY", "DATA_LINKED_TO_YOU") }

    let(:advertising_config) { { "category" => "ADVERTISING_DATA", "purposes" => ["THIRD_PARTY_ADVERTISING"], "data_protections" => ["DATA_NOT_LINKED_TO_YOU", "DATA_USED_TO_TRACK_YOU"] } }
    let(:location_config) { { "category" => "PRECISE_LOCATION", "purposes" => ["APP_FUNCTIONALITY"], "data_protections" => ["DATA_LINKED_TO_YOU"] } }

    def upload(remote_usages, usages_config)
      allow(Spaceship::ConnectAPI::AppDataUsage).to receive(:all).and_return(remote_usages)
      allow(Spaceship::ConnectAPI::AppDataUsage).to receive(:create) { |**args| created << args[:app_data_usage_category_id] }
      described_class.upload_app_data_usages({ skip_publish: true }, app, usages_config)
    end

    it "keeps the remote ADVERTISING_DATA usages and re-uploads the other categories when both sides have advertising data" do
      advertising_usages.each { |usage| expect(usage).not_to receive(:delete!) }
      expect(location_usage).to receive(:delete!)

      upload(advertising_usages + [location_usage], [advertising_config, location_config])

      expect(created).to eq(["PRECISE_LOCATION"])
    end

    it "deletes the remote ADVERTISING_DATA usages when the local details have none" do
      (advertising_usages + [location_usage]).each { |usage| expect(usage).to receive(:delete!) }

      upload(advertising_usages + [location_usage], [location_config])

      expect(created).to eq(["PRECISE_LOCATION"])
    end

    it "uploads ADVERTISING_DATA when App Store Connect does not have it yet" do
      expect(location_usage).to receive(:delete!)

      upload([location_usage], [advertising_config, location_config])

      expect(created).to eq(["ADVERTISING_DATA", "ADVERTISING_DATA", "PRECISE_LOCATION"])
    end
  end
end

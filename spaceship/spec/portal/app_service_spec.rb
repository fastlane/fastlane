require 'spec_helper'

describe Spaceship::Portal::AppService do
  it "returns each service from its method" do
    expect(Spaceship::Portal::AppService.push_notification).to eq(Spaceship::Portal::AppService::PushNotification)
    expect(Spaceship::Portal::AppService.nfc_tag_reading).to eq(Spaceship::Portal::AppService::NFCTagReading)
    expect(Spaceship.app_service.cloud_kit.cloud_kit.value).to eq(2)
  end

  it "doesn't give its methods to every class" do
    expect(String).not_to respond_to(:push_notification)
  end
end

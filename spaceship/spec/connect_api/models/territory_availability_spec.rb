describe Spaceship::ConnectAPI::TerritoryAvailability do
  it 'knows the content statuses of a missing trader status' do
    apple_names = %w(TRADER_STATUS_NOT_PROVIDED TRADER_STATUS_VERIFICATION_FAILED TRADER_STATUS_VERIFICATION_STATUS_MISSING)
    territory = described_class.new("abc", { "contentStatuses" => apple_names })

    statuses = [
      described_class::ContentStatus::TRADER_STATUS_NOT_PROVIDED,
      described_class::ContentStatus::TRADER_STATUS_VERIFICATION_FAILED,
      described_class::ContentStatus::TRADER_STATUS_VERIFICATION_STATUS_MISSING
    ]
    expect(territory.content_statuses).to eq(statuses)
  end
end

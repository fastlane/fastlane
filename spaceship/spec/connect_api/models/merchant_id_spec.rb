describe Spaceship::ConnectAPI::MerchantId do
  include_examples "common spaceship login"

  describe '#all' do
    it 'returns all merchant ids' do
      merchant_ids = Spaceship::ConnectAPI::MerchantId.all
      expect(merchant_ids.map(&:identifier)).to eq(["merchant.com.example.test", "merchant.com.example"])
      expect(merchant_ids.first.name).to eq("Example Test")
    end
  end

  describe '#find' do
    it 'asks the API for the identifier' do
      expect(Spaceship::ConnectAPI).to receive(:get_merchant_ids).with(hash_including(filter: { identifier: "merchant.com.example" })).and_call_original

      Spaceship::ConnectAPI::MerchantId.find("merchant.com.example")
    end

    it 'ignores the longer identifiers the API also returns' do
      merchant_id = Spaceship::ConnectAPI::MerchantId.find("merchant.com.example")
      expect(merchant_id.id).to eq("6C88L545BC")
    end

    it 'returns nil when the merchant id does not exist' do
      expect(Spaceship::ConnectAPI::MerchantId.find("merchant.com.DoesNotExist")).to be_nil
    end
  end

  describe '#fetch_all_certificates' do
    it 'returns the certificates of the merchant id' do
      merchant_id = Spaceship::ConnectAPI::MerchantId.find("merchant.com.example")
      certificates = merchant_id.fetch_all_certificates
      expect(certificates.map(&:id)).to eq(["PAYCERT01"])
      expect(certificates.first.certificate_type).to eq(Spaceship::ConnectAPI::Certificate::CertificateType::APPLE_PAY)
    end
  end
end

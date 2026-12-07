describe ASCContractHelper do
  describe '.allowed_attribute_keys' do
    it 'returns the attribute keys Apple documents for a known schema' do
      expect(described_class.allowed_attribute_keys('BundleIdCapabilityUpdateRequest')).to match_array(%w[capabilityType settings])
    end

    it 'raises for a schema not in the vendored contract fixture' do
      expect do
        described_class.allowed_attribute_keys('NotARealSchema')
      end.to raise_error(described_class::UnknownSchemaError, /NotARealSchema/)
    end

    it 'rejects the attribute that broke every live bundleIdCapabilities PATCH call (regression)' do
      # patch_bundle_id_capability_configuration used to send this; Apple's API doesn't define
      # `enabled` on this resource and rejected every real request with "unknown attribute -
      # 'enabled' is not an attribute on the resource 'bundleIdCapabilities'", while the WebMock
      # stub (written to match the same bug) kept the spec suite green throughout.
      offending_attributes = { "enabled" => true, "settings" => [] }

      expect(offending_attributes.keys - described_class.allowed_attribute_keys('BundleIdCapabilityUpdateRequest')).to eq(['enabled'])
    end
  end
end

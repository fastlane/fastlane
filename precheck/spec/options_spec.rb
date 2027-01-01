require 'precheck'

describe Precheck::Options do
  describe ':platform' do
    def platform_for(value)
      FastlaneCore::Configuration.create(Precheck::Options.available_options, { platform: value })[:platform]
    end

    %w(ios appletvos tvos xros osx).each do |platform|
      it "accepts #{platform}" do
        expect(platform_for(platform)).to eq(platform)
      end
    end

    it 'refuses an unknown platform' do
      expect { platform_for('android') }.to raise_error(FastlaneCore::Interface::FastlaneError, 'The platform can only be ios, appletvos/tvos, xros or osx')
    end
  end
end

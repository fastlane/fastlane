require 'precheck'

describe Precheck do
  describe Precheck::Runner do
    describe '#run' do
      let(:runner) { Precheck::Runner.new }
      let(:item) { Precheck::TextItemToCheck.new("Also on Android", :description, "description: (en-US)") }

      before do
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
        allow(Spaceship::Tunes).to receive(:client).and_return(double)
        allow(runner).to receive(:app).and_return(double)
        allow(runner).to receive(:latest_app_version).and_return(double)
        allow(Precheck::RuleProcessor).to receive(:generate_app_items_to_check).and_return([])
        allow(Precheck::RuleProcessor).to receive(:generate_version_items_to_check).and_return([item])
      end

      def configure(default_rule_level)
        Precheck.config = FastlaneCore::Configuration.create(
          Precheck::Options.available_options,
          { app_identifier: "com.example.app", username: "user@example.com", default_rule_level: default_rule_level }
        )
      end

      it 'raises a BlockingViolationError when a rule with the level error fails' do
        configure(:error)

        expect { runner.run }.to raise_error(Precheck::Runner::BlockingViolationError, /must be addressed before submitting to review/)
      end

      it 'returns true when a rule with the level warn fails' do
        configure(:warn)

        expect(runner.run).to eq(true)
      end
    end
  end
end

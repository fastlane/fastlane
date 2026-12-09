describe Match::SpaceshipEnsure do
  # Skips initialize, which logs in.
  let(:spaceship_ensure) { Match::SpaceshipEnsure.allocate }

  describe '#pass_type_id_exists' do
    it 'accepts a registered pass type ID' do
      allow(Spaceship::ConnectAPI::PassTypeId).to receive(:find).with("pass.com.example.mypass").and_return(double("pass type ID"))

      expect { spaceship_ensure.pass_type_id_exists(username: "user", pass_type_identifier: "pass.com.example.mypass") }.not_to raise_error
    end

    it 'fails for a pass type ID that is not registered' do
      allow(Spaceship::ConnectAPI::PassTypeId).to receive(:find).with("pass.com.example.missing").and_return(nil)

      expect { spaceship_ensure.pass_type_id_exists(username: "user", pass_type_identifier: "pass.com.example.missing") }.to raise_error("Couldn't find Pass Type ID 'pass.com.example.missing' for the user 'user'")
    end
  end
end

describe FastlaneCore do
  describe FastlaneCore::Env do
    describe '.positive_integer' do
      it "returns the default without a warning when the variable is unset or empty" do
        expect(FastlaneCore::UI).not_to receive(:important)
        FastlaneSpec::Env.with_env_values('FL_TEST_NIL' => nil, 'FL_TEST_EMPTY' => '') do
          expect(FastlaneCore::Env.positive_integer('FL_TEST_NIL', 10)).to eq(10)
          expect(FastlaneCore::Env.positive_integer('FL_TEST_EMPTY', 10)).to eq(10)
        end
      end

      it "returns a positive integer" do
        expect(FastlaneCore::UI).not_to receive(:important)
        FastlaneSpec::Env.with_env_values('FL_TEST_ONE' => '1', 'FL_TEST_PADDED' => ' 08 ') do
          expect(FastlaneCore::Env.positive_integer('FL_TEST_ONE', 10)).to eq(1)
          expect(FastlaneCore::Env.positive_integer('FL_TEST_PADDED', 10)).to eq(8)
        end
      end

      ['0', '-1', 'abc', '2.5', '5 threads'].each do |value|
        it "returns the default and warns when the value is #{value.inspect}" do
          expect(FastlaneCore::UI).to receive(:important).with(/FL_TEST_INVALID=#{value.inspect}/)
          FastlaneSpec::Env.with_env_values('FL_TEST_INVALID' => value) do
            expect(FastlaneCore::Env.positive_integer('FL_TEST_INVALID', 10)).to eq(10)
          end
        end
      end
    end

    describe '#disabled/unset' do
      it "Reports false on disabled env" do
        FastlaneSpec::Env.with_env_values('FL_TEST_FALSE' => 'false', 'FL_TEST_ZERO' => '0', 'FL_TEST_OFF' => 'off', 'FL_TEST_NO' => 'no', 'FL_TEST_NIL' => nil) do
          expect(FastlaneCore::Env.truthy?('FL_TEST_FALSE')).to be_falsey
          expect(FastlaneCore::Env.truthy?('FL_TEST_ZERO')).to be_falsey
          expect(FastlaneCore::Env.truthy?('FL_TEST_OFF')).to be_falsey
          expect(FastlaneCore::Env.truthy?('FL_TEST_NO')).to be_falsey
          expect(FastlaneCore::Env.truthy?('FL_TEST_NOTSET')).to be_falsey
          expect(FastlaneCore::Env.truthy?('FL_TEST_NIL')).to be_falsey
        end
      end
      it "Reports true on enabled env" do
        FastlaneSpec::Env.with_env_values('FL_TEST_SET' => '1') do
          expect(FastlaneCore::Env.truthy?('FL_TEST_SET')).to be_truthy
        end
      end
      it "Reports false on disabled env in any case" do
        FastlaneSpec::Env.with_env_values('FL_TEST_FALSE' => 'FALSE', 'FL_TEST_NO' => 'No', 'FL_TEST_OFF' => 'Off') do
          expect(FastlaneCore::Env.truthy?('FL_TEST_FALSE')).to be_falsey
          expect(FastlaneCore::Env.truthy?('FL_TEST_NO')).to be_falsey
          expect(FastlaneCore::Env.truthy?('FL_TEST_OFF')).to be_falsey
        end
      end
      it "Reports true on empty env" do
        FastlaneSpec::Env.with_env_values('FL_TEST_EMPTY' => '') do
          expect(FastlaneCore::Env.truthy?('FL_TEST_EMPTY')).to be_truthy
        end
      end
    end
  end
end

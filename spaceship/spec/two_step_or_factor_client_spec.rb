require_relative 'mock_servers'

describe Spaceship::Client do
  class TwoStepOrFactorClient < Spaceship::Client
    def self.hostname
      "http://example.com"
    end

    def ask_for_2fa_code(text)
      '123'
    end

    def can_prompt_for_2fa?
      true
    end

    def choose_phone_number(opts)
      opts.first
    end

    def store_cookie(path: nil)
      true
    end

    # these tests actually "send requests" - and `update_request_headers` would otherwise
    # add data to the headers that does not exist / is empty which will crash faraday later
    def update_request_headers(req)
      req
    end
  end

  let(:subject) { TwoStepOrFactorClient.new }

  let(:phone_numbers_json_string) do
    '
      [
        { "id" : 1, "numberWithDialCode" : "+49 •••• •••••85", "obfuscatedNumber" : "•••• •••••85", "pushMode" : "sms" },
        { "id" : 2, "numberWithDialCode" : "+49 ••••• •••••81", "obfuscatedNumber" : "••••• •••••81", "pushMode" : "sms" },
        { "id" : 3, "numberWithDialCode" : "+1 (•••) •••-••66", "obfuscatedNumber" : "(•••) •••-••66", "pushMode" : "sms" },
        { "id" : 4, "numberWithDialCode" : "+39 ••• ••• ••71", "obfuscatedNumber" : "••• ••• ••71", "pushMode" : "sms" },
        { "id" : 5, "numberWithDialCode" : "+353 •• ••• ••43", "obfuscatedNumber" : "••• ••• •43", "pushMode" : "sms" },
        { "id" : 6, "numberWithDialCode" : "+375 • ••• •••-••-59", "obfuscatedNumber" : "• ••• •••-••-59", "pushMode" : "sms" },
        { "id" : 7, "numberWithDialCode" : "+49\u00A0•••••••••11", "obfuscatedNumber" : "•••••••••11", "pushMode" : "sms" }
      ]
    '
  end
  let(:phone_numbers) { JSON.parse(phone_numbers_json_string) }

  describe 'phone_id_from_number' do
    {
      "+49 123 4567885" => 1,
      "+4912341234581" => 2,
      "+1-123-456-7866" => 3,
      "+39 123 456 7871" => 4,
      "+353123456743" => 5,
      "+375 00 000-00-59" => 6,
      "+4900000000011" => 7
    }.each do |number_to_test, expected_phone_id|
      it "selects correct phone id #{expected_phone_id} for provided phone number #{number_to_test}" do
        phone_id = subject.phone_id_from_number(phone_numbers, number_to_test)
        expect(phone_id).to eq(expected_phone_id)
      end
    end

    it "raises an error with unknown phone number" do
      phone_number = 'la le lu'
      expect do
        phone_id = subject.phone_id_from_number(phone_numbers, phone_number)
      end.to raise_error(Spaceship::Tunes::Error)
    end
  end

  describe 'handle_two_factor' do
    let(:trusted_devices_response) { JSON.parse(File.read(File.join('spaceship', 'spec', 'fixtures', 'client_appleauth_auth_2fa_response.json'), encoding: 'utf-8')) }
    let(:no_trusted_devices_response) { JSON.parse(File.read(File.join('spaceship', 'spec', 'fixtures', 'appleauth_2fa_no_trusted_devices.json'), encoding: 'utf-8')) }
    let(:no_trusted_devices_voice_response) { JSON.parse(File.read(File.join('spaceship', 'spec', 'fixtures', 'appleauth_2fa_voice_no_trusted_devices.json'), encoding: 'utf-8')) }
    let(:no_trusted_devices_two_numbers_response) { JSON.parse(File.read(File.join('spaceship', 'spec', 'fixtures', 'appleauth_2fa_no_trusted_devices_two_numbers.json'), encoding: 'utf-8')) }

    context 'when running non-interactive' do
      it 'raises an error' do
        FastlaneSpec::Env.with_env_values('FASTLANE_IS_INTERACTIVE' => 'false', 'SPACESHIP_ONLY_ALLOW_INTERACTIVE_2FA' => nil) do
          expect(subject).to receive(:handle_two_factor)
          stub_request(:get, "https://idmsa.apple.com/appleauth/auth").to_return(status: 200, body: '{"trustedPhoneNumbers": [{"1": ""}]}', headers: { 'Content-Type' => 'application/json' })
          subject.handle_two_step_or_factor("response")
        end
      end
    end

    context "when fastlane cannot ask for the code" do
      it "stops before asking Apple to send one" do
        allow(subject).to receive(:can_prompt_for_2fa?).and_return(false)
        expect(subject).not_to(receive(:handle_two_factor))
        expect { subject.handle_two_step_or_factor("response") }.to raise_error(Spaceship::TwoFactorInputUnavailable, /FASTLANE_SESSION.*FASTLANE_ALLOW_PIPED_INPUT/)
        expect(a_request(:get, "https://idmsa.apple.com/appleauth/auth")).not_to(have_been_made)
      end

      it "is shown as a user error, without a GitHub issue search" do
        expect(Spaceship::TwoFactorInputUnavailable.new("no input").show_github_issues).to be(false)
      end
    end

    context 'when running non-interactive and force 2FA to be interactive only' do
      it 'raises an error' do
        FastlaneSpec::Env.with_env_values('FASTLANE_IS_INTERACTIVE' => 'false', 'SPACESHIP_ONLY_ALLOW_INTERACTIVE_2FA' => 'true') do
          expect { subject.handle_two_step_or_factor("response") }.to raise_error("2FA can only be performed in interactive mode")
        end
      end
    end

    context 'when running interactive' do
      it 'does not raise an error' do
        FastlaneSpec::Env.with_env_values('FASTLANE_IS_INTERACTIVE' => 'true', 'SPACESHIP_ONLY_ALLOW_INTERACTIVE_2FA' => 'true') do
          expect(subject).to receive(:handle_two_factor)
          stub_request(:get, "https://idmsa.apple.com/appleauth/auth").to_return(status: 200, body: '{"trustedPhoneNumbers": [{"1": ""}]}', headers: { 'Content-Type' => 'application/json' })
          subject.handle_two_step_or_factor("response")
        end
      end
    end

    context 'when interactive mode is not set' do
      it 'does not raise an error' do
        FastlaneSpec::Env.with_env_values('FASTLANE_IS_INTERACTIVE' => nil, 'SPACESHIP_ONLY_ALLOW_INTERACTIVE_2FA' => 'false') do
          expect(subject).to receive(:handle_two_factor)
          stub_request(:get, "https://idmsa.apple.com/appleauth/auth").to_return(status: 200, body: '{"trustedPhoneNumbers": [{"1": ""}]}', headers: { 'Content-Type' => 'application/json' })
          subject.handle_two_step_or_factor("response")
        end
      end
    end

    context 'when Apple cannot send the code' do
      let(:body) { File.read(File.join('spaceship', 'spec', 'fixtures', 'appleauth_2fa_sms_cannot_be_sent.json'), encoding: 'utf-8') }

      it "raises Apple's reason" do
        stub_request(:get, "https://idmsa.apple.com/appleauth/auth").to_return(status: 200, body: body, headers: { 'Content-Type' => 'application/json' })

        expect { subject.handle_two_step_or_factor("response") }
          .to raise_error(Spaceship::Tunes::Error, "Apple could not start two-factor authentication: Verification codes can’t be sent to this phone number at this time. Please try again later. (-28248) " \
                                                   "This Apple ID has no trusted devices: signing in to it on an Apple device adds one.")
      end

      it "keeps the generic error when Apple gives no reason" do
        stub_request(:get, "https://idmsa.apple.com/appleauth/auth").to_return(status: 200, body: '{"noTrustedDevices": true}', headers: { 'Content-Type' => 'application/json' })

        expect { subject.handle_two_step_or_factor("response") }
          .to raise_error(RuntimeError, /didn't know how to handle this response/)
      end
    end

    context 'when SPACESHIP_2FA_SMS_DEFAULT_PHONE_NUMBER is not set' do
      context 'with trusted devices' do
        let(:response) do
          response = OpenStruct.new
          response.body = trusted_devices_response
          return response
        end

        it 'works with input sms' do
          expect(subject).to receive(:ask_for_2fa_code).twice.and_return('sms', '123')

          bool = subject.handle_two_factor(response)
          expect(bool).to eq(true)

          # sms should be sent despite having trusted devices
          expect(WebMock).to have_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone').with(body: { phoneNumber: { id: 1 }, mode: "sms" })
          expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode').with(body: { securityCode: { code: "123" }, phoneNumber: { id: 1 }, mode: "sms" })
          expect(WebMock).to have_not_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode')
        end

        it 'does not request sms code, and submits code correctly' do
          bool = subject.handle_two_factor(response)
          expect(bool).to eq(true)

          expect(WebMock).to have_not_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone')
          expect(WebMock).to have_not_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode')
          expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode').with(body: { securityCode: { code: "123" } })
        end

        context 'when Apple rejects the codes' do
          def reject_codes(count)
            calls = 0
            allow_any_instance_of(Spaceship::TunesClient).to receive(:handle_itc_response) do
              calls += 1
              raise Spaceship::Tunes::Error, "Incorrect verification code." if calls <= count
            end
          end

          it 'stops after three codes' do
            reject_codes(3)
            expect(subject).to receive(:ask_for_2fa_code).exactly(3).times.and_return('123')

            expect { subject.handle_two_factor(response) }.to raise_error(Spaceship::TwoFactorCodeRejected, /Apple rejected 3 two-factor authentication codes/)
            expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode').times(3)
          end

          it 'accepts the third code' do
            reject_codes(2)
            expect(subject).to receive(:ask_for_2fa_code).exactly(3).times.and_return('123')

            expect(subject.handle_two_factor(response)).to eq(true)
          end
        end
      end

      context 'with no trusted devices' do
        # sms fallback, will be sent automatically
        context "with exactly one phone number" do
          it "does not request sms code, and sends the correct request" do
            response = OpenStruct.new
            response.body = no_trusted_devices_response

            bool = subject.handle_two_factor(response)
            expect(bool).to eq(true)

            expect(WebMock).to have_not_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone')
            expect(WebMock).to have_not_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode')
            expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode').with(body: { securityCode: { code: "123" }, phoneNumber: { id: 1 }, mode: "sms" })
          end

          it "does not request sms code, and sends the correct request with voice" do
            response = OpenStruct.new
            response.body = no_trusted_devices_voice_response

            bool = subject.handle_two_factor(response)
            expect(bool).to eq(true)

            expect(WebMock).to have_not_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone')
            expect(WebMock).to have_not_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode')
            expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode').with(body: { securityCode: { code: "123" }, phoneNumber: { id: 1 }, mode: "voice" })
          end
        end

        # sms fallback, won't be sent automatically
        context 'with at least two phone numbers' do
          let(:phone_id) { 2 }
          let(:phone_number) { "+49 ••••• •••••81" }
          let(:response) do
            response = OpenStruct.new
            response.body = no_trusted_devices_two_numbers_response
            return response
          end

          before do
            allow(subject).to receive(:choose_phone_number).and_return(phone_number)
          end

          it 'prompts user to choose number' do
            expect(subject).to receive(:choose_phone_number)

            bool = subject.handle_two_factor(response)
            expect(bool).to eq(true)
          end

          it 'requests sms code, and submits code correctly' do
            bool = subject.handle_two_factor(response)
            expect(bool).to eq(true)

            expect(WebMock).to have_not_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode')
            expect(WebMock).to have_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone').with(body: { phoneNumber: { id: phone_id }, mode: "sms" }).once
            expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode').with(body: { securityCode: { code: "123" }, phoneNumber: { id: phone_id }, mode: "sms" })
          end
        end
      end
    end

    context 'when SPACESHIP_2FA_SMS_DEFAULT_PHONE_NUMBER is set' do
      let(:phone_number) { '+49 123 4567885' }
      let(:phone_id) { 1 }
      let(:response) do
        response = OpenStruct.new
        response.body = trusted_devices_response
        return response
      end

      before do
        ENV['SPACESHIP_2FA_SMS_DEFAULT_PHONE_NUMBER'] = phone_number
      end

      after do
        ENV.delete('SPACESHIP_2FA_SMS_DEFAULT_PHONE_NUMBER')
      end

      it 'providing a known phone number returns true (and sends the correct requests)' do
        bool = subject.handle_two_factor(response)
        expect(bool).to eq(true)

        # expected requests
        expect(WebMock).to have_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone').with(body: { phoneNumber: { id: phone_id }, mode: "sms" }).once
        expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode').with(body: { securityCode: { code: "123" }, phoneNumber: { id: phone_id }, mode: "sms" })
        expect(WebMock).to have_requested(:get, 'https://idmsa.apple.com/appleauth/auth/2sv/trust')
      end

      it 'providing an unknown phone number throws an exception' do
        phone_number = '+49 123 4567800'
        ENV['SPACESHIP_2FA_SMS_DEFAULT_PHONE_NUMBER'] = phone_number

        expect do
          bool = subject.handle_two_factor(response)
        end.to raise_error(Spaceship::Tunes::Error)
      end

      context 'and pushMode is voice' do
        let(:phone_number) { '+49 123 4567880' }
        let(:phone_id) { 3 }

        it 'requests voice code' do
          bool = subject.handle_two_factor(response)
          expect(bool).to eq(true)

          # expected requests
          expect(WebMock).to have_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone').with(body: { phoneNumber: { id: phone_id }, mode: "voice" }).once
          expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode').with(body: { securityCode: { code: "123" }, phoneNumber: { id: phone_id }, mode: "voice" })
          expect(WebMock).to have_requested(:get, 'https://idmsa.apple.com/appleauth/auth/2sv/trust')
        end
      end

      context 'with trusted devices' do
        # make sure sms overrides device verification when env var is set
        it 'requests sms code, and submits code correctly' do
          bool = subject.handle_two_factor(response)
          expect(bool).to eq(true)

          expect(WebMock).to have_not_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode')
          expect(WebMock).to have_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone').with(body: { phoneNumber: { id: phone_id }, mode: "sms" }).once
          expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode').with(body: { securityCode: { code: "123" }, phoneNumber: { id: phone_id }, mode: "sms" })
        end
      end

      context 'with no trusted devices' do
        # sms fallback, will be sent automatically
        context "with exactly one phone number" do
          it "does not request sms code, and sends the correct request" do
            response = OpenStruct.new
            response.body = no_trusted_devices_response

            bool = subject.handle_two_factor(response)
            expect(bool).to eq(true)

            expect(WebMock).to have_not_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone')
            expect(WebMock).to have_not_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode')
            expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode').with(body: { securityCode: { code: "123" }, phoneNumber: { id: 1 }, mode: "sms" })
          end
        end

        context 'with at least two phone numbers' do
          # sets env var to the second phone number in this context
          let(:phone_number) { '+49 123 4567881' }
          let(:phone_id) { 2 }
          let(:response) do
            response = OpenStruct.new
            response.body = no_trusted_devices_two_numbers_response
            return response
          end

          # making sure we use env var for phone number selection
          it 'does not prompt user to choose number' do
            expect(subject).not_to receive(:choose_phone_number)

            bool = subject.handle_two_factor(response)
            expect(bool).to eq(true)
          end

          it 'requests sms code, and submits code correctly' do
            bool = subject.handle_two_factor(response)
            expect(bool).to eq(true)

            expect(WebMock).to have_not_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode')
            expect(WebMock).to have_requested(:put, 'https://idmsa.apple.com/appleauth/auth/verify/phone').with(body: { phoneNumber: { id: phone_id }, mode: "sms" }).once
            expect(WebMock).to have_requested(:post, 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode').with(body: { securityCode: { code: "123" }, phoneNumber: { id: phone_id }, mode: "sms" })
          end
        end
      end
    end

    context 'when Apple refuses a request' do
      let(:response) { OpenStruct.new(body: trusted_devices_response) }
      let(:device_code_url) { 'https://idmsa.apple.com/appleauth/auth/verify/trusteddevice/securitycode' }
      let(:phone_code_url) { 'https://idmsa.apple.com/appleauth/auth/verify/phone/securitycode' }
      let(:phone_url) { 'https://idmsa.apple.com/appleauth/auth/verify/phone' }
      let(:trust_url) { 'https://idmsa.apple.com/appleauth/auth/2sv/trust' }
      let(:too_many_codes) { "Too many verification codes have been sent. Enter the last code you received or try again later." }

      # The body of the 400s logged in #16126
      def refusal(code, message, key: "service_errors")
        { status: 400, body: { key => [{ code: code, message: message, suppressDismissal: false }], hasError: true }.to_json, headers: { 'Content-Type' => 'application/json' } }
      end

      def with_default_phone_number(&block)
        FastlaneSpec::Env.with_env_values('SPACESHIP_2FA_SMS_DEFAULT_PHONE_NUMBER' => '+49 123 4567885', &block)
      end

      ["Incorrect verification code.", nil].each do |message|
        it "stops after three wrong codes from a device (message: #{message.inspect})" do
          stub_request(:post, device_code_url).to_return(refusal("-21669", message))
          expect(subject).to receive(:ask_for_2fa_code).exactly(3).times.and_return('123')

          expect { subject.handle_two_factor(response) }.to raise_error(Spaceship::TwoFactorCodeRejected)
          expect(WebMock).to have_requested(:post, device_code_url).times(3)
          expect(WebMock).to have_not_requested(:get, trust_url)
        end
      end

      it 'asks again for a wrong code from the default phone number, without requesting another one' do
        stub_request(:post, phone_code_url).to_return(refusal("-21669", "Incorrect verification code."), { status: 204 })
        expect(subject).to receive(:ask_for_2fa_code).twice.and_return('123', '456')

        with_default_phone_number { expect(subject.handle_two_factor(response)).to eq(true) }
        expect(WebMock).to have_requested(:put, phone_url).once
        expect(WebMock).to have_requested(:post, phone_code_url).with(body: { securityCode: { code: "456" }, phoneNumber: { id: 1 }, mode: "sms" }).once
      end

      it 'asks again for a wrong code from the chosen phone number, without choosing or requesting again' do
        response.body = no_trusted_devices_two_numbers_response
        stub_request(:post, phone_code_url).to_return(refusal("-21669", "Incorrect verification code."), { status: 204 })
        expect(subject).to receive(:choose_phone_number).once.and_return("+49 ••••• •••••81")
        expect(subject).to receive(:ask_for_2fa_code).twice.and_return('123', '456')

        expect(subject.handle_two_factor(response)).to eq(true)
        expect(WebMock).to have_requested(:put, phone_url).once
        expect(WebMock).to have_requested(:post, phone_code_url).with(body: { securityCode: { code: "456" }, phoneNumber: { id: 2 }, mode: "sms" }).once
      end

      it 'still requests another code after a wrong one reported in serviceErrors' do
        stub_request(:post, phone_code_url).to_return(refusal("-21669", "Incorrect verification code.", key: "serviceErrors"), { status: 204 })

        with_default_phone_number { expect(subject.handle_two_factor(response)).to eq(true) }
        expect(WebMock).to have_requested(:put, phone_url).twice
      end

      it "shows any other reason for refusing the code, and continues" do
        stub_request(:post, phone_code_url).to_return(refusal("-1", too_many_codes))
        expect(subject).to receive(:ask_for_2fa_code).once.and_return('123')

        with_default_phone_number do
          expect { expect(subject.handle_two_factor(response)).to eq(true) }
            .to output(/^Apple answered 400 to the request to check the code\. #{Regexp.escape(too_many_codes)} \(-1\)$/).to_stdout
        end
        expect(WebMock).to have_requested(:put, phone_url).once
        expect(WebMock).to have_requested(:post, phone_code_url).once
        expect(WebMock).to have_requested(:get, trust_url).once
      end

      it 'shows the status when there is no reason, and continues' do
        stub_request(:post, device_code_url).to_return(status: 412, body: '{"authType":"hsa2"}', headers: { 'Content-Type' => 'application/json' })

        expect { expect(subject.handle_two_factor(response)).to eq(true) }
          .to output(/^Apple answered 412 to the request to check the code\.$/).to_stdout
        expect(WebMock).to have_requested(:get, trust_url).once
      end

      it 'shows why no code was sent, and still asks for the last one' do
        stub_request(:put, phone_url).to_return(refusal("-1", too_many_codes))
        expect(subject).to receive(:ask_for_2fa_code).once.and_return('123')

        expect { subject.request_two_factor_code_from_phone(1, "+49 •••• •••••85", 6) }
          .to output("Apple answered 400 to the request to send a code to +49 •••• •••••85. #{too_many_codes} (-1)\n").to_stdout
      end

      it 'still stops without asking when no code was sent, reported in serviceErrors' do
        # The error of #28816
        stub_request(:put, phone_url).to_return(refusal("-28248", "Verification codes can’t be sent to this phone number at this time. Please try again later.", key: "serviceErrors"))
        expect(subject).not_to receive(:ask_for_2fa_code)

        expect do
          expect { subject.request_two_factor_code_from_phone(1, "+49 •••• •••••85", 6) }.to raise_error(Spaceship::Tunes::Error, /-28248/)
        end.not_to output.to_stdout
      end

      it 'shows that the session is not trusted, and still stores it' do
        stub_request(:get, trust_url).to_return(refusal("-20528", "Error Description not available"))
        expect(subject).to receive(:store_cookie)

        expect { expect(subject.handle_two_factor(response)).to eq(true) }
          .to output(/^Apple answered 400 to the request to trust this session\. Error Description not available \(-20528\)$/).to_stdout
      end

      it 'says nothing when Apple answers 204' do
        stub_request(:post, device_code_url).to_return(status: 204)
        stub_request(:get, trust_url).to_return(status: 204)

        expect { expect(subject.handle_two_factor(response)).to eq(true) }.not_to output(/Apple answered/).to_stdout
      end
    end
  end
end

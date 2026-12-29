require 'digest'
require 'timeout'

describe Spaceship::Portal::Agreement do
  include_examples "common spaceship login", true

  let(:base) { "https://developer.apple.com/services-account/QH65B2/account" }
  let(:accept_url) { "#{base}/acceptAgreements" }
  let(:text_url) { "https://developer.apple.com/services-account/agreement/NEW1234567/content/pdf" }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:team_id) { "XXXXXXXXXX" }
  let(:text) { "%PDF-1.7\nThe full text\n%%EOF\n" }
  let(:sha256) { Digest::SHA256.hexdigest(text) }

  let(:old_row) do
    { agreementId: "OLD1234567", title: "Example License Agreement", version: "1", status: "active",
      dateEffective: 1_600_000_000_000, dateAccepted: 1_600_000_100_000 }
  end
  let(:new_row) do
    { agreementId: "NEW1234567", title: "Example License Agreement", version: "2", status: "active",
      dateEffective: 1_700_000_000_000, dateAccepted: 0, dateAgreeBy: 1_710_000_000_000,
      agreementDownloadUrl: "/services-account/agreement/NEW1234567/content/pdf" }
  end
  let(:accepted_row) { new_row.merge(dateAccepted: 1_700_000_100_000) }

  before do
    Spaceship::PortalClient.send(:const_get, :SENT_ACCEPTANCES).clear
    Spaceship.login
    stub_history([old_row, new_row])
    stub_outstanding([{ agreementId: "NEW1234567" }])
    stub_request(:get, text_url).to_return(status: 200, body: text, headers: { 'Content-Type' => 'application/pdf' })
    allow_any_instance_of(Spaceship::Client).to receive(:sleep)
  end

  # One list of rows per request, the last one is repeated
  def stub_history(*answers)
    responses = answers.map { |rows| { status: 200, body: { resultCode: 0, agreements: rows }.to_json, headers: json } }
    stub_request(:post, "#{base}/getAgreementHistory").with(body: { teamId: team_id }.to_json).to_return(*responses)
  end

  def stub_outstanding(*answers)
    responses = answers.map { |rows| { status: 200, body: { resultCode: 0, notifications: { agreementsOutstanding: rows } }.to_json, headers: json } }
    stub_request(:post, "#{base}/getNotifications").with(body: { teamId: team_id }.to_json).to_return(*responses)
  end

  # What Apple returns if it accepts: the pending rows until it was sent, then the accepted one
  def stub_accepted_afterwards
    stub_history([old_row, new_row], [old_row, new_row], [old_row, accepted_row])
    stub_outstanding([{ agreementId: "NEW1234567" }], [{ agreementId: "NEW1234567" }], [])
  end

  def stub_accept(body: { resultCode: 0 }.to_json, status: 200, headers: json)
    stub_request(:post, accept_url).to_return(status: status, body: body, headers: headers)
  end

  def pending
    described_class.pending(team_id: team_id).first
  end

  describe '.all' do
    it 'returns the accepted and the pending agreements' do
      old, new = described_class.all(team_id: team_id)

      expect([old.id, old.title, old.version, old.status, old.team_id]).to eq(["OLD1234567", "Example License Agreement", "1", "active", team_id])
      expect([old.pending?, old.accepted?, old.accepted_at, old.agree_by]).to eq([false, true, Time.at(1_600_000_100).utc, nil])
      expect([new.pending?, new.accepted?, new.accepted_at, new.agree_by]).to eq([true, false, nil, Time.at(1_710_000_000).utc])
      expect(new.effective_at).to eq(Time.at(1_700_000_000).utc)
    end

    it 'sends the headers of the website' do
      described_class.all(team_id: team_id)

      %w(getAgreementHistory getNotifications).each do |name|
        expect(a_request(:post, "#{base}/#{name}").with(headers: Spaceship::PortalClient::AGREEMENT_HEADERS)).to have_been_made.once
      end
    end

    it 'does not use the selected team' do
      Spaceship::Portal.client.team_id = "ANOTHERTEAM"

      expect(described_class.all(team_id: team_id).count).to eq(2)
    end

    it 'needs the ID of a team of the user' do
      expect { described_class.all }.to raise_error(ArgumentError, /team_id/)
      [nil, "", " "].each { |id| expect { described_class.all(team_id: id) }.to raise_error(ArgumentError, "Pass the ID of the team") }
      expect { described_class.all(team_id: "UNKNOWNTEAM") }.to raise_error(ArgumentError, /no team with the ID 'UNKNOWNTEAM'/)
    end

    it 'fails when Apple reports an error with status 200' do
      %w(getAgreementHistory getNotifications).each do |name|
        stub_request(:post, "#{base}/#{name}").to_return(status: 200, body: { resultCode: 3100, userString: "Unknown team", agreements: [], notifications: {} }.to_json, headers: json)
        expect { described_class.all(team_id: team_id) }.to raise_error(Spaceship::UnexpectedResponse, /Unknown team/)
        stub_history([])
      end
    end

    it 'fails when the lists are missing' do
      stub_history(nil)
      expect { described_class.all(team_id: team_id) }.to raise_error(Spaceship::UnexpectedResponse, /no list of agreements/)

      stub_history([{ title: "No ID" }])
      expect { described_class.all(team_id: team_id) }.to raise_error(Spaceship::UnexpectedResponse, /no list of agreements/)

      stub_history([])
      stub_request(:post, "#{base}/getNotifications").to_return(status: 200, body: { resultCode: 0 }.to_json, headers: json)
      expect { described_class.all(team_id: team_id) }.to raise_error(Spaceship::UnexpectedResponse, /no notifications/)
    end

    it 'compares numbers with strings' do
      stub_history([new_row.merge(agreementId: 1234, version: 2), old_row.merge(version: "")])
      stub_outstanding([{ agreementId: "1234", version: "2" }])

      agreements = described_class.all(team_id: team_id)
      expect(agreements.map(&:id)).to eq(["1234", "OLD1234567"])
      expect(agreements.map(&:version)).to eq(["2", nil])
      expect(agreements.map(&:pending?)).to eq([true, false])
    end

    it 'fails when a date is not a number' do
      stub_history([new_row.merge(dateEffective: "2026-01-01")])

      expect { pending.effective_at }.to raise_error(Spaceship::UnexpectedResponse, /a date that is not a number/)
    end
  end

  describe '.pending' do
    it 'is empty when nothing is pending' do
      stub_history([old_row])
      stub_request(:post, "#{base}/getNotifications").to_return(status: 200, body: { resultCode: 0, notifications: {} }.to_json, headers: json)

      expect(described_class.pending(team_id: team_id)).to eq([])
    end

    it 'only includes what Apple asks for' do
      stub_outstanding([])

      expect(described_class.pending(team_id: team_id)).to eq([])
    end

    it 'does not include a version that was accepted, also before it takes effect' do
      stub_history([accepted_row.merge(dateEffective: 4_000_000_000_000)])
      stub_outstanding([])
      expect(described_class.pending(team_id: team_id)).to eq([])
      expect(described_class.all(team_id: team_id).map(&:accepted?)).to eq([true])

      stub_outstanding([{ agreementId: "NEW1234567", version: "2" }])
      expect(described_class.pending(team_id: team_id)).to eq([])
      expect(described_class.all(team_id: team_id).map(&:accepted?)).to eq([false])
    end

    it 'includes one without a version next to the accepted one with the same ID' do
      stub_history([accepted_row])

      expect(described_class.pending(team_id: team_id).map { |agreement| [agreement.id, agreement.version] }).to eq([["NEW1234567", nil]])
    end

    it 'takes what the history does not have from the notifications' do
      stub_history([new_row.merge(dateAgreeBy: 0, agreementDownloadUrl: "")])
      stub_outstanding([{ agreementId: "NEW1234567", title: "", dateAgreeBy: 1_710_000_000_000, agreementDownloadUrl: new_row[:agreementDownloadUrl] }])

      expect(pending.agree_by).to eq(Time.at(1_710_000_000).utc)
      expect(pending.title).to eq("Example License Agreement")
      expect(pending.download).to eq(text)
    end

    it 'includes an outstanding agreement that is not in the history, once' do
      stub_history([old_row])
      stub_outstanding([{ agreementId: "NEW1234567" }, { agreementId: "NEW1234567" }])

      expect(described_class.pending(team_id: team_id).map(&:id)).to eq(["NEW1234567"])
    end

    it 'keeps the same version of another agreement apart' do
      stub_history([new_row.merge(agreementId: "OTHER12345")])
      stub_outstanding([{ agreementId: "NEW1234567", version: "2" }])

      expect(described_class.pending(team_id: team_id).map(&:id)).to eq(["NEW1234567"])
    end

    it 'keeps an old version with the same ID apart' do
      stub_history([accepted_row.merge(version: "1")])
      stub_outstanding([{ agreementId: "NEW1234567", version: "2" }])

      expect(described_class.pending(team_id: team_id).map(&:version)).to eq(["2"])
    end
  end

  describe '#download' do
    it 'returns the PDF file' do
      expect(pending.download).to eq(text)
    end

    it 'compares the size, and asks for an uncompressed file for that' do
      stub_request(:get, text_url).to_return(status: 200, body: text, headers: { 'Content-Length' => text.bytesize.to_s })
      expect(pending.download).to eq(text)
      expect(a_request(:get, text_url).with(headers: { 'Accept-Encoding' => 'identity' })).to have_been_made.once

      stub_request(:get, text_url).to_return(status: 200, body: text, headers: { 'Content-Length' => (text.bytesize + 1).to_s })
      expect { pending.download }.to raise_error(Spaceship::UnexpectedResponse, /complete PDF file/)
    end

    it 'does not write the text to the log' do
      lines = []
      allow(Spaceship::Portal.client.logger).to receive(:debug) { |line| lines << line }

      pending.download

      expect(lines.grep(/The full text/)).to eq([])
      expect(lines).to include("<< GET #{text_url}: 200 [PDF file, #{text.bytesize} bytes]")
    end

    it 'fails without a link' do
      stub_history([new_row.merge(agreementDownloadUrl: "")])

      expect { pending.download }.to raise_error(Spaceship::UnexpectedResponse, /no link to the text/)
    end

    it 'does not send the session anywhere else' do
      ["http://developer.apple.com/a.pdf", "http://developer.apple.com:443/a.pdf", "https://example.com/a.pdf", "//example.com/a.pdf", "https://developer.apple.com@example.com/a.pdf", "https://developer.apple.com:444/a.pdf"].each do |url|
        stub_history([new_row.merge(agreementDownloadUrl: url)])
        expect { pending.download }.to raise_error(Spaceship::UnexpectedResponse, /not on/)
      end
    end

    it 'fails when the response is not a complete PDF file' do
      [
        { status: 200, body: "" },
        { status: 200, body: "<html>Sign in %%EOF</html>" },
        { status: 200, body: "%PDF-1.7\nThe full" },
        { status: 200, body: "%PDF-1.7\n%%EOF #{'x' * 1100}" },
        { status: 200, body: "{}", headers: json },
        { status: 404, body: text },
        { status: 302, body: text, headers: { 'Location' => 'https://example.com' } }
      ].each do |response|
        stub_request(:get, text_url).to_return(response)
        expect { pending.download }.to raise_error(Spaceship::UnexpectedResponse, /complete PDF file/)
      end
    end
  end

  describe '#accept!' do
    let(:agreement) { pending }

    def accept!(**changes)
      agreement.accept!(agreement_id: "NEW1234567", team_id: team_id, text_sha256: sha256, **changes)
    end

    def expect_not_sent(message, type: Spaceship::AgreementNotAccepted, **changes)
      stub_accept
      expect { accept!(**changes) }.to raise_error(type, message)
      expect(a_request(:post, accept_url)).not_to have_been_made
    end

    # `sleep` is stubbed
    def sleep_for_real
      Queue.new.pop(timeout: 5)
    end

    def expect_sent_once
      expect(a_request(:post, accept_url)).to have_been_made.once
    end

    it 'accepts one agreement of the team' do
      stub_accepted_afterwards
      stub_accept
      Spaceship::Portal.client.csrf_tokens = { 'csrf' => 'a-token' }

      accepted = accept!

      expect(accepted.id).to eq("NEW1234567")
      expect(accepted.accepted_at).to eq(Time.at(1_700_000_100).utc)
      request = a_request(:post, accept_url).with(
        body: { teamId: team_id, agreementIds: ["NEW1234567"] }.to_json,
        headers: Spaceship::PortalClient::AGREEMENT_HEADERS.merge('csrf' => 'a-token')
      )
      expect(request).to have_been_made.once
      expect_sent_once
    end

    describe 'sends nothing' do
      it 'without all of the arguments' do
        [:agreement_id, :team_id, :text_sha256].each do |name|
          arguments = { agreement_id: "NEW1234567", team_id: team_id, text_sha256: sha256 }.except(name)
          expect { agreement.accept!(**arguments) }.to raise_error(ArgumentError, /#{name}/)
        end
      end

      it 'for another agreement' do
        expect_not_sent(/this is agreement 'NEW1234567'/, agreement_id: "OLD1234567")
        expect_not_sent(/this is agreement/, agreement_id: ["NEW1234567"])
        expect_not_sent(/this is agreement/, agreement_id: nil)
      end

      it 'for another team' do
        expect_not_sent(/of the team 'XXXXXXXXXX'/, team_id: "ANOTHERTEAM")
        expect_not_sent(/of the team 'XXXXXXXXXX'/, team_id: nil)
      end

      it 'for another text' do
        expect_not_sent(/its text is not the one/, text_sha256: Digest::SHA256.hexdigest("another text"))
        expect_not_sent(/its text is not the one/, text_sha256: nil)
        expect_not_sent(/its text is not the one/, text_sha256: "")
      end

      it 'when the text has changed since it was read' do
        agreement.download
        stub_request(:get, text_url).to_return(status: 200, body: text.sub("full", "new"))

        expect_not_sent(/its text is not the one/)
      end

      it 'when the text can not be fetched' do
        agreement
        stub_request(:get, text_url).to_return(status: 404)
        expect_not_sent(/complete PDF file/, type: Spaceship::UnexpectedResponse)

        stub_request(:get, text_url).to_timeout
        expect_not_sent(/./, type: Faraday::ConnectionFailed)
      end

      it 'when there is no text' do
        stub_history([new_row.except(:agreementDownloadUrl)])

        expect_not_sent(/no link to the text/, type: Spaceship::UnexpectedResponse, text_sha256: Digest::SHA256.hexdigest(""))
      end

      it 'when the title, the version, a date or the link has changed' do
        [{ title: "Another" }, { version: "3" }, { dateAgreeBy: 1 }, { agreementDownloadUrl: "/other.pdf" }].each do |change|
          stub_history([new_row], [new_row.merge(change)])
          read_before = pending
          stub_accept
          expect { read_before.accept!(agreement_id: "NEW1234567", team_id: team_id, text_sha256: sha256) }.to raise_error(Spaceship::AgreementNotAccepted, /it changed/)
        end
        expect(a_request(:post, accept_url)).not_to have_been_made
      end

      it 'when the notification has changed' do
        [{ title: "Another" }, { dateAgreeBy: 1 }, { agreementDownloadUrl: "/other.pdf" }, { somethingNew: true }].each do |change|
          stub_outstanding([{ agreementId: "NEW1234567" }], [{ agreementId: "NEW1234567" }.merge(change)])
          read_before = pending
          stub_accept
          expect { read_before.accept!(agreement_id: "NEW1234567", team_id: team_id, text_sha256: sha256) }.to raise_error(Spaceship::AgreementNotAccepted, /it changed/)
        end
        expect(a_request(:post, accept_url)).not_to have_been_made
      end

      it 'when the history and the notification contradict each other' do
        [{ title: "Another" }, { dateAgreeBy: 1 }, { agreementDownloadUrl: "/other.pdf" }].each do |change|
          stub_outstanding([{ agreementId: "NEW1234567" }.merge(change)])
          stub_accept
          expect { pending.accept!(agreement_id: "NEW1234567", team_id: team_id, text_sha256: sha256) }.to raise_error(Spaceship::AgreementNotAccepted, /does not say the same/)
        end
        expect(a_request(:post, accept_url)).not_to have_been_made
      end

      it 'when Apple does not ask for it' do
        stub_outstanding([])
        not_asked = described_class.all(team_id: team_id).last
        stub_accept

        expect { not_asked.accept!(agreement_id: "NEW1234567", team_id: team_id, text_sha256: sha256) }.to raise_error(Spaceship::AgreementNotAccepted, /does not ask for it/)
        expect(a_request(:post, accept_url)).not_to have_been_made
      end

      it 'when the agreement is gone' do
        stub_history([new_row], [old_row])
        stub_outstanding([{ agreementId: "NEW1234567" }], [])

        expect_not_sent(/does not list it exactly once/)
      end

      it 'when Apple lists it twice' do
        stub_history([new_row, new_row])

        expect_not_sent(/does not list it exactly once/)
      end

      it 'without a title or a version' do
        [{ title: "" }, { version: nil }].each do |change|
          stub_history([new_row.merge(change)])
          stub_accept
          expect { pending.accept!(agreement_id: "NEW1234567", team_id: team_id, text_sha256: sha256) }.to raise_error(Spaceship::AgreementNotAccepted, /no title or no version/)
        end
        expect(a_request(:post, accept_url)).not_to have_been_made
      end

      it 'when it is already accepted, also before it takes effect' do
        stub_history([accepted_row.merge(dateEffective: 4_000_000_000_000)])
        [[], [{ agreementId: "NEW1234567", version: "2" }]].each do |rows|
          stub_outstanding(rows)
          accepted = described_class.all(team_id: team_id).first
          stub_accept
          expect { accepted.accept!(agreement_id: "NEW1234567", team_id: team_id, text_sha256: sha256) }.to raise_error(Spaceship::AgreementNotAccepted, /was accepted on 2023-11-14/)
        end
        expect(a_request(:post, accept_url)).not_to have_been_made
      end

      it 'when the user is not the Account Holder' do
        agreement
        Spaceship::Portal.client.teams.first["currentTeamMember"]["teamMemberId"] = "ZZZZZZZZZZ"

        expect_not_sent(/only the Account Holder/)
      end
    end

    it 'accepts an agreement that takes effect later' do
      future = new_row.merge(dateEffective: 4_000_000_000_000)
      stub_history([future], [future], [future.merge(dateAccepted: 1_700_000_100_000)])
      stub_outstanding([{ agreementId: "NEW1234567" }], [{ agreementId: "NEW1234567" }], [])
      stub_accept

      expect(accept!.accepted_at).to eq(Time.at(1_700_000_100).utc)
      expect_sent_once
    end

    describe 'when Apple refuses it with status 200' do
      before { stub_accept(body: { resultCode: 2200, resultString: "Not allowed", userString: "Ask the Account Holder" }.to_json) }

      it 'fails if Apple still shows it as pending' do
        expect { accept! }.to raise_error(Spaceship::AgreementNotAccepted, /Apple refused .*Ask the Account Holder \(2200\)/) do |error|
          expect(error.show_github_issues).to be(false)
        end
        expect_sent_once
      end

      it 'returns it if Apple shows it as accepted' do
        stub_accepted_afterwards

        expect(accept!.accepted?).to be(true)
        expect_sent_once
      end

      it 'does not know the result if Apple shows it as neither' do
        stub_outstanding([{ agreementId: "NEW1234567" }], [{ agreementId: "NEW1234567" }], [])

        expect { accept! }.to raise_error(Spaceship::AgreementAcceptanceUnknown)
        expect_sent_once
      end

      it 'does not know the result if the agreements can not be read again' do
        agreement
        stub_request(:post, "#{base}/getNotifications").to_return(
          { status: 200, body: { resultCode: 0, notifications: { agreementsOutstanding: [{ agreementId: "NEW1234567" }] } }.to_json, headers: json },
          { status: 200, body: { resultCode: 1 }.to_json, headers: json }
        )

        expect { accept! }.to raise_error(Spaceship::AgreementAcceptanceUnknown)
        expect_sent_once
      end
    end

    describe 'sends it once' do
      before { allow(Spaceship::Portal.client).to receive(:do_login) }

      {
        'a 401' => { status: 401 },
        'a 403' => { status: 403 },
        'a 429' => { status: 429 },
        'a 500' => { status: 500 },
        'a 504 with a result code' => { status: 504, body: '{"resultCode":9999}', headers: { 'Content-Type' => 'application/json' } },
        'a 502' => { status: 502 },
        'a redirect' => { status: 302, headers: { 'Location' => 'https://developer.apple.com/other' } },
        'a response that is not JSON' => { status: 200, body: "<title>302 Found</title>" },
        'invalid JSON' => { status: 200, body: "{", headers: { 'Content-Type' => 'application/json' } },
        'no result code' => { status: 200, body: "{}", headers: { 'Content-Type' => 'application/json' } },
        'success, which Apple does not show' => { status: 200, body: '{"resultCode":0}', headers: { 'Content-Type' => 'application/json' } }
      }.each do |name, response|
        it "after #{name}, and says that the result is not known" do
          stub_request(:post, accept_url).to_return(response)

          expect { accept! }.to raise_error(Spaceship::AgreementAcceptanceUnknown, %r{not known whether .* Check on https://developer.apple.com/account}) do |error|
            expect(error.show_github_issues).to be(false)
          end
          expect_sent_once
        end
      end

      it 'after a timeout, and says that the result is not known' do
        [Net::ReadTimeout, Net::OpenTimeout, Errno::ECONNRESET, EOFError].each_with_index do |error, index|
          Spaceship::PortalClient.send(:const_get, :SENT_ACCEPTANCES).clear
          stub_request(:post, accept_url).to_raise(error)
          expect { accept! }.to raise_error(Spaceship::AgreementAcceptanceUnknown)
          expect(a_request(:post, accept_url)).to have_been_made.times(index + 1)
        end
      end

      it 'after a timeout, and succeeds if Apple shows it as accepted' do
        stub_accepted_afterwards
        stub_request(:post, accept_url).to_timeout

        expect(accept!.accepted?).to be(true)
        expect_sent_once
      end

      it 'and never again in this process, not even with another client or after an error' do
        stub_request(:post, accept_url).to_timeout
        expect { accept! }.to raise_error(Spaceship::AgreementAcceptanceUnknown)

        Spaceship::Portal.client = nil
        Spaceship.login
        again = pending
        2.times do
          expect(FastlaneCore::UI).not_to receive(:important)
          expect { again.accept!(agreement_id: "NEW1234567", team_id: team_id, text_sha256: sha256) }.to raise_error(Spaceship::AgreementAcceptanceUnknown, /was already sent, or was about to be, and it is not sent again until this process ends/)
        end
        expect_sent_once

        # Another version is another contract
        stub_accept
        Spaceship::Portal.client.send_agreement_acceptance(agreement_id: "NEW1234567", team_id: team_id, version: "3")
        expect(a_request(:post, accept_url)).to have_been_made.twice
      end

      it 'for each team and each agreement' do
        stub_accept
        pairs = [team_id, "ANOTHERTEAM"].product(["NEW1234567", "OTHER12345"])

        pairs.each { |team, id| Spaceship::Portal.client.send_agreement_acceptance(agreement_id: id, team_id: team, version: "2") }

        pairs.each do |team, id|
          expect { Spaceship::Portal.client.send_agreement_acceptance(agreement_id: id, team_id: team, version: "2") }.to raise_error(Spaceship::AgreementAcceptanceUnknown)
          expect(a_request(:post, accept_url).with(body: { teamId: team, agreementIds: [id] }.to_json)).to have_been_made.once
        end
      end

      it 'and says that the result is not known when a timeout of the caller runs out' do
        agreement
        stub_request(:post, accept_url).to_return do
          sleep_for_real
          { status: 200, body: '{"resultCode":0}' }
        end

        expect(FastlaneCore::UI).not_to receive(:important)
        expect { Timeout.timeout(0.5) { accept! } }.to raise_error(Spaceship::AgreementAcceptanceUnknown, /the time ran out/)
        expect_sent_once
      end

      it 'and passes an Interrupt on, after it said that the result is not known' do
        stub_request(:post, accept_url).to_raise(Interrupt)

        expect(FastlaneCore::UI).to receive(:important).with(/not known whether .* Check on/)
        expect { accept! }.to raise_error(Interrupt)
        expect_sent_once
      end

      it 'and passes an Interrupt while it reads again on, too' do
        agreement
        stub_accept
        stub_request(:post, "#{base}/getAgreementHistory").to_return({ status: 200, body: { resultCode: 0, agreements: [old_row, new_row] }.to_json, headers: json }).then.to_raise(Interrupt)

        expect(FastlaneCore::UI).to receive(:important).with(/not known whether .* Check on/)
        expect { accept! }.to raise_error(Interrupt)
        expect_sent_once
      end

      it 'and does not know the result when a date can not be read' do
        stub_history([new_row], [new_row], [new_row.merge(dateAccepted: "today")])
        stub_outstanding([{ agreementId: "NEW1234567" }], [{ agreementId: "NEW1234567" }], [])
        stub_accept

        expect { accept! }.to raise_error(Spaceship::AgreementAcceptanceUnknown)
        expect_sent_once
      end

      it 'and does not know the result when it can not be read again' do
        stub_accept
        agreement
        stub_request(:post, "#{base}/getAgreementHistory").to_return(
          { status: 200, body: { resultCode: 0, agreements: [new_row] }.to_json, headers: json },
          { status: 200, body: { resultCode: 1 }.to_json, headers: json }
        )

        expect { accept! }.to raise_error(Spaceship::AgreementAcceptanceUnknown)
        expect_sent_once
      end

      it 'and does not know the result when Apple shows another version as accepted' do
        stub_history([new_row], [new_row], [accepted_row.merge(version: "3")])
        stub_outstanding([{ agreementId: "NEW1234567" }], [{ agreementId: "NEW1234567" }], [])
        stub_accept

        expect { accept! }.to raise_error(Spaceship::AgreementAcceptanceUnknown)
        expect_sent_once
      end

      it 'and does not know the result when it is still outstanding' do
        stub_history([new_row], [new_row], [accepted_row])
        stub_outstanding([{ agreementId: "NEW1234567", version: "2" }])
        stub_accept

        expect { accept! }.to raise_error(Spaceship::AgreementAcceptanceUnknown)
        expect_sent_once
      end
    end
  end
end

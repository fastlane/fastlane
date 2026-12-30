require 'digest'
require 'spaceship/commands_generator'

describe Spaceship::AcceptAgreementRunner do
  let(:ui) { FastlaneCore::UI }
  let(:client) { double('client', user_email: "holder@example.com", teams: [{ "teamId" => "ABCDE12345", "name" => " Example Team " }]) }
  let(:text) { "%PDF-1.7\nThe full text\n%%EOF\n" }
  let(:agreement) do
    double('agreement', id: "NEW1234567", title: "Example License Agreement", version: "2", status: "active", effective_at: Time.at(1_700_000_000).utc, agree_by: Time.at(1_710_000_000).utc, download_url: "/a.pdf", download: text)
  end
  let(:runner) { described_class.new(agreement_id: "NEW1234567", team_id: "ABCDE12345", username: "holder@example.com") }
  let(:lines) { [] }
  let(:opened) { [] }
  let(:answers) { ["Example Team", "Example License Agreement"] }
  let(:confirmations) { [true, true] }

  before do
    allow(ui).to receive(:interactive?).and_return(true)
    allow($stdin).to receive(:tty?).and_return(true)
    [:message, :important, :success].each { |type| allow(ui).to receive(type) { |message| lines << message } }
    allow(ui).to receive(:input) do |question|
      lines << question
      answers.shift
    end
    allow(ui).to receive(:confirm) do |question|
      lines << question
      confirmations.shift
    end
    allow(Spaceship::Portal).to receive(:login).with("holder@example.com").and_return(client)
    allow(Spaceship::Portal::Agreement).to receive(:pending).with(team_id: "ABCDE12345", client: client).and_return([agreement])
    allow(FastlaneCore::Helper).to receive(:mac?).and_return(true)
    allow_any_instance_of(described_class).to receive(:system) do |_, command, path|
      expect(command).to eq("open")
      # Nobody else can change what is read. Windows does not have these permissions
      expect(File.stat(File.dirname(path)).mode & 0o077).to eq(0) unless FastlaneCore::Helper.windows?
      lines << "opened #{File.binread(path)}"
      opened << path
      true
    end
  end

  def expect_refused(message)
    expect(agreement).not_to receive(:accept!)
    expect { runner.run }.to raise_error(FastlaneCore::Interface::FastlaneError, message)
    expect(opened.select { |path| File.exist?(File.dirname(path)) }).to eq([])
  end

  it 'accepts the agreement after the full text was shown and the names were typed' do
    expect(agreement).to receive(:accept!).once.with(agreement_id: "NEW1234567", team_id: "ABCDE12345", text_sha256: Digest::SHA256.hexdigest(text)) do
      # Everything was shown before the first question
      shown = lines.take_while { |line| !line.start_with?("Have you read") }.join("\n")
      expect(shown).to include("opened #{text}", "Example License Agreement, version 2, status active, takes effect on 2023-11-14 22:13:20 UTC, to be accepted by 2024-03-09 16:00:00 UTC", "Example Team (ABCDE12345)", "holder@example.com", "can't be undone")
      double('accepted', accepted_at: Time.at(1_700_000_100).utc)
    end

    runner.run

    expect(answers).to be_empty
    expect(confirmations).to be_empty
    expect(lines.grep(/\?\z|:\z/)).to eq([
                                           "Have you read the full text of 'Example License Agreement', version 2?",
                                           "Do you agree to it in the name of the team Example Team (ABCDE12345)?",
                                           "To accept, type the name of the team, exactly as shown above:",
                                           "To accept, type the title of the agreement, exactly as shown above:"
                                         ])
    expect(lines.last).to eq("Apple shows the agreement as accepted on 2023-11-14 22:15:00 UTC")
    expect(File.exist?(File.dirname(opened.first))).to be(false)
  end

  it 'refuses without a terminal, before it logs in' do
    expect(Spaceship::Portal).not_to receive(:login)

    allow($stdin).to receive(:tty?).and_return(false)
    expect_refused(/interactive terminal/)

    allow($stdin).to receive(:tty?).and_return(true)
    allow(ui).to receive(:interactive?).and_return(false)
    expect_refused(/interactive terminal/)
  end

  it 'needs a team ID, and ignores the one of the environment' do
    FastlaneSpec::Env.with_env_values('FASTLANE_TEAM_ID' => 'ABCDE12345') do
      [nil, " "].each do |team_id|
        expect(Spaceship::Portal).not_to receive(:login)
        expect { described_class.new(agreement_id: "NEW1234567", team_id: team_id, username: "holder@example.com").run }.to raise_error(FastlaneCore::Interface::FastlaneError, /--team_id/)
      end
    end
  end

  it 'refuses a team that the user is not in' do
    allow(client).to receive(:teams).and_return([])

    expect_refused(/no team with the ID 'ABCDE12345'/)
  end

  it 'refuses when Apple does not say who is signed in, or how the team is called' do
    allow(client).to receive(:user_email).and_return(nil)
    expect_refused(/who is signed in/)

    allow(client).to receive(:user_email).and_return("holder@example.com")
    allow(client).to receive(:teams).and_return([{ "teamId" => "ABCDE12345", "name" => " " }])
    expect_refused(/did not return the name of the team/)
  end

  it 'refuses when the user has not read the full text, or does not agree, before a name is typed' do
    { [false, true] => /Read the full text first. Nothing was accepted/, [true, false] => /You did not agree. Nothing was accepted/ }.each do |given, message|
      confirmations.replace(given)
      expect_refused(message)
    end
    expect(answers).to eq(["Example Team", "Example License Agreement"])
  end

  it 'refuses when the name of the team is not typed exactly' do
    ["", "y", "example team", "ABCDE12345"].each do |answer|
      confirmations.replace([true, true])
      answers.replace([answer, "Example License Agreement"])
      expect_refused(/That is not the name of the team/)
    end
  end

  it 'refuses when the title is not typed exactly' do
    ["", "y", "Example License"].each do |answer|
      confirmations.replace([true, true])
      answers.replace(["Example Team", answer])
      expect_refused(/That is not the title of the agreement/)
    end
  end

  it 'refuses when the full text can not be opened' do
    allow_any_instance_of(described_class).to receive(:system).and_return(false)
    expect_refused(/Could not open the full text/)

    allow_any_instance_of(described_class).to receive(:system).and_return(true)
    allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)
    expect_refused(/Could not open the full text/)
  end

  it 'refuses when the full text can not be fetched' do
    allow(agreement).to receive(:download).and_raise(Spaceship::UnexpectedResponse, "Apple has no text of this agreement")
    expect(agreement).not_to receive(:accept!)

    expect { runner.run }.to raise_error(Spaceship::UnexpectedResponse)
  end

  it 'shows the pending agreements without an ID' do
    expect(agreement).not_to receive(:download)

    [nil, " "].each do |id|
      described_class.new(agreement_id: id, team_id: "ABCDE12345", username: "holder@example.com").run
      expect(lines.pop).to eq("The pending agreements of the team Example Team (ABCDE12345):\n- NEW1234567: Example License Agreement, version 2, status active, takes effect on 2023-11-14 22:13:20 UTC, to be accepted by 2024-03-09 16:00:00 UTC")
    end

    allow(Spaceship::Portal::Agreement).to receive(:pending).and_return([])
    described_class.new(agreement_id: nil, team_id: "ABCDE12345", username: "holder@example.com").run
    expect(lines).to eq(["The pending agreements of the team Example Team (ABCDE12345):\nnone"])
  end

  it 'refuses an ID that is not pending, or that is there twice' do
    other = described_class.new(agreement_id: "OLD1234567", team_id: "ABCDE12345", username: "holder@example.com")
    expect { other.run }.to raise_error(FastlaneCore::Interface::FastlaneError, /no pending agreement with the ID 'OLD1234567'.*- NEW1234567/m)

    allow(Spaceship::Portal::Agreement).to receive(:pending).and_return([agreement, agreement])
    expect_refused(/no pending agreement with the ID 'NEW1234567'/)
  end

  it 'refuses without a title, a version or a link, before it opens or asks anything' do
    [:title, :version, :download_url].product([nil, " "]).each do |name, value|
      allow(agreement).to receive(name).and_return(value)
      expect(agreement).not_to receive(:download)
      expect_refused(%r{did not return .* on https://developer.apple.com/account instead})
      allow(agreement).to receive(name).and_return("something")
    end
    expect(opened).to eq([])
    expect(lines).to eq([])
  end

  it 'says where the full text is when it can not be deleted' do
    allow(agreement).to receive(:accept!).and_return(double('accepted', accepted_at: nil))
    allow(FileUtils).to receive(:remove_entry).and_call_original
    expect(FileUtils).to receive(:remove_entry).with(/agreement/).and_raise(Errno::EBUSY)

    runner.run

    expect(lines.last).to eq("Could not delete the full text of the agreement in #{File.dirname(opened.first)}")
    FileUtils.rm_rf(File.dirname(opened.first))
  end

  it 'uses the Apple ID of the Appfile, or asks for it' do
    expect(Spaceship::Portal).to receive(:login).with("appfile@example.com").and_return(client)
    allow(CredentialsManager::AppfileConfig).to receive(:try_fetch_value).with(:apple_id).and_return("appfile@example.com")
    described_class.new(agreement_id: nil, team_id: "ABCDE12345").run

    expect(Spaceship::Portal).to receive(:login).with("typed@example.com").and_return(client)
    allow(CredentialsManager::AppfileConfig).to receive(:try_fetch_value).with(:apple_id).and_return(nil)
    answers.replace(["typed@example.com"])
    described_class.new(agreement_id: nil, team_id: "ABCDE12345").run
  end

  describe 'the command' do
    def start(*args)
      stub_commander_runner_args(['accept_agreement', *args])
      Spaceship::CommandsGenerator.start
    end

    it 'passes the arguments' do
      expect(described_class).to receive(:new).with(agreement_id: "NEW1234567", team_id: "ABCDE12345", username: "holder@example.com").and_return(double(run: nil))

      start("NEW1234567", "--team_id", "ABCDE12345", "-u", "holder@example.com")
    end

    it 'does not take the team from the environment or the Appfile' do
      FastlaneSpec::Env.with_env_values('FASTLANE_TEAM_ID' => 'ABCDE12345', 'FASTLANE_ITC_TEAM_ID' => '1234') do
        allow(CredentialsManager::AppfileConfig).to receive(:try_fetch_value).and_return("ABCDE12345")
        expect(described_class).to receive(:new).with(agreement_id: "NEW1234567", team_id: nil, username: nil).and_return(double(run: nil))

        start("NEW1234567")
      end
    end

    it 'refuses more than one agreement' do
      expect(described_class).not_to receive(:new)

      expect { expect { start("NEW1234567", "OLD1234567", "--team_id", "ABCDE12345") }.to raise_error(SystemExit, /Usage/) }.to output(/Usage/).to_stderr
    end
  end

  describe 'with the requests' do
    include_examples "common spaceship login", true

    let(:base) { "https://developer.apple.com/services-account/QH65B2/account" }
    let(:row) do
      { agreementId: "NEW1234567", title: "Example License Agreement", version: "2", dateEffective: 1_700_000_000_000, dateAccepted: 0,
        agreementDownloadUrl: "/services-account/agreement/NEW1234567/content/pdf" }
    end

    before do
      Spaceship::PortalClient.send(:const_get, :SENT_ACCEPTANCES).clear
      allow(Spaceship::Portal).to receive(:login).and_call_original
      allow(Spaceship::Portal::Agreement).to receive(:pending).and_call_original
      allow_any_instance_of(Spaceship::PortalClient).to receive(:user_email).and_return("holder@example.com")
      stub_request(:get, "https://developer.apple.com/services-account/agreement/NEW1234567/content/pdf").to_return(status: 200, body: text)
      stub_request(:post, "#{base}/acceptAgreements").to_return(status: 200, body: { resultCode: 0 }.to_json, headers: { 'Content-Type' => 'application/json' })
      # Asked for twice, before the text is shown and before it is sent
      stub_list("getAgreementHistory", [row, row, row.merge(dateAccepted: 1_700_000_100_000)].map { |item| { agreements: [item] } })
      stub_list("getNotifications", [[row], [row], []].map { |rows| { notifications: { agreementsOutstanding: rows } } })
    end

    def stub_list(name, answers)
      responses = answers.map { |answer| { status: 200, body: answer.merge(resultCode: 0).to_json, headers: { 'Content-Type' => 'application/json' } } }
      stub_request(:post, "#{base}/#{name}").with(body: { teamId: "XXXXXXXXXX" }.to_json).to_return(*responses)
    end

    def start
      stub_commander_runner_args(["accept_agreement", "NEW1234567", "--team_id", "XXXXXXXXXX", "-u", username])
      Spaceship::CommandsGenerator.start
    end

    it 'accepts the agreement' do
      answers.replace(["SpaceShip", "Example License Agreement"])

      start

      expect(lines).to include("opened #{text}")
      expect(lines.last).to eq("Apple shows the agreement as accepted on 2023-11-14 22:15:00 UTC")
      expect(a_request(:post, "#{base}/acceptAgreements").with(body: { teamId: "XXXXXXXXXX", agreementIds: ["NEW1234567"] }.to_json)).to have_been_made.once
    end

    it 'sends nothing when a name is not typed exactly' do
      answers.replace(["SpaceShip", "yes"])

      expect { expect { start }.to raise_error(SystemExit, /That is not the title/) }.to output(/That is not the title/).to_stderr
      expect(a_request(:post, "#{base}/acceptAgreements")).not_to have_been_made
    end
  end
end

describe Spaceship::ConnectAPI::ResolutionCenterThread do
  let(:mock_tunes_client) { double('tunes_client') }
  let(:username) { 'spaceship@krausefx.com' }
  let(:password) { 'so_secret' }

  before do
    allow(mock_tunes_client).to receive(:team_id).and_return("123")
    allow(mock_tunes_client).to receive(:select_team)
    allow(mock_tunes_client).to receive(:csrf_tokens)
    allow(Spaceship::TunesClient).to receive(:login).and_return(mock_tunes_client)
    Spaceship::ConnectAPI.login(username, password, use_portal: false, use_tunes: true)
  end

  describe '#Spaceship::ConnectAPI' do
    it '#post_resolution_center_draft_message' do
      ConnectAPIStubbing::Tunes.stub_create_resolution_center_draft_message

      response = Spaceship::ConnectAPI.post_resolution_center_draft_message(thread_id: "123456789-thread", message_body: "First line<br>Second line")
      expect(response).to be_an_instance_of(Spaceship::ConnectAPI::Response)

      model = response.first
      expect(model).to be_an_instance_of(Spaceship::ConnectAPI::ResolutionCenterDraftMessage)
      expect(model.id).to eq("123456789-draft")
      expect(model.message_body).to eq("First line<br>Second line")
    end
  end

  describe '#reply' do
    let(:thread) { Spaceship::ConnectAPI::ResolutionCenterThread.new("123456789-thread", {}) }

    def draft_with(message_body)
      { body: hash_including("data" => hash_including("attributes" => { "messageBody" => message_body })) }
    end

    it 'saves a draft on the thread and sends it' do
      ConnectAPIStubbing::Tunes.stub_get_resolution_center_threads
      draft_request = ConnectAPIStubbing::Tunes.stub_create_resolution_center_draft_message.with(body: {
        data: {
          type: "resolutionCenterDraftMessages",
          attributes: { messageBody: "First line<br>Second line" },
          relationships: { resolutionCenterThread: { data: { type: "resolutionCenterThreads", id: "123456789-thread" } } }
        }
      })
      message_request = ConnectAPIStubbing::Tunes.stub_create_resolution_center_message.with(body: {
        data: {
          type: "resolutionCenterMessages",
          relationships: { createFromDraftMessage: { data: { type: "resolutionCenterDraftMessages", id: "123456789-draft" } } }
        }
      })

      thread = Spaceship::ConnectAPI::ResolutionCenterThread.all(filter: { reviewSubmission: "123456789" }).first
      message = thread.reply(text: "First line\nSecond line")

      expect(draft_request).to have_been_requested.once
      expect(message_request).to have_been_requested.once
      expect(message).to be_an_instance_of(Spaceship::ConnectAPI::ResolutionCenterMessage)
      expect(message.id).to eq("123456789-message")
      expect(message.message_body).to eq("First line<br>Second line")
    end

    it 'escapes the characters that HTML would swallow' do
      draft_request = ConnectAPIStubbing::Tunes.stub_create_resolution_center_draft_message.with(draft_with("Settings &gt; Terms &amp; Privacy, then &lt;Accept&gt;"))
      ConnectAPIStubbing::Tunes.stub_create_resolution_center_message

      thread.reply(text: "Settings > Terms & Privacy, then <Accept>")
      expect(draft_request).to have_been_requested.once
    end

    it 'keeps blank lines and Windows line endings, and drops the surrounding ones' do
      draft_request = ConnectAPIStubbing::Tunes.stub_create_resolution_center_draft_message.with(draft_with("First line<br><br>Second line"))
      ConnectAPIStubbing::Tunes.stub_create_resolution_center_message

      thread.reply(text: "\nFirst line\r\n\r\nSecond line\n")
      expect(draft_request).to have_been_requested.once
    end

    [nil, "", " \n"].each do |text|
      it "refuses #{text.inspect} without a request" do
        expect(Spaceship::ConnectAPI).not_to receive(:post_resolution_center_draft_message)
        expect(Spaceship::ConnectAPI).not_to receive(:post_resolution_center_message)

        expect { thread.reply(text: text) }.to raise_error(ArgumentError, /can't be empty/)
      end
    end

    it 'sends nothing when Apple refuses the draft' do
      errors = { errors: [{ status: "409", title: "The request cannot be fulfilled.", detail: "Cannot add draft message to closed thread" }] }
      stub_request(:post, "https://appstoreconnect.apple.com/iris/v1/resolutionCenterDraftMessages").
        to_return(status: 409, body: errors.to_json, headers: { 'Content-Type' => 'application/json' })
      message_request = ConnectAPIStubbing::Tunes.stub_create_resolution_center_message

      expect { thread.reply(text: "First line") }.to raise_error(Spaceship::UnexpectedResponse, /closed thread/)
      expect(message_request).not_to have_been_requested
    end

    it 'does not send the message again after a timeout' do
      ConnectAPIStubbing::Tunes.stub_create_resolution_center_draft_message
      message_request = stub_request(:post, "https://appstoreconnect.apple.com/iris/v1/resolutionCenterMessages").to_raise(Net::ReadTimeout)

      expect { thread.reply(text: "First line") }.to raise_error(Faraday::TimeoutError)
      expect(message_request).to have_been_requested.once
    end

    it 'uses the given client' do
      client = double('connect_api_client')
      draft = double('response', to_models: [double('draft', id: "other-draft")])
      expect(client).to receive(:post_resolution_center_draft_message).with(thread_id: "123456789-thread", message_body: "First line").and_return(draft)
      expect(client).to receive(:post_resolution_center_message).with(draft_message_id: "other-draft").and_return(double('response', to_models: []))

      thread.reply(client: client, text: "First line")
    end
  end
end

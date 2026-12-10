describe Spaceship::ConnectAPI::Build do
  include_examples "common spaceship login"

  describe '#Spaceship::ConnectAPI' do
    it '#get_builds' do
      response = Spaceship::ConnectAPI.get_builds
      expect(response).to be_an_instance_of(Spaceship::ConnectAPI::Response)

      expect(response.count).to eq(2)
      response.each do |model|
        expect(model).to be_an_instance_of(Spaceship::ConnectAPI::Build)
      end

      model = response.first
      expect(model.id).to eq("123456789")
      expect(model.version).to eq("225")
      expect(model.uploaded_date).to eq("2019-04-30T17:16:21-07:00")
      expect(model.expiration_date).to eq("2019-07-29T17:16:21-07:00")
      expect(model.expired).to eq(false)
      expect(model.min_os_version).to eq("10.3")
      expect(model.icon_asset_token).to eq({
        "templateUrl" => "https://is3-ssl.mzstatic.com/image/thumb/Purple/v4/97/f3/8a/97f38a96-38df-b4a0-8e93-cbb7c1f5ecd8/Icon-83.5@2x.png.png/{w}x{h}bb.{f}",
        "width" => 167,
        "height" => 167
      })
      expect(model.processing_state).to eq("VALID")
      expect(model.uses_non_exempt_encryption).to eq(false)
    end
  end

  describe '.all paging' do
    let(:client) { double("client") }

    # A response with a build per platform, numbered from `first`, linking to `next_url` when given
    def page(first, platforms, next_url: nil)
      data = platforms.each_with_index.map do |platform, i|
        { "type" => "builds", "id" => (first + i).to_s, "attributes" => {},
          "relationships" => { "preReleaseVersion" => { "data" => { "type" => "preReleaseVersions", "id" => platform } } } }
      end
      included = platforms.uniq.map { |platform| { "type" => "preReleaseVersions", "id" => platform, "attributes" => { "platform" => platform } } }
      body = { "data" => data, "included" => included, "links" => next_url ? { "next" => next_url } : {} }
      Spaceship::ConnectAPI::Response.new(body: body, client: client)
    end

    it "reads every page of 200 builds when no limit is given" do
      expect(client).to receive(:get_builds).with(hash_including(limit: 200)).and_return(page(1, ["IOS"] * 200, next_url: "page2"))
      expect(client).to receive(:get).with("page2").and_return(page(201, ["IOS"] * 5))

      expect(described_class.all(client: client, app_id: "1").count).to eq(205)
    end

    it "stops once limit builds of the platform are read" do
      expect(client).to receive(:get_builds).with(hash_including(limit: 2)).and_return(page(1, %w(MAC_OS IOS), next_url: "page2"))
      expect(client).to receive(:get).with("page2").and_return(page(3, %w(IOS MAC_OS), next_url: "page3"))
      expect(client).not_to receive(:get).with("page3")

      expect(described_class.all(client: client, app_id: "1", platform: "IOS", limit: 2).map(&:id)).to eq(%w(2 3))
    end
  end

  describe '#fetch_install_count' do
    # Shaped like Apple's answer: one data point per period, the counts in "values"
    let(:usages) do
      { data: [{ type: "betaBuildUsages", dataPoints: [
        { start: "2025-12-07", end: "2026-06-07", values: { installCount: 2, sessionCount: 52, inviteCount: 5 } },
        { start: "2026-06-07", end: "2026-12-07", values: { installCount: 3, sessionCount: 0, inviteCount: 5 } }
      ] }], links: {}, meta: { paging: { total: 1, limit: 50 } } }.to_json
    end

    it 'sums the installs of the betaBuildUsages data points' do
      stub_request(:get, "https://appstoreconnect.apple.com/iris/v1/builds/123456789/metrics/betaBuildUsages").
        to_return(status: 200, body: usages, headers: { 'Content-Type' => 'application/json' })

      expect(Spaceship::ConnectAPI::Build.new("123456789", {}).fetch_install_count).to eq(5)
    end

    context 'with an App Store Connect API key' do
      before { Spaceship::ConnectAPI.token = Spaceship::ConnectAPI::Token.from_json_file(File.expand_path("../fixtures/asc_key.json", __dir__)) }
      after { Spaceship::ConnectAPI.token = nil }

      it 'asks the documented API' do
        stub_request(:get, "https://api.appstoreconnect.apple.com/v1/builds/123456789/metrics/betaBuildUsages").
          to_return(status: 200, body: usages, headers: { 'Content-Type' => 'application/json' })

        expect(Spaceship::ConnectAPI::Build.new("123456789", {}).fetch_install_count).to eq(5)
      end
    end
  end
end

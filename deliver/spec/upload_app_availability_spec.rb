require 'deliver/options'
require 'deliver/upload_app_availability'

describe Deliver::UploadAppAvailability do
  let(:uploader) { described_class.new }
  let(:client) { Spaceship::ConnectAPI::Client.new(token: double('token', text: 'token', expired?: false, in_house: false)) }
  let(:hostname) { 'https://api.appstoreconnect.apple.com/' }
  let(:app_id) { 'app-id' }
  let(:availability_id) { 'availability-id' }
  let(:app_url) { "#{hostname}v1/apps/#{app_id}/appAvailabilityV2" }
  let(:territories_url) { "#{hostname}v2/appAvailabilities/#{availability_id}/territoryAvailabilities" }
  let(:create_url) { "#{hostname}v2/appAvailabilities" }
  let(:options) { { initial_availability_territories: ['USA'] } }

  before do
    allow(Deliver).to receive(:cache).and_return(app: Spaceship::ConnectAPI::App.new(app_id, {}))
    allow(Spaceship::ConnectAPI).to receive(:client).and_return(client)
  end

  def json(body = nil, status: 200, **data)
    { status: status, body: (body || data).to_json, headers: { 'Content-Type' => 'application/json' } }
  end

  def missing(type = 'appAvailabilities')
    json({ errors: [{ code: 'NOT_FOUND', detail: "There is no resource of type '#{type}' with id '#{app_id}'" }] }, status: 404)
  end

  def configured(future: false)
    json(data: { type: 'appAvailabilities', id: availability_id, attributes: { availableInNewTerritories: future } })
  end

  def catalog
    rows = [{ type: 'territories', id: 'CAN' }, { type: 'territories', id: 'USA' }]
    stub_request(:get, "#{hostname}v1/territories").to_return(json(data: rows, links: {}))
  end

  def territory_page(territory, available, next_url: nil, preorder: false, total: nil)
    json(
      data: [{
        type: 'territoryAvailabilities', id: "row-#{territory}",
        attributes: { available: available, preOrderEnabled: preorder },
        relationships: { territory: { data: { type: 'territories', id: territory } } }
      }],
      included: [{ type: 'territories', id: territory }],
      links: { next: next_url },
      meta: { paging: { total: total } }
    )
  end

  def territory_read(first)
    stub_request(:get, territories_url).with(query: { include: 'territory', limit: '200' }).to_return(first)
  end

  it 'does not contact Apple unless storefront setup is requested' do
    expect(uploader.prepare({})).to be_nil
    expect(a_request(:get, app_url)).not_to have_been_made
  end

  it 'validates storefront IDs when configuring Deliver' do
    config_options = Deliver::Options.available_options
    expect(FastlaneCore::Configuration.create(config_options, initial_availability_territories: 'USA,CAN')[:initial_availability_territories]).to eq(['USA', 'CAN'])

    [[], ['US'], [123]].each do |invalid|
      expect do
        FastlaneCore::Configuration.create(config_options, initial_availability_territories: invalid)
      end.to raise_error(FastlaneCore::Interface::FastlaneError, /three-letter storefront IDs/)
    end
    expect(a_request(:get, app_url)).not_to have_been_made
  end

  it 'rejects live-version edits before making requests' do
    expect { uploader.prepare(options.merge(edit_live: true)) }.to raise_error(FastlaneCore::Interface::FastlaneError, /live version/)
    expect(a_request(:get, app_url)).not_to have_been_made
  end

  it 'creates US-only availability once, then reads it back across pages using the returned ID' do
    lookup = stub_request(:get, app_url).to_return(missing, json(data: nil), configured)
    catalog
    page_two = "#{territories_url}?cursor=second"
    territory_read(territory_page('CAN', false, next_url: page_two, total: 2))
    next_page = stub_request(:get, page_two).to_return(territory_page('USA', true))
    create = stub_request(:post, create_url).with do |request|
      payload = JSON.parse(request.body)
      data = payload.fetch('data')
      rows = payload.fetch('included')
      relationships = data.fetch('relationships')
      data['type'] == 'appAvailabilities' &&
        data['attributes'] == { 'availableInNewTerritories' => false } &&
        relationships.dig('app', 'data') == { 'type' => 'apps', 'id' => app_id } &&
        relationships.dig('territoryAvailabilities', 'data') == rows.map { |row| row.slice('type', 'id') } &&
        rows.to_h { |row| [row.dig('relationships', 'territory', 'data', 'id'), row.fetch('attributes')] } ==
          { 'CAN' => { 'available' => false }, 'USA' => { 'available' => true } }
    end.to_return(json({ data: { type: 'appAvailabilities', id: availability_id } }, status: 201))

    apply = uploader.prepare(options)
    expect(create).not_to have_been_requested
    apply.call
    expect(lookup).to have_been_requested.times(3)
    expect(create).to have_been_requested.once
    expect(next_page).to have_been_requested.once
  end

  it 'leaves matching existing availability untouched' do
    stub_request(:get, app_url).to_return(configured)
    territory_read(territory_page('USA', true))
    uploader.prepare(options).call
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'stops if availability was configured differently between preflight and write' do
    stub_request(:get, app_url).to_return(missing, configured)
    catalog
    territory_read(territory_page('CAN', true))
    apply = uploader.prepare(options)
    expect { apply.call }.to raise_error(FastlaneCore::Interface::FastlaneError, /configured differently/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'refuses to overwrite an existing future-territories setting' do
    stub_request(:get, app_url).to_return(configured(future: true))
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /configured differently/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'does not classify a missing future-territories setting as a mismatch' do
    stub_request(:get, app_url).to_return(json(data: { type: 'appAvailabilities', id: availability_id, attributes: {} }))
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not verify existing storefront availability/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'rejects a short catalog before creating availability' do
    stub_request(:get, app_url).to_return(missing)
    payload = { data: [{ type: 'territories', id: 'USA' }], links: {}, meta: { paging: { total: 2 } } }
    stub_request(:get, "#{hostname}v1/territories").to_return(json(payload))
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /territory catalog/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'does not accept a short availability list as a match' do
    stub_request(:get, app_url).to_return(configured)
    territory_read(territory_page('USA', true, total: 2))
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not verify existing storefront availability/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'rejects duplicate storefront IDs in the catalog before creating availability' do
    stub_request(:get, app_url).to_return(missing)
    rows = Array.new(2) { { type: 'territories', id: 'USA' } }
    stub_request(:get, "#{hostname}v1/territories").to_return(json(data: rows, links: {}, meta: { paging: { total: 2 } }))
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /territory catalog/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'rejects duplicate storefront IDs across availability pages' do
    stub_request(:get, app_url).to_return(configured)
    page_two = "#{territories_url}?cursor=second"
    territory_read(territory_page('USA', true, next_url: page_two, total: 2))
    stub_request(:get, page_two).to_return(territory_page('USA', false, total: 2))
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not verify existing storefront availability/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'does not verify a create when the read-back is shorter than reported' do
    stub_request(:get, app_url).to_return(missing, missing, configured)
    catalog
    page_two = "#{territories_url}?cursor=second"
    territory_read(territory_page('CAN', false, next_url: page_two, total: 3))
    stub_request(:get, page_two).to_return(territory_page('USA', true))
    create = stub_request(:post, create_url).to_return(json({ data: { type: 'appAvailabilities', id: availability_id } }, status: 201))
    expect { uploader.prepare(options).call }.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not verify/)
    expect(create).to have_been_requested.once
  end

  it 'does not verify a create when the read-back omits a catalog territory' do
    stub_request(:get, app_url).to_return(missing, missing, configured)
    catalog
    territory_read(territory_page('USA', true, total: 1))
    create = stub_request(:post, create_url).to_return(json({ data: { type: 'appAvailabilities', id: availability_id } }, status: 201))
    expect { uploader.prepare(options).call }.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not verify the new storefront availability/)
    expect(create).to have_been_requested.once
  end

  it 'does not treat an empty territory page as unconfigured' do
    stub_request(:get, app_url).to_return(configured)
    territory_read(json(data: [], links: {}))
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not verify existing storefront availability/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'rejects a catalog with no pagination links object before making a write' do
    stub_request(:get, app_url).to_return(missing)
    stub_request(:get, "#{hostname}v1/territories").to_return(json(data: [{ type: 'territories', id: 'USA' }]))
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /territory catalog/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'rejects an existing list with a next cursor but no next link' do
    stub_request(:get, app_url).to_return(configured)
    page = JSON.parse(territory_page('USA', true)[:body])
    page['meta']['paging']['nextCursor'] = 'next-page'
    territory_read(json(page))
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not verify existing storefront availability/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'rejects an existing list whose next page has no body' do
    stub_request(:get, app_url).to_return(configured)
    page_two = "#{territories_url}?cursor=second"
    territory_read(territory_page('USA', true, next_url: page_two))
    stub_request(:get, page_two).to_return(status: 200, body: '')
    expect { uploader.prepare(options) }.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not verify existing storefront availability/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'does not accept a missing app or a malformed result as unset' do
    stub_request(:get, app_url).to_return(missing('apps'), json({}), json({ errors: [] }, status: 500))
    3.times do
      expect { uploader.prepare(options) }.to raise_error(Spaceship::UnexpectedResponse, /Could not read app availability/)
    end
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'does not turn a forbidden read into a create' do
    stub_request(:get, app_url).to_return(json({ errors: [{ code: 'FORBIDDEN' }] }, status: 403))
    expect { uploader.prepare(options) }.to raise_error(Spaceship::AccessForbiddenError)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'rejects a storefront missing from the App Store catalog before creating availability' do
    stub_request(:get, app_url).to_return(missing)
    catalog
    expect { uploader.prepare(initial_availability_territories: ['ZZZ']) }.to raise_error(FastlaneCore::Interface::FastlaneError, /Unknown App Store territories: ZZZ/)
    expect(a_request(:post, create_url)).not_to have_been_made
  end

  it 'does not resend an availability POST after a read timeout' do
    stub_request(:get, app_url).to_return(missing)
    catalog
    create = stub_request(:post, create_url).to_raise(Net::ReadTimeout)
    apply = uploader.prepare(options)
    expect { apply.call }.to raise_error(FastlaneCore::Interface::FastlaneError, /Check App Store Connect before retrying/)
    expect(create).to have_been_requested.once
  end

  it 'fails verification if Apple enables a pre-order on a selected storefront' do
    stub_request(:get, app_url).to_return(missing, missing, configured)
    catalog
    territory_read(territory_page('CAN', false, next_url: "#{territories_url}?cursor=second"))
    stub_request(:get, "#{territories_url}?cursor=second").to_return(territory_page('USA', true, preorder: true))
    create = stub_request(:post, create_url).to_return(json({ data: { type: 'appAvailabilities', id: availability_id } }, status: 201))
    expect { uploader.prepare(options).call }.to raise_error(FastlaneCore::Interface::FastlaneError, /Could not verify the new storefront availability/)
    expect(create).to have_been_requested.once
  end
end

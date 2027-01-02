require 'spec_helper'

describe Spaceship::TestFlight::BuildTrains do
  let(:mock_client) { double('MockClient') }
  let(:connect_builds) { [connect_build('1', '1.0'), connect_build('2', '1.1'), connect_build('3', '1.1')] }
  let(:build_trains) { Spaceship::TestFlight::BuildTrains.all(app_id: 'some-app-id', platform: 'ios') }

  def connect_build(id, train_version)
    Spaceship::ConnectAPI::Build.new(id, {
      'version' => "10#{id}",
      'uploadedDate' => '2017-01-01T12:00:00.000+0000',
      'processingState' => 'VALID',
      'app' => Spaceship::ConnectAPI::App.new('some-app-id', { 'bundleId' => 'com.foo.bar' }),
      'preReleaseVersion' => Spaceship::ConnectAPI::PreReleaseVersion.new(train_version, { 'version' => train_version, 'platform' => 'IOS' })
    })
  end

  before do
    allow(Spaceship::TestFlight::Base).to receive(:client).and_return(mock_client)
    allow(Spaceship::ConnectAPI::Build).to receive(:all).with(app_id: 'some-app-id', sort: 'uploadedDate', platform: 'IOS').and_return(connect_builds)
  end

  context '.all' do
    it 'returns a hash of versions and builds' do
      expect(build_trains).to be_kind_of(Hash)
      expect(build_trains).not_to be_kind_of(Spaceship::Base)
      expect(build_trains.keys).to eq(['1.0', '1.1'])
      expect(build_trains['1.0'].map(&:id)).to eq(['1'])
      expect(build_trains['1.1'].map(&:id)).to eq(['2', '3'])
      expect(build_trains['2.0']).to be_nil
      expect(build_trains.values.flatten).to all(be_instance_of(Spaceship::TestFlight::Build))
    end

    it 'returns an empty hash when there are no builds' do
      connect_builds.clear

      expect(build_trains).to eq({})
      expect(build_trains.to_json).to eq('{}')
    end
  end

  it 'serialises the builds of each version to JSON' do
    json = JSON.parse(build_trains.to_json)

    expect(json.transform_values { |builds| builds.map { |build| build['id'] } }).to eq({ '1.0' => ['1'], '1.1' => ['2', '3'] })
    expect(json['1.0'].first).to include('trainVersion' => '1.0', 'buildVersion' => '101', 'bundleId' => 'com.foo.bar')
  end

  it 'shows the versions when inspected' do
    # The builds are partial, inspecting one loads the rest of it
    mock_client_response(:get_build) do
      { id: 1, uploadDate: '2017-01-01T12:00:00.000+0000', betaReviewInfo: {}, exportCompliance: {}, testInfo: [{}] }
    end

    expect(build_trains.inspect).to include('"1.0"', '"1.1"')
  end

  context 'deprecated methods' do
    it '#get returns the builds of a version and warns' do
      expect(build_trains).to receive(:warn).with(/BuildTrains#get has been deprecated/)
      expect(build_trains.get('1.1').map(&:id)).to eq(['2', '3'])
    end

    it '#versions returns the versions and warns' do
      expect(build_trains).to receive(:warn).with(/BuildTrains#versions has been deprecated/)
      expect(build_trains.versions).to eq(['1.0', '1.1'])
    end
  end
end

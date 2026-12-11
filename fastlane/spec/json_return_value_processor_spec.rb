require 'fastlane/server/socket_server'

describe Fastlane::JSONReturnValueProcessor do
  # How Net::HTTP and Excon return a response's body
  let(:binary) { "caf\u00e9".b }

  it 'prepares a bool' do
    expect(subject.prepare_object(return_value: true, return_value_type: :bool)).to eq('"true"')
    expect(subject.prepare_object(return_value: nil, return_value_type: :bool)).to eq('"false"')
  end

  it 'prepares an int' do
    expect(subject.prepare_object(return_value: 42, return_value_type: :int)).to eq('"42"')
    expect(subject.prepare_object(return_value: nil, return_value_type: :int)).to eq('"0"')
  end

  it 'prepares arrays and hashes, with binary strings as UTF-8' do
    expect(subject.prepare_object(return_value: [binary], return_value_type: :array_of_strings)).to eq("[\"caf\u00e9\"]")
    expect(subject.prepare_object(return_value: { binary => binary }, return_value_type: :hash_of_strings)).to eq("{\"caf\u00e9\":\"caf\u00e9\"}")
  end

  describe 'in the answer to the Swift runner' do
    let(:executor) { double('command executor') }
    let(:server) { Fastlane::SocketServer.new(command_executor: executor) }
    let(:payload) { JSON.parse(server.send(:execute_action_command))['payload'] }

    it 'returns binary strings as UTF-8' do
      result = Fastlane::ActionCommandReturn.new(return_value: { status: 200, body: binary })
      allow(executor).to receive(:execute).and_return(result)

      expect(payload['return_object']).to eq('status' => 200, 'body' => "caf\u00e9")
      expect(result.return_value[:body].encoding).to be(Encoding::BINARY)
    end

    it 'reports an error whose message is binary' do
      allow(executor).to receive(:execute).and_raise("GitHub responded with 500: #{binary}")

      expect(payload).to include('status' => 'failure', 'failure_message' => "GitHub responded with 500: caf\u00e9")
    end
  end
end

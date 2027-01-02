describe FastlaneCore::QueueWorker do
  describe 'NUMBER_OF_THREADS' do
    # The constant is set when the file is loaded, and it is always 1 in the tests
    def number_of_threads(env)
      allow(FastlaneCore::Helper).to receive(:test?).and_return(false)
      stub_const("#{described_class}::NUMBER_OF_THREADS", nil)
      allow(Warning).to receive(:warn).with(/NUMBER_OF_THREADS/, any_args) # it is already initialized

      unset = { 'DELIVER_NUMBER_OF_THREADS' => nil, 'FL_NUMBER_OF_THREADS' => nil, 'FL_MAX_NUMBER_OF_THREADS' => nil }
      FastlaneSpec::Env.with_env_values(unset.merge(env)) do
        load(File.expand_path('../lib/fastlane_core/queue_worker.rb', __dir__))
      end
      described_class::NUMBER_OF_THREADS
    end

    context 'with valid values' do
      before { expect(FastlaneCore::UI).not_to receive(:important) }

      it 'is 10 by default' do
        expect(number_of_threads({})).to eq(10)
      end

      it 'uses either variable, and DELIVER_NUMBER_OF_THREADS when both are set' do
        expect(number_of_threads('DELIVER_NUMBER_OF_THREADS' => '3')).to eq(3)
        expect(number_of_threads('FL_NUMBER_OF_THREADS' => '4')).to eq(4)
        expect(number_of_threads('DELIVER_NUMBER_OF_THREADS' => '3', 'FL_NUMBER_OF_THREADS' => '4')).to eq(3)
      end

      it 'is capped to 10 unless FL_MAX_NUMBER_OF_THREADS is set' do
        expect(number_of_threads('FL_NUMBER_OF_THREADS' => '20')).to eq(10)
        expect(number_of_threads('FL_NUMBER_OF_THREADS' => '20', 'FL_MAX_NUMBER_OF_THREADS' => '5')).to eq(5)
        expect(number_of_threads('FL_NUMBER_OF_THREADS' => '20', 'FL_MAX_NUMBER_OF_THREADS' => '15')).to eq(15)
        expect(number_of_threads('FL_NUMBER_OF_THREADS' => '20', 'FL_MAX_NUMBER_OF_THREADS' => '30')).to eq(20)
      end
    end

    ['0', '-1', 'abc', '5 threads'].each do |value|
      it "ignores #{value.inspect} in FL_MAX_NUMBER_OF_THREADS" do
        expect(FastlaneCore::UI).to receive(:important).with(/FL_MAX_NUMBER_OF_THREADS=#{value.inspect}/)
        expect(number_of_threads('FL_NUMBER_OF_THREADS' => '20', 'FL_MAX_NUMBER_OF_THREADS' => value)).to eq(10)
      end

      it "ignores #{value.inspect} in DELIVER_NUMBER_OF_THREADS and uses FL_NUMBER_OF_THREADS" do
        expect(FastlaneCore::UI).to receive(:important).with(/DELIVER_NUMBER_OF_THREADS=#{value.inspect}.* Using 4 instead/)
        expect(number_of_threads('DELIVER_NUMBER_OF_THREADS' => value, 'FL_NUMBER_OF_THREADS' => '4')).to eq(4)
      end

      it "ignores #{value.inspect} in FL_NUMBER_OF_THREADS" do
        expect(FastlaneCore::UI).to receive(:important).with(/FL_NUMBER_OF_THREADS=#{value.inspect}/)
        expect(number_of_threads('FL_NUMBER_OF_THREADS' => value)).to eq(10)
      end
    end
  end

  describe '#new' do
    it 'should initialize an instance' do
      expect(described_class.new { |_| }).to be_kind_of(described_class)
      expect(described_class.new(1) { |_| }).to be_kind_of(described_class)
    end
  end

  describe '#enqueue' do
    subject { described_class.new(1) { |_| } }

    it 'should accept any object' do
      expect { subject.enqueue(1) }.not_to(raise_error)
      expect { subject.enqueue('aaa') }.not_to(raise_error)
      expect { subject.enqueue([1, 2, 3]) }.not_to(raise_error)
      expect { subject.enqueue(Object.new) }.not_to(raise_error)
    end
  end

  describe '#batch_enqueue' do
    subject { described_class.new(1) { |_| } }

    it 'should take an array as multiple jobs' do
      expect { subject.batch_enqueue([1, 2, 3]) }.not_to(raise_error)
      expect { subject.batch_enqueue(1) }.to(raise_error(ArgumentError))
    end
  end

  describe '#start' do
    it 'should dispatch enqueued items to given block in FIFO order' do
      dispatched_jobs = []

      subject = described_class.new(1) do |job|
        dispatched_jobs << job
      end

      subject.enqueue(1)
      subject.enqueue('aaa')
      subject.start

      expect(dispatched_jobs).to eq([1, 'aaa'])
    end

    it 'should not be reused once it\'s started' do
      subject = described_class.new(1) { |_| }

      subject.enqueue(1)
      subject.start

      expect { subject.enqueue(2) }.to raise_error(ClosedQueueError)
    end

    it 'should return an array of results from the block' do
      subject = described_class.new(2) do |job|
        job * 2
      end

      subject.batch_enqueue([1, 2, 3])
      results = subject.start

      expect(results).to contain_exactly(2, 4, 6)
    end
  end
end

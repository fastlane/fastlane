describe Trainer::XCResult::TestCase do
  def device(name, result, children)
    { 'nodeType' => 'Device', 'name' => name, 'result' => result, 'children' => children }
  end

  def failure(message)
    { 'nodeType' => 'Failure Message', 'name' => message }
  end

  def test_case(result, children)
    { 'nodeType' => 'Test Case', 'name' => 'testExample()', 'nodeIdentifier' => 'Suite/testExample()', 'result' => result, 'durationInSeconds' => 1.0, 'children' => children }
  end

  describe "with several run destinations" do
    it "keeps the failure messages of every device" do
      node = test_case('Failed', [
                         device('iPhone A', 'Failed', [failure('failed on A')]),
                         device('iPhone B', 'Failed', [failure('failed on B')])
                       ])

      test_cases = described_class.from_json(node: node)

      expect(test_cases.count).to eq(1)
      expect(test_cases.first.failure_messages).to eq(['failed on A', 'failed on B'])
    end

    it "keeps the repetitions of every device" do
      repetition = ->(name, message) { { 'nodeType' => 'Repetition', 'name' => name, 'result' => 'Failed', 'children' => [failure(message)] } }
      node = test_case('Failed', [
                         device('iPhone A', 'Failed', [repetition.call('First Run', 'A1'), repetition.call('Retry 1', 'A2')]),
                         device('iPhone B', 'Failed', [repetition.call('First Run', 'B1'), repetition.call('Retry 1', 'B2')])
                       ])

      test_case = described_class.from_json(node: node).first

      expect(test_case.retries.map(&:name)).to eq(['First Run', 'Retry 1', 'First Run', 'Retry 1'])
      expect(test_case.failure_messages).to eq(['A1', 'A2', 'B1', 'B2'])
    end

    it "makes one test case per argument, failed when it failed on any device" do
      argument = ->(name, result, children = []) { { 'nodeType' => 'Arguments', 'name' => name, 'result' => result, 'children' => children } }
      node = test_case('Failed', [
                         device('iPhone A', 'Passed', [argument.call('"a"', 'Passed'), argument.call('"b"', 'Passed')]),
                         device('iPhone B', 'Failed', [argument.call('"a"', 'Passed'), argument.call('"b"', 'Failed', [failure('b failed on B')])])
                       ])

      test_cases = described_class.from_json(node: node)

      expect(test_cases.map(&:argument)).to eq(['"a"', '"b"'])
      expect(test_cases.map(&:result)).to eq(['Passed', 'Failed'])
      expect(test_cases.last.failure_messages).to eq(['b failed on B'])
    end

    it "gives an argument the same result whatever the order of the devices" do
      argument = ->(result) { { 'nodeType' => 'Arguments', 'name' => '1', 'result' => result, 'children' => [] } }

      { ['Skipped', 'Passed'] => 'Passed', ['Skipped', 'Failed'] => 'Failed', ['Passed', 'Failed'] => 'Failed',
        ['Skipped', 'Expected Failure'] => 'Expected Failure' }.each do |results, expected|
        devices = results.map { |result| device("iPhone #{result}", result, [argument.call(result)]) }

        [devices, devices.reverse].each do |ordered_devices|
          test_cases = described_class.from_json(node: test_case(expected, ordered_devices))

          expect(test_cases.map(&:result)).to eq([expected])
        end
      end
    end
  end

  describe "with several test plan configurations" do
    def configuration(name, result, children = [], duration: nil)
      { 'nodeType' => 'Test Plan Configuration', 'name' => name, 'result' => result, 'durationInSeconds' => duration, 'children' => children }.compact
    end

    def repetition(name, result, duration, children = [])
      { 'nodeType' => 'Repetition', 'name' => name, 'result' => result, 'durationInSeconds' => duration, 'children' => children }
    end

    def argument(name, result, duration, children = [])
      { 'nodeType' => 'Arguments', 'name' => name, 'result' => result, 'durationInSeconds' => duration, 'children' => children }
    end

    it "makes one test case per configuration, with its own result" do
      node = test_case('Failed', [
                         configuration('English', 'Passed', duration: 0.5),
                         configuration('German', 'Skipped', duration: 0.25),
                         configuration('Turkish', 'Failed', [failure('failed in Turkish')], duration: 2.0)
                       ])

      test_cases = described_class.from_json(node: node)

      expect(test_cases.map(&:configuration)).to eq(['English', 'German', 'Turkish'])
      expect(test_cases.map(&:result)).to eq(['Passed', 'Skipped', 'Failed'])
      expect(test_cases.map(&:duration)).to eq([0.5, 0.25, 2.0])
      expect(test_cases.map(&:failure_messages)).to eq([[], [], ['failed in Turkish']])
      expect(test_cases.map(&:identifier).uniq).to eq(['Suite/testExample()'])
    end

    it "keeps the repetitions of each configuration" do
      node = test_case('Passed', [
                         configuration('English', 'Passed', duration: 0.5),
                         configuration('German', 'Passed', [repetition('First Run', 'Failed', 3.0, [failure('first try')]), repetition('Retry 1', 'Passed', 1.0)])
                       ])

      english, german = described_class.from_json(node: node)

      expect(english.retries).to be_empty
      expect(german.retries.map(&:result)).to eq(['Failed', 'Passed'])
      expect(german.failure_messages).to eq(['first try'])
      expect(german.duration).to eq(2.0)
    end

    it "makes one test case per argument of each configuration" do
      node = test_case('Failed', [
                         configuration('English', 'Passed', [argument('1', 'Passed', 1.0), argument('2', 'Passed', 3.0)]),
                         configuration('Turkish', 'Failed', [argument('1', 'Passed', 1.0), argument('2', 'Failed', 1.0, [failure('2 failed')])])
                       ])

      test_cases = described_class.from_json(node: node)

      expect(test_cases.map { |t| [t.configuration, t.argument, t.result] }).to eq([
                                                                                     ['English', '1', 'Passed'], ['English', '2', 'Passed'],
                                                                                     ['Turkish', '1', 'Passed'], ['Turkish', '2', 'Failed']
                                                                                   ])
      expect(test_cases.map(&:duration)).to eq([2.0, 2.0, 1.0, 1.0])
      expect(test_cases.last.failure_messages).to eq(['2 failed'])
    end

    it "makes one test case per configuration with several run destinations, failed when it failed on any device" do
      node = test_case('Failed', [
                         device('iPhone A', 'Passed', [configuration('English', 'Passed', duration: 1.0), configuration('Turkish', 'Passed', duration: 1.0)]),
                         device('iPhone B', 'Failed', [configuration('English', 'Skipped', duration: 2.0), configuration('Turkish', 'Failed', [failure('failed on B')], duration: 2.0)])
                       ])

      test_cases = described_class.from_json(node: node)

      expect(test_cases.map { |t| [t.configuration, t.result, t.duration] }).to eq([['English', 'Passed', 1.5], ['Turkish', 'Failed', 1.5]])
      expect(test_cases.last.failure_messages).to eq(['failed on B'])
    end

    it "gives an argument of a configuration the same result whatever the order of the devices" do
      devices = ['Skipped', 'Passed'].map do |result|
        device("iPhone #{result}", result, [configuration('English', result, [argument('1', result, 1.0)])])
      end

      [devices, devices.reverse].each do |ordered_devices|
        test_cases = described_class.from_json(node: test_case('Passed', ordered_devices))

        expect(test_cases.map { |t| [t.configuration, t.argument, t.result] }).to eq([['English', '1', 'Passed']])
        expect(test_cases.flat_map(&:to_xml_nodes).flat_map { |testcase| testcase.get_elements('skipped') }).to be_empty
      end
    end

    it "writes the configuration to the name and the properties" do
      node = test_case('Passed', [
                         configuration('English', 'Passed', duration: 1.0),
                         configuration('Turkish', 'Passed', [argument('"i"', 'Passed', 1.0)])
                       ])

      testcases = described_class.from_json(node: node).flat_map(&:to_xml_nodes)
      properties = testcases.map { |testcase| testcase.get_elements('properties/property').to_h { |p| [p.attributes['name'], p.attributes['value']] } }

      expect(testcases.map { |testcase| testcase.attributes['name'] }).to eq(['testExample() [English]', 'testExample("i") [Turkish]'])
      expect(properties).to eq([
                                 { 'testname' => 'testExample()', 'configuration' => 'English' },
                                 { 'testname' => 'testExample()', 'argument' => '"i"', 'configuration' => 'Turkish' }
                               ])
    end

    it "counts the results of every configuration" do
      node = test_case('Failed', [
                         configuration('English', 'Passed', duration: 1.0),
                         configuration('German', 'Skipped', duration: 1.0),
                         configuration('Turkish', 'Failed', [repetition('First Run', 'Failed', 1.0), repetition('Retry 1', 'Failed', 1.0)])
                       ])
      suite = Trainer::XCResult::TestSuite.from_json(node: { 'nodeType' => 'Test Suite', 'name' => 'Suite', 'result' => 'Failed', 'children' => [node] })

      expect(suite.to_hash).to include(number_of_tests: 4, number_of_failures: 2, number_of_retries: 2, number_of_skipped: 1,
                                       number_of_tests_excluding_retries: 3, number_of_failures_excluding_retries: 1)
    end
  end

  describe '#to_xml_nodes' do
    def testcase_node(failure_messages)
      test_case = described_class.new(
        name: 'testExample()',
        identifier: 'TestTests/testExample()',
        duration: 0.1,
        result: 'Failed',
        classname: 'TestTests',
        failure_messages: failure_messages
      )
      test_case.to_xml_nodes.first
    end

    def failure_nodes(failure_messages)
      testcase_node(failure_messages).get_elements('failure')
    end

    it 'adds the file and line from the failure message as failure attributes' do
      failure = failure_nodes(['TestTests.swift:42: XCTAssertTrue failed']).first

      expect(failure.attributes['message']).to eq('TestTests.swift:42: XCTAssertTrue failed')
      expect(failure.attributes['file']).to eq('TestTests.swift')
      expect(failure.attributes['line']).to eq('42')
      expect(failure.text).to be_nil
    end

    it 'adds no location attributes to the testcase' do
      testcase = testcase_node(['TestTests.swift:42: XCTAssertTrue failed'])

      expect(testcase.attributes['file']).to be_nil
      expect(testcase.attributes['line']).to be_nil
    end

    it 'keeps multi-line failure messages intact' do
      message = "TestTests.swift:7: Expectation failed: (count → 11) < 8\nToo short"
      failure = failure_nodes([message]).first

      expect(failure.attributes['message']).to eq(message)
      expect([failure.attributes['file'], failure.attributes['line']]).to eq(['TestTests.swift', '7'])
    end

    it 'adds one failure element with its own location per failure message' do
      failures = failure_nodes(['A.swift:1: first', 'B.swift:2: second'])

      expect(failures.map { |f| f.attributes['message'] }).to eq(['A.swift:1: first', 'B.swift:2: second'])
      expect(failures.map { |f| [f.attributes['file'], f.attributes['line']] }).to eq([['A.swift', '1'], ['B.swift', '2']])
    end

    it 'uses the location from xcresulttool over the message' do
      test_case = described_class.new(
        name: 'testExample()',
        identifier: 'TestTests/testExample()',
        duration: 0.1,
        result: 'Failed',
        classname: 'TestTests',
        failure_messages: ['first', 'B.swift:2: second'],
        failure_locations: ['Tests/A.swift:10', nil]
      )
      failures = test_case.to_xml_nodes.first.get_elements('failure')

      expect(failures.map { |f| [f.attributes['file'], f.attributes['line']] }).to eq([['Tests/A.swift', '10'], ['B.swift', '2']])
    end

    it 'adds no location when the message has no location' do
      failure = failure_nodes(['Test crashed with signal kill']).first

      expect(failure.attributes['message']).to eq('Test crashed with signal kill')
      expect(failure.attributes['file']).to be_nil
      expect(failure.attributes['line']).to be_nil
      expect(failure.text).to be_nil
    end

    it 'adds an empty failure element when there is no failure message' do
      failure = failure_nodes([]).first

      expect(failure.attributes['message']).to be_nil
      expect(failure.text).to be_nil
    end
  end
end

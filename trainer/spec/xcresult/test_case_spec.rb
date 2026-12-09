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

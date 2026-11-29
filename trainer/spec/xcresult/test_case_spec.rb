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
end

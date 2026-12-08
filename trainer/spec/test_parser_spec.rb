describe Trainer do
  describe Trainer::TestParser do
    describe "Loading a file" do
      it "raises an error if the file doesn't exist" do
        expect do
          Trainer::TestParser.new("notExistent")
        end.to raise_error(/File not found at path/)
      end

      it "raises an error if FormatVersion is not supported" do
        expect do
          Trainer::TestParser.new("./trainer/spec/fixtures/InvalidVersionMismatch.plist")
        end.to raise_error("Format version '0.9' is not supported, must be 1.1, 1.2")
      end

      it "loads a file without throwing an error" do
        Trainer::TestParser.new("./trainer/spec/fixtures/Valid1.plist")
      end
    end

    describe "#auto_convert" do
      it "raises an error if no files were found" do
        expect do
          Trainer::TestParser.auto_convert({ path: "bin" })
        end.to raise_error("No test result files found in directory 'bin', make sure the file name ends with 'TestSummaries.plist' or '.xcresult'")
      end
    end

    describe "flatten_nested_testsuites" do
      let(:xcresult_path) { File.expand_path("./trainer/spec/fixtures/Xcode26-Mixed-XCTest-SwiftTesting.xcresult") }

      it "is passed to the xcresulttool 23+ parser" do
        allow(Trainer::XCResult::Helper).to receive(:supports_xcresulttool_version_23?).and_return(true)
        expect(Trainer::XCResult::Parser).to receive(:parse_xcresult)
          .with(path: xcresult_path, output_remove_retry_attempts: nil, flatten_nested_testsuites: true).and_return([])

        Trainer::TestParser.new(xcresult_path, { flatten_nested_testsuites: true })
      end

      it "is not passed to the legacy parser, whose output has no nested suites" do
        allow(Trainer::XCResult::Helper).to receive(:supports_xcresulttool_version_23?).and_return(true)
        expect(Trainer::LegacyXCResult::Parser).to receive(:parse_xcresult).with(path: xcresult_path, output_remove_retry_attempts: nil).and_return([])

        Trainer::TestParser.new(xcresult_path, { flatten_nested_testsuites: true, force_legacy_xcresulttool: true })
      end
    end

    describe "#generate_cmd_parse_xcresult" do
      let(:xcresult_sample_path) { "./trainer/spec/fixtures/Test.test_result.xcresult" }
      let(:command) { Trainer::LegacyXCResult::Parser.send(:generate_cmd_parse_xcresult, xcresult_sample_path) }

      before do
        allow(File).to receive(:expand_path).with(xcresult_sample_path).and_return(xcresult_sample_path)
        allow(Trainer::XCResult::Helper).to receive(:`).with('xcrun xcresulttool version').and_return(version)
      end

      context 'with >= Xcode 16 beta 3' do
        let(:version) { 'xcresulttool version 23021, format version 3.53 (current)' }
        let(:expected) { ['xcrun', 'xcresulttool', 'get', '--format', 'json', '--path', xcresult_sample_path, '--legacy'] }

        it 'should pass `--legacy`', requires_xcode: true do
          expect(command).to eq(expected)
        end
      end

      context 'with < Xcode 16 beta 3' do
        let(:version) { 'xcresulttool version 22608, format version 3.49 (current)' }
        let(:expected) { ['xcrun', 'xcresulttool', 'get', '--format', 'json', '--path', xcresult_sample_path] }

        it 'should not pass `--legacy`', requires_xcode: true do
          expect(command).to eq(expected)
        end
      end
    end

    describe "Stores the data in a useful format" do
      let(:config) { { force_legacy_xcresulttool: true } }

      around do |example|
        with_fixture_copy("./trainer/spec/fixtures/Test.test_result.xcresult") do |path|
          @xcresult_path = path
          example.run
        end
      end

      describe "#tests_successful?" do
        it "returns false if tests failed" do
          tp = Trainer::TestParser.new("./trainer/spec/fixtures/Valid1.plist", config)
          expect(tp.tests_successful?).to eq(false)
        end
      end

      it "works as expected with plist" do
        tp = Trainer::TestParser.new("./trainer/spec/fixtures/Valid1.plist")
        expect(tp.data).to eq([
                                {
                                  project_path: "Trainer.xcodeproj",
                                  target_name: "Unit",
                                  test_name: "Unit",
                                  duration: 0.4,
                                  tests: [
                                    {
                                      identifier: "Unit/testExample()",
                                      test_group: "Unit",
                                      name: "testExample()",
                                      object_class: "IDESchemeActionTestSummary",
                                      status: "Success",
                                      guid: "6840EEB8-3D7A-4B2D-9A45-6955DC11D32B",
                                      duration: 0.1
                                    },
                                    {
                                      identifier: "Unit/testExample2()",
                                      test_group: "Unit",
                                      name: "testExample2()",
                                      object_class: "IDESchemeActionTestSummary",
                                      status: "Failure",
                                      guid: "B2EB311E-ED8D-4DAD-8AF0-A455A20855DF",
                                      duration: 0.1,
                                      failures: [
                                        {
                                          file_name: "/Users/liamnichols/Code/Local/Trainer/Unit/Unit.swift",
                                          line_number: 19,
                                          message: "XCTAssertTrue failed - ",
                                          performance_failure: false,
                                          failure_message: "XCTAssertTrue failed -  (/Users/liamnichols/Code/Local/Trainer/Unit/Unit.swift:19)"
                                        }
                                      ]
                                    },
                                    {
                                      identifier: "Unit/testPerformanceExample()",
                                      test_group: "Unit",
                                      name: "testPerformanceExample()",
                                      object_class: "IDESchemeActionTestSummary",
                                      status: "Success",
                                      guid: "72D0B210-939D-4751-966F-986B6CB2660C",
                                      duration: 0.2
                                    }
                                  ],
                                  number_of_tests: 3,
                                  number_of_failures: 1,
                                  number_of_tests_excluding_retries: 3,
                                  number_of_failures_excluding_retries: 1,
                                  number_of_retries: 0
                                }
                              ])
      end

      it "works as expected with xcresult", requires_xcode: true do
        tp = Trainer::TestParser.new(@xcresult_path, config)
        expect(tp.data).to eq([
                                {
                                  project_path: "Test.xcodeproj",
                                  target_name: "TestUITests",
                                  test_name: "TestUITests",
                                  configuration_name: "Test Scheme Action",
                                  duration: 16.05245804786682,
                                  tests: [
                                    {
                                      identifier: "TestUITests.testExample()",
                                      name: "testExample()",
                                      duration: 16.05245804786682,
                                      status: "Success",
                                      test_group: "TestUITests",
                                      guid: ""
                                    }
                                  ],
                                  number_of_tests: 1,
                                  number_of_failures: 0,
                                  number_of_skipped: 0,
                                  number_of_tests_excluding_retries: 1,
                                  number_of_failures_excluding_retries: 0,
                                  number_of_retries: 0
                                },
                                {
                                  project_path: "Test.xcodeproj",
                                  target_name: "TestThisDude",
                                  test_name: "TestThisDude",
                                  configuration_name: "Test Scheme Action",
                                  duration: 0.5279300212860107,
                                  tests: [
                                    {
                                      identifier: "TestTests.testExample()",
                                      name: "testExample()",
                                      duration: 0.0005381107330322266,
                                      status: "Success",
                                      test_group: "TestTests",
                                      guid: ""
                                    },
                                    {
                                      identifier: "TestTests.testFailureJosh1()",
                                      name: "testFailureJosh1()",
                                      duration: 0.006072044372558594,
                                      status: "Failure",
                                      test_group: "TestTests",
                                      guid: "",
                                      failures: [
                                        {
                                          file_name: "",
                                          line_number: 0,
                                          message: "",
                                          performance_failure: {},
                                          failure_message: "XCTAssertTrue failed (/Users/josh/Projects/fastlane/test-ios/TestTests/TestTests.swift#CharacterRangeLen=0&EndingLineNumber=36&StartingLineNumber=36)"
                                          }
                                      ]
                                    },
                                    {
                                      identifier: "TestTests.testPerformanceExample()",
                                      name: "testPerformanceExample()",
                                      duration: 0.2661939859390259,
                                      status: "Success",
                                      test_group: "TestTests",
                                      guid: ""
                                    },
                                    {
                                      identifier: "TestThisDude.testExample()",
                                      name: "testExample()",
                                      duration: 0.0004099607467651367,
                                      status: "Success",
                                      test_group: "TestThisDude",
                                      guid: ""
                                    },
                                    {
                                      identifier: "TestThisDude.testFailureJosh2()",
                                      name: "testFailureJosh2()",
                                      duration: 0.001544952392578125,
                                      status: "Failure",
                                      test_group: "TestThisDude",
                                      guid: "",
                                      failures: [
                                        {
                                          file_name: "",
                                          line_number: 0,
                                          message: "",
                                          performance_failure: {},
                                          failure_message: "XCTAssertTrue failed (/Users/josh/Projects/fastlane/test-ios/TestThisDude/TestThisDude.swift#CharacterRangeLen=0&EndingLineNumber=35&StartingLineNumber=35)"
                                        }
                                      ]
                                    },
                                    {
                                      identifier: "TestThisDude.testPerformanceExample()",
                                      name: "testPerformanceExample()",
                                      duration: 0.2531709671020508,
                                      status: "Success",
                                      test_group: "TestThisDude",
                                      guid: ""
                                    }
                                  ],
                                  number_of_tests: 6,
                                  number_of_failures: 2,
                                  number_of_skipped: 0,
                                  number_of_tests_excluding_retries: 6,
                                  number_of_failures_excluding_retries: 2,
                                  number_of_retries: 0
                                }
                              ])
      end

      it "still produces a test failure message when file url is missing", requires_xcode: true do
        allow_any_instance_of(Trainer::LegacyXCResult::TestFailureIssueSummary).to receive(:document_location_in_creating_workspace).and_return(nil)
        tp = Trainer::TestParser.new(@xcresult_path, config)
        test_failures = tp.data.last[:tests].select { |t| t[:failures] }
        failure_messages = test_failures.map { |tf| tf[:failures].first[:failure_message] }
        expect(failure_messages).to eq(["XCTAssertTrue failed", "XCTAssertTrue failed"])
        RSpec::Mocks.space.proxy_for(Trainer::LegacyXCResult::TestFailureIssueSummary).reset
      end

      it "works as expected with xcresult with spaces", requires_xcode: true do
        tp = Trainer::TestParser.new("./trainer/spec/fixtures/Test.with_spaces.xcresult", config)
        expect(tp.data).to eq([
                                {
                                  project_path: "SpaceTests.xcodeproj",
                                  target_name: "SpaceTestsTests",
                                  test_name: "SpaceTestsTests",
                                  configuration_name: "Test Scheme Action",
                                  duration: 0.21180307865142822,
                                  tests: [
                                    {
                                      identifier: "SpaceTestsSpec.a test with spaces, should always fail()",
                                      name: "a test with spaces, should always fail()",
                                      duration: 0.21180307865142822,
                                      status: "Failure",
                                      test_group: "SpaceTestsSpec",
                                      guid: "",
                                      failures: [
                                        {
                                          failure_message: "expected to equal <1>, got <2>\n (/Users/mahmood.tahir/Developer/SpaceTests/SpaceTestsTests/TestSpec.swift#CharacterRangeLen=0&EndingLineNumber=15&StartingLineNumber=15)",
                                          file_name: "",
                                          line_number: 0,
                                          message: "",
                                          performance_failure: {}
                                        }
                                      ]
                                    }
                                  ],
                                  number_of_tests: 1,
                                  number_of_failures: 1,
                                  number_of_skipped: 0,
                                  number_of_tests_excluding_retries: 1,
                                  number_of_failures_excluding_retries: 1,
                                  number_of_retries: 0
                                }
                              ])
      end
    end
  end

  describe Trainer::LegacyXCResult::Parser do
    describe '#summaries_to_data' do
      context 'when output_remove_retry_attempts is true' do
        context 'and a test fails on the first attempt then is skipped on retry' do
          let(:test_group) { double("test_group", name: "MyTests") }
          let(:failure) { double("failure", failure_message: "XCTAssertTrue failed") }

          let(:failing_test) do
            t = double("failing_test",
              name: "testFlaky()",
              duration: 0.5,
              test_status: "Failure",
              parent: test_group)
            allow(t).to receive(:find_failure).and_return(failure)
            t
          end

          let(:skipped_test) do
            t = double("skipped_test",
              name: "testFlaky()",
              duration: 0.1,
              test_status: "Skipped",
              parent: test_group)
            allow(t).to receive(:find_failure).and_return(nil)
            t
          end

          let(:testable_summary) do
            double("testable_summary",
              all_tests: [failing_test, skipped_test],
              project_relative_path: "MyApp.xcodeproj",
              target_name: "MyTests",
              name: "MyTests")
          end

          let(:plan_run_summary) do
            double("plan_run_summary",
              name: "Test Scheme Action",
              testable_summaries: [testable_summary])
          end

          let(:summaries_wrapper) do
            double("summaries_wrapper", summaries: [plan_run_summary])
          end

          let(:result) do
            described_class.send(:summaries_to_data, [summaries_wrapper], [], output_remove_retry_attempts: true)
          end

          it 'keeps only the final skipped attempt' do
            expect(result.first[:tests].count).to eq(1)
            expect(result.first[:tests].first[:skipped]).to eq(true)
            expect(result.first[:tests].first[:failures]).to be_nil
          end

          it 'reports counts reflecting only the final skipped attempt' do
            row = result.first
            expect(row[:number_of_tests]).to eq(1)
            expect(row[:number_of_failures]).to eq(0)
            expect(row[:number_of_skipped]).to eq(1)
            expect(row[:number_of_failures_excluding_retries]).to eq(0)
            expect(row[:number_of_retries]).to eq(0)
          end
        end
      end
    end
  end

  describe Trainer::XCResult::TestSuite do
    # Mirrors the LegacyXCResult regression above for the Xcode 16+ xcresult parser:
    # a test that fails on the first attempt and is skipped on retry must not be
    # counted as a failure once retry attempts are removed.
    describe '#to_hash with output_remove_retry_attempts' do
      let(:test_case) do
        Trainer::XCResult::TestCase.new(
          name: "testFlaky()",
          identifier: "MyTests/testFlaky()",
          duration: 0.6,
          result: "Failed",
          classname: "MyTests",
          retries: [
            Trainer::XCResult::Repetition.new(name: "Repetition 1", duration: 0.5, result: "Failed", failure_messages: ["XCTAssertTrue failed"]),
            Trainer::XCResult::Repetition.new(name: "Retry 2", duration: 0.1, result: "Skipped", failure_messages: ["flaky test"])
          ]
        )
      end

      let(:test_suite) do
        Trainer::XCResult::TestSuite.new(
          name: "MyTests",
          identifier: "MyTests",
          type: "Unit test bundle",
          result: "Failed",
          test_cases: [test_case]
        )
      end

      it 'reports counts reflecting only the final skipped attempt when retries are removed' do
        hash = test_suite.to_hash(output_remove_retry_attempts: true)
        expect(hash[:number_of_tests]).to eq(1)
        expect(hash[:number_of_failures]).to eq(0)
        expect(hash[:number_of_skipped]).to eq(1)
        expect(hash[:number_of_failures_excluding_retries]).to eq(0)
        expect(hash[:number_of_retries]).to eq(0)
      end

      it 'still counts the failure when retries are not removed' do
        hash = test_suite.to_hash
        expect(hash[:number_of_failures_excluding_retries]).to eq(1)
        expect(hash[:number_of_retries]).to eq(2)
      end

      it 'reports zero failures in the JUnit testsuite attributes when retries are removed' do
        xml = test_suite.to_xml(output_remove_retry_attempts: true)
        expect(xml.attribute('failures').value).to eq('0')
        expect(xml.attribute('skipped').value).to eq('1')
      end
    end
  end

  describe Trainer::XCResult::TestPlan do
    describe '#to_xml with flatten_nested_testsuites' do
      def test_case(name, classname, result: 'Passed')
        Trainer::XCResult::TestCase.new(name: name, identifier: name, duration: 1.0, result: result, classname: classname)
      end

      let(:target) do
        email = Trainer::XCResult::TestSuite.new(name: 'Email Validation', identifier: nil, type: 'Test Suite', result: 'Failed',
                                                 test_cases: [test_case('Valid email formats', 'UserTests.EmailTests', result: 'Failed')])
        user = Trainer::XCResult::TestSuite.new(name: 'User Management', identifier: nil, type: 'Test Suite', result: 'Failed',
                                                test_cases: [test_case('Basic registration', 'UserTests')], sub_suites: [email])
        # A @Test function outside any suite sits directly under the target, with an empty classname
        Trainer::XCResult::TestSuite.new(name: 'AppTests', identifier: nil, type: 'Unit test bundle', result: 'Failed',
                                         test_cases: [test_case('freeFunction()', '')], sub_suites: [user])
      end

      let(:doc) { REXML::Document.new(Trainer::XCResult::TestPlan.new(test_suites: [target], flatten_nested_testsuites: true).to_xml) }

      it 'puts every test case of the target, including one outside any suite, in a single suite' do
        suites = REXML::XPath.match(doc, '/testsuites/testsuite')
        expect(suites.map { |suite| suite.attributes['name'] }).to eq(['AppTests'])
        expect(REXML::XPath.match(doc, '//testsuite/testsuite')).to be_empty
        test_cases = REXML::XPath.match(suites.first, 'testcase').map { |node| [node.attributes['classname'], node.attributes['name']] }
        expect(test_cases).to eq([
                                   ['', 'freeFunction()'],
                                   ['UserTests', 'Basic registration'],
                                   ['UserTests.EmailTests', 'Valid email formats']
                                 ])
      end

      it 'counts the test cases of the sub-suites in that suite' do
        suite = REXML::XPath.first(doc, '/testsuites/testsuite')
        expect(suite.attributes['tests']).to eq('3')
        expect(suite.attributes['failures']).to eq('1')
        expect(suite.attributes['time']).to eq('3.0')
      end

      it 'leaves the parsed suites as they were' do
        doc
        expect(target.sub_suites.map(&:name)).to eq(['User Management'])
        expect(target.test_cases.map(&:name)).to eq(['freeFunction()'])
      end
    end
  end

  describe Trainer::XCResult::Parser do
    around do |example|
      with_fixture_copy("./trainer/spec/fixtures/Test.test_result.xcresult") do |path|
        @xcresult_path = path
        example.run
      end
    end

    # Read once at load. Each fixture group below encodes the output of one
    # xcresulttool version, so the groups that do not apply to this machine are
    # left undefined rather than defined and skipped. Unlike the actions, the
    # suite never switches Xcode mid-run, so reading this once is safe here.
    xcresulttool_23 = Trainer::XCResult::Helper.supports_xcresulttool_version_23?
    xcresulttool_24 = Trainer::XCResult::Helper.supports_xcresulttool_version_24?

    if xcresulttool_23
      it 'generates same data for legacy and new commands', requires_xcodebuild: true do
        xcresult_path = @xcresult_path

        keys_to_compare = [
          :number_of_tests,
          :number_of_failures,
          :number_of_tests_excluding_retries,
          :number_of_failures_excluding_retries,
          :number_of_retries,
          :number_of_skipped
        ]

        new_parser_data = Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path).map do |hash|
          hash.slice(*keys_to_compare)
        end

        legacy_parser_data = Trainer::LegacyXCResult::Parser.parse_xcresult(path: xcresult_path).map do |hash|
          hash.slice(*keys_to_compare)
        end

        expect(legacy_parser_data).to eq(new_parser_data)
      end
    end

    if xcresulttool_23 && !xcresulttool_24
      describe 'Xcode 16 (xcresulttool 23) xcresult bundle' do
        let(:xcresult_path) { File.expand_path('../fixtures/Xcode16-Mixed-XCTest-SwiftTesting.xcresult', __FILE__) }
        let(:json_fixture_path) { File.expand_path("../fixtures/Xcode16-Mixed-XCTest-SwiftTesting.json", __FILE__) }
        let(:json_fixture) { JSON.parse(File.read(json_fixture_path)) }

        it 'generates correct JUnit XML including retries', requires_xcodebuild: true do
          # Uncomment this if you want to bypass the xcresult_to_json call during testing
          # allow(Trainer::XCResult::Parser).to receive(:xcresult_to_json).with(xcresult_path).and_return(json_fixture)

          test_plan = Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path)
          junit_xml = test_plan.to_xml

          expected_xml_path = File.expand_path('../fixtures/Xcode16-Mixed-XCTest-SwiftTesting-WithRetries.junit', __FILE__)
          expected_xml = File.read(expected_xml_path)
          expect(junit_xml.chomp).to eq(expected_xml.chomp)
        end

        it 'generates correct JUnit XML excluding retries', requires_xcodebuild: true do
          # Uncomment this if you want to bypass the xcresult_to_json call during testing
          # allow(Trainer::XCResult::Parser).to receive(:xcresult_to_json).with(xcresult_path).and_return(json_fixture)

          test_plan = Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path, output_remove_retry_attempts: true)
          junit_xml = test_plan.to_xml
          expected_xml_path = File.expand_path('../fixtures/Xcode16-Mixed-XCTest-SwiftTesting-WithoutRetries.junit', __FILE__)
          expected_xml = File.read(expected_xml_path)
          expect(junit_xml.chomp).to eq(expected_xml.chomp)
        end
      end
    end

    # Reads the JSON that xcresulttool 24 printed for the bundle rather than the bundle
    # itself, so this runs on every platform and on every Xcode. A newer xcresulttool
    # cannot read the bundle's committed `database.sqlite3`: on a schema change it
    # deletes the database and rebuilds it from `Data/`, which is not committed.
    describe 'Xcode 26 (xcresulttool 24) JSON' do
      let(:xcresult_path) { File.expand_path('../fixtures/Xcode26-Mixed-XCTest-SwiftTesting.xcresult', __FILE__) }
      let(:json_fixture_path) { File.expand_path("../fixtures/Xcode26-Mixed-XCTest-SwiftTesting.json", __FILE__) }
      let(:json_fixture) { JSON.parse(File.read(json_fixture_path)) }

      before do
        allow(Trainer::XCResult::Parser).to receive(:xcresult_to_json).with(xcresult_path).and_return(json_fixture)
      end

      it 'generates correct JUnit XML including retries' do
        test_plan = Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path)
        junit_xml = test_plan.to_xml

        expected_xml_path = File.expand_path('../fixtures/Xcode26-Mixed-XCTest-SwiftTesting-WithRetries.junit', __FILE__)
        expected_xml = File.read(expected_xml_path)
        expect(junit_xml.chomp).to eq(expected_xml.chomp)
      end

      it 'generates correct JUnit XML excluding retries' do
        test_plan = Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path, output_remove_retry_attempts: true)
        junit_xml = test_plan.to_xml

        expected_xml_path = File.expand_path('../fixtures/Xcode26-Mixed-XCTest-SwiftTesting-WithoutRetries.junit', __FILE__)
        expected_xml = File.read(expected_xml_path)
        expect(junit_xml.chomp).to eq(expected_xml.chomp)
      end

      describe 'with flatten_nested_testsuites' do
        def junit_doc(flatten_nested_testsuites:)
          test_plan = Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path, flatten_nested_testsuites: flatten_nested_testsuites)
          REXML::Document.new(test_plan.to_xml)
        end

        let(:flat) { junit_doc(flatten_nested_testsuites: true) }
        let(:nested) { junit_doc(flatten_nested_testsuites: false) }

        it 'writes no <testsuite> inside another' do
          expect(REXML::XPath.match(nested, '//testsuite/testsuite')).not_to be_empty
          expect(REXML::XPath.match(flat, '//testsuite/testsuite')).to be_empty
        end

        it 'writes one suite per test target, named after it' do
          names = REXML::XPath.match(flat, '/testsuites/testsuite').map { |suite| suite.attributes['name'] }
          expect(names).to eq(['FastlaneTrainerExampleTests', 'FastlaneTrainerExampleUITests', 'FastlaneTrainerExampleXCTests'])
        end

        it 'keeps the nesting in each test case classname, as the path of Swift type names' do
          suite = REXML::XPath.first(flat, "/testsuites/testsuite[@name='FastlaneTrainerExampleTests']")
          test_case = REXML::XPath.first(suite, "testcase[@name='Valid email formats']")
          expect(test_case.attributes['classname']).to eq('FastlaneTrainerTests.UserTests.RegistrationTests.EmailTests')
        end

        it 'keeps every test case and the totals' do
          testcases = ->(doc) { REXML::XPath.match(doc, '//testcase').map { |test_case| test_case.attributes.values_at('classname', 'name') } }
          expect(testcases.call(flat)).to match_array(testcases.call(nested))

          root = flat.root
          %w(tests failures skipped).each do |count|
            expect(root.attributes[count]).to eq(nested.root.attributes[count])
            suites_sum = REXML::XPath.match(flat, '/testsuites/testsuite').sum { |suite| suite.attributes[count].to_i }
            expect(suites_sum).to eq(root.attributes[count].to_i), "sum of the suites' #{count}"
          end
        end

        it 'gives each flattened suite the configuration and device properties' do
          suites = REXML::XPath.match(flat, '/testsuites/testsuite')
          expect(suites).to all(satisfy { |suite| suite.elements['properties'] })
        end
      end
    end

    # JSON that xcresulttool 25 (Xcode 27) printed for the unit test targets of the fixture project.
    # Failure messages have no `File.swift:42: ` prefix; their location is in `sourceLocation`, as an absolute path.
    describe 'Xcode 27 (xcresulttool 25) JSON' do
      let(:xcresult_path) { File.expand_path('../fixtures/Xcode27-Mixed-XCTest-SwiftTesting.xcresult', __FILE__) }
      let(:json_fixture) { JSON.parse(File.read(File.expand_path('../fixtures/Xcode27-Mixed-XCTest-SwiftTesting.json', __FILE__))) }

      before do
        allow(Trainer::XCResult::Parser).to receive(:xcresult_to_json).with(xcresult_path).and_return(json_fixture)
        # The checkout folder of the CI run that the fixture paths point to
        allow(Dir).to receive(:pwd).and_return('/Users/runner/work/fastlane/fastlane')
      end

      it 'generates correct JUnit XML including retries' do
        junit_xml = Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path).to_xml

        expected_xml = File.read(File.expand_path('../fixtures/Xcode27-Mixed-XCTest-SwiftTesting-WithRetries.junit', __FILE__))
        expect(junit_xml.chomp).to eq(expected_xml.chomp)
      end

      it 'generates correct JUnit XML excluding retries' do
        junit_xml = Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path, output_remove_retry_attempts: true).to_xml

        expected_xml = File.read(File.expand_path('../fixtures/Xcode27-Mixed-XCTest-SwiftTesting-WithoutRetries.junit', __FILE__))
        expect(junit_xml.chomp).to eq(expected_xml.chomp)
      end

      it 'writes the failure location relative to the working directory' do
        doc = REXML::Document.new(Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path).to_xml)
        failure = REXML::XPath.first(doc, "//testcase[@name='testBasicAssertions()']/failure")

        expect(failure.attributes['message']).to eq('XCTAssertFalse failed - False should be false')
        expect(failure.text).to eq('trainer/spec/fixtures/Xcode16-Mixed-XCTest-SwiftTesting-Project/FastlaneTrainerExampleXCTests/FastlaneTrainerExampleXCTests.swift:53')
        expect(failure.parent.attributes['file']).to eq('trainer/spec/fixtures/Xcode16-Mixed-XCTest-SwiftTesting-Project/FastlaneTrainerExampleXCTests/FastlaneTrainerExampleXCTests.swift')
        expect(failure.parent.attributes['line']).to eq('53')
      end

      it 'keeps the absolute path of a failure outside the working directory' do
        allow(Dir).to receive(:pwd).and_return('/Users/runner/work/other')
        doc = REXML::Document.new(Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path).to_xml)
        failure = REXML::XPath.first(doc, "//testcase[@name='testBasicAssertions()']/failure")

        expect(failure.text).to eq('/Users/runner/work/fastlane/fastlane/trainer/spec/fixtures/Xcode16-Mixed-XCTest-SwiftTesting-Project/FastlaneTrainerExampleXCTests/FastlaneTrainerExampleXCTests.swift:53')
      end
    end

    # Like the Xcode 26 group, reads the JSON xcresulttool 23 printed for the bundle, so it runs on every Xcode.
    # This fixture has nested suites and retries.
    describe 'Xcode 16 (xcresulttool 23) JSON with flatten_nested_testsuites' do
      let(:xcresult_path) { File.expand_path('../fixtures/Xcode16-Mixed-XCTest-SwiftTesting.xcresult', __FILE__) }
      let(:json_fixture) { JSON.parse(File.read(File.expand_path('../fixtures/Xcode16-Mixed-XCTest-SwiftTesting.json', __FILE__))) }

      before do
        allow(Trainer::XCResult::Parser).to receive(:xcresult_to_json).with(xcresult_path).and_return(json_fixture)
      end

      def junit_doc(flatten_nested_testsuites:, output_remove_retry_attempts:)
        test_plan = Trainer::XCResult::Parser.parse_xcresult(path: xcresult_path,
                                                             output_remove_retry_attempts: output_remove_retry_attempts,
                                                             flatten_nested_testsuites: flatten_nested_testsuites)
        REXML::Document.new(test_plan.to_xml)
      end

      def testcase_xml(doc)
        # Without the indentation between tags, which depends on how deep the suite is
        REXML::XPath.match(doc, '//testcase').map { |test_case| test_case.to_s.gsub(/>\s+</, '><') }
      end

      [true, false].each do |output_remove_retry_attempts|
        context "and output_remove_retry_attempts: #{output_remove_retry_attempts}" do
          let(:flat) { junit_doc(flatten_nested_testsuites: true, output_remove_retry_attempts: output_remove_retry_attempts) }
          let(:nested) { junit_doc(flatten_nested_testsuites: false, output_remove_retry_attempts: output_remove_retry_attempts) }

          it 'writes the same test cases, retries included or not, in one suite per target' do
            expect(REXML::XPath.match(nested, '//testsuite/testsuite')).not_to be_empty
            expect(REXML::XPath.match(flat, '//testsuite/testsuite')).to be_empty
            expect(testcase_xml(flat)).to eq(testcase_xml(nested))
            expect(testcase_xml(flat).count).to eq(output_remove_retry_attempts ? 64 : 112)
          end

          it 'keeps the totals, and the suites add up to them' do
            %w(tests failures skipped).each do |count|
              expect(flat.root.attributes[count]).to eq(nested.root.attributes[count])
              suites_sum = REXML::XPath.match(flat, '/testsuites/testsuite').sum { |suite| suite.attributes[count].to_i }
              expect(suites_sum).to eq(flat.root.attributes[count].to_i), "sum of the suites' #{count}"
            end
          end

          it 'keeps the configuration and device properties on each target suite' do
            properties = lambda do |doc|
              REXML::XPath.match(doc, '/testsuites/testsuite').map do |suite|
                [suite.attributes['name'], REXML::XPath.match(suite, 'properties/property').map { |property| property.attributes.values_at('name', 'value').map(&:to_s) }]
              end
            end
            expect(properties.call(flat)).to eq(properties.call(nested))
            expect(properties.call(flat).map(&:last)).to all(include(['Configuration', a_kind_of(String)], ['device', a_kind_of(String)]))
          end
        end
      end
    end
  end
end

require_relative 'helper'
require_relative 'test_case_attributes'
require_relative 'repetition'

module Trainer
  module XCResult
    # Represents a test case, including its retries (aka repetitions)
    class TestCase
      include TestCaseAttributes

      FAILURE_LOCATION_REGEX = /\A(?<file>[^:\n]+):(?<line>\d+): /

      attr_reader :name
      attr_reader :identifier
      attr_reader :duration
      attr_reader :result
      attr_reader :classname
      attr_reader :argument
      # @return [Array<Repetition>] Array of retry attempts for this test case, **including the initial attempt**
      # This will be `nil` if the test case was not run multiple times, but will contain all repetitions if it was run more than once.
      attr_reader :retries
      attr_reader :failure_messages
      attr_reader :failure_locations
      attr_reader :source_references
      attr_reader :attachments
      attr_reader :tags

      def initialize(
        name:, identifier:, duration:, result:, classname:, argument: nil, tags: [], retries: nil,
        failure_messages: [], failure_locations: [], source_references: [], attachments: []
      )
        @name = name
        @identifier = identifier
        @duration = duration
        @result = result
        @classname = classname
        @argument = argument
        @tags = tags
        @retries = retries
        @failure_messages = failure_messages
        @failure_locations = failure_locations
        @source_references = source_references
        @attachments = attachments
      end

      def self.from_json(node:)
        node = merge_devices(node)

        # Handle test case arguments
        argument_nodes = Helper.find_json_children(node, 'Arguments')
        argument_nodes = [nil] if argument_nodes.empty?

        # Generate test cases for each argument
        argument_nodes.map do |arg_node|
          # For repetition nodes, failure messages, source refs, attachments and result attributes,
          # Search them as children of the argument child node if present, of the test case node otherwise.
          node_for_attributes = arg_node || node

          retries = Helper.find_json_children(node_for_attributes, 'Repetition', 'Test Case Run')
                         &.map { |rep_node| Repetition.from_json(node: rep_node) } || []

          failure_messages = if retries.empty?
                               extract_failure_messages(node_for_attributes)
                             else
                               retries.flat_map(&:failure_messages)
                             end

          failure_locations = if retries.empty?
                                extract_failure_locations(node_for_attributes)
                              else
                                retries.flat_map(&:failure_locations)
                              end

          source_references = if retries.empty?
                                extract_source_references(node_for_attributes)
                              else
                                retries.flat_map(&:source_references)
                              end

          attachments = if retries.empty?
                          extract_attachments(node_for_attributes)
                        else
                          retries.flat_map(&:attachments)
                        end

          new(
            name: node['name'],
            identifier: node['nodeIdentifier'],
            duration: extract_duration(node),
            result: node_for_attributes['result'],
            classname: extract_classname(node),
            argument: arg_node&.[]('name'), # Only set if there is an argument
            tags: node['tags'] || [],
            retries: retries,
            failure_messages: failure_messages,
            failure_locations: failure_locations,
            source_references: source_references,
            attachments: attachments
          )
        end
      end

      # Generates XML nodes for the test case
      #
      # @return [Array<REXML::Element>] An array of XML <testcase> elements
      #
      # - If no retries, the array contains a single <testcase> element
      # - If retries, the array contains one <testcase> element per retry
      def to_xml_nodes
        runs = @retries.nil? || @retries.empty? ? [nil] : @retries

        runs.map do |run|
          Helper.create_xml_element('testcase',
            name: if @argument.nil?
                    @name
                  else
                    @name.match?(/(\(.*\))/) ? @name.gsub(/(\(.*\))/, "(#{@argument})") : "#{@name} (#{@argument})"
                  end,
            classname: @classname,
            time: (run || self).duration.to_s).tap do |testcase|
            add_xml_result_elements(testcase, run || self)
            add_properties_to_xml(testcase, repetition_name: run&.name)
          end
        end
      end

      def retries_count
        @retries&.count || 0
      end

      # Result of the final attempt (last repetition), or the overall result when there are no retries.
      # When retry attempts are removed, counts should reflect this final outcome rather than the
      # aggregate `@result`, which xcresulttool reports as `Failed` even if the test was skipped on retry.
      def final_result
        @retries && !@retries.empty? ? @retries.last.result : @result
      end

      def final_failed?
        final_result == 'Failed'
      end

      def final_skipped?
        final_result == 'Skipped'
      end

      def total_tests_count(output_remove_retry_attempts: false)
        return 1 if output_remove_retry_attempts

        retries_count > 0 ? retries_count : 1
      end

      def total_failures_count(output_remove_retry_attempts: false)
        return final_failed? ? 1 : 0 if output_remove_retry_attempts

        if retries_count > 0
          @retries.count(&:failed?)
        elsif failed?
          1
        else
          0
        end
      end

      # With several run destinations, each device's results are in a `Device` child of the test case.
      # Read them as children of the test case, with one `Arguments` node per argument across devices.
      def self.merge_devices(node)
        devices = Helper.find_json_children(node, 'Device')
        return node if devices.empty?

        arguments = {}
        children = (node['children'] - devices)
        devices.each do |device|
          occurrences = Hash.new(0)
          (device['children'] || []).each do |child|
            next children << child unless child['nodeType'] == 'Arguments'

            key = [child['name'], occurrences[child['name']] += 1]
            if (merged = arguments[key])
              merged['children'] += child['children'] || []
              merged['result'] = 'Failed' if child['result'] == 'Failed'
            else
              arguments[key] = child.merge('children' => child['children'] || [])
              children << arguments[key]
            end
          end
        end
        node.merge('children' => children)
      end
      private_class_method :merge_devices

      def self.extract_classname(node)
        return nil if node['nodeIdentifier'].nil?

        parts = node['nodeIdentifier'].split('/')
        parts[0...-1].join('.')
      end
      private_class_method :extract_classname

      private

      # Adds <properties> element to the XML <testcase> element
      #
      # @param testcase [REXML::Element] The XML testcase element to add properties to
      # @param repetition_name [String, nil] Name of the retry attempt, if this is a retry
      #
      # Properties added:
      # - if argument is present:
      #   - `testname`: Raw test name (as in such case, <testcase name="…"> would contain a mix of the test name and the argument)
      #   - `argument`: Test argument value
      # - `repetitionN`: Name of the retry attempt if present
      # - `source_referenceN`: Source code references (file/line) for failures
      # - `attachmentN`: Test attachments like screenshots
      # - `tagN`: Test tags/categories
      #
      # <properties> element is only added to the XML if at least one property exists
      def add_properties_to_xml(testcase, repetition_name: nil)
        properties = Helper.create_xml_element('properties')

        # Add argument as property
        if @argument
          name_prop = Helper.create_xml_element('property', name: "testname", value: @name)
          properties.add_element(name_prop)
          prop = Helper.create_xml_element('property', name: "argument", value: @argument)
          properties.add_element(prop)
        end

        # Add repetition as property
        if repetition_name
          prop = Helper.create_xml_element('property', name: "repetition", value: repetition_name)
          properties.add_element(prop)
        end

        # Add source references as properties
        (@source_references || []).each_with_index do |ref, index|
          prop = Helper.create_xml_element('property', name: "source_reference#{index + 1}", value: ref)
          properties.add_element(prop)
        end

        # Add attachments as properties
        (@attachments || []).each_with_index do |attachment, index|
          prop = Helper.create_xml_element('property', name: "attachment#{index + 1}", value: attachment)
          properties.add_element(prop)
        end

        # Add tags as properties
        (@tags || []).sort.each_with_index do |tag, index|
          prop = Helper.create_xml_element('property', name: "tag#{index + 1}", value: tag)
          properties.add_element(prop)
        end

        # Only add properties to testcase if it has child elements
        testcase.add_element(properties) if properties.elements.any?
      end

      # Adds <failure> and <skipped> elements to the XML <testcase> element based on test status
      #
      # @param testcase [REXML::Element] The XML testcase element to add result elements to
      # @param test_obj [Repetition, TestCase] Object representing the test result
      #   This can be either a Repetition object or the TestCase itself.
      #   Must respond to the following methods:
      #   - failed? [Boolean]: Indicates if the test failed
      #   - skipped? [Boolean]: Indicates if the test was skipped
      #   - failure_messages [Array<String>, nil]: List of failure messages (optional)
      #   - failure_locations [Array<String, nil>, nil]: Location of each failure message (optional)
      #
      # Adds:
      # - <failure> elements with messages for failed tests.
      #   The failure location (`path/to/File.swift:42`) is added as the text of the <failure> element.
      #   It comes from xcresulttool's source location, or else from a `File.swift:42: ` prefix of the message.
      # - `file` and `line` attributes on the <testcase>, from the first failure with a location,
      #   which reporters such as action-junit-report read
      # - <skipped> element for skipped tests
      # - No elements added for passed tests
      def add_xml_result_elements(testcase, test_obj)
        if test_obj.failed?
          messages = test_obj.failure_messages&.any? ? test_obj.failure_messages : [nil]
          locations = messages.each_with_index.map { |msg, index| test_obj.failure_locations&.[](index) || failure_location(msg) }

          first_location = locations.compact.first
          if first_location
            file, _, line = first_location.rpartition(':')
            testcase.add_attributes('file' => file, 'line' => line)
          end

          messages.zip(locations).each do |msg, location|
            failure = Helper.create_xml_element('failure', message: msg)
            failure.add_text(location) if location
            testcase.add_element(failure)
          end
        elsif test_obj.skipped?
          testcase.add_element(Helper.create_xml_element('skipped', message: test_obj.failure_messages&.first))
        end
      end

      # Extracts the location from a failure message like `File.swift:42: XCTAssertTrue failed`
      #
      # @param message [String, nil] The failure message reported by xcresulttool
      # @return [String, nil] The location as `"File.swift:42"`, or nil if the message does not start with one
      def failure_location(message)
        match = message&.match(FAILURE_LOCATION_REGEX)
        return nil if match.nil?

        "#{match[:file]}:#{match[:line]}"
      end
    end
  end
end

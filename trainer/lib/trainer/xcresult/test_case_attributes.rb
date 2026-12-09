require_relative 'helper'

module Trainer
  module XCResult
    # Mixin for shared attributes between TestCase and Repetition
    module TestCaseAttributes
      def self.included(base)
        base.extend(ClassMethods)
      end

      def passed?
        @result == 'Passed'
      end

      def failed?
        @result == 'Failed'
      end

      def skipped?
        @result == 'Skipped'
      end

      module ClassMethods
        # durationInSeconds exists from Xcode 16.3; older bundles only have the rounded, localized duration string
        def extract_duration(node)
          seconds = node['durationInSeconds']
          return seconds.to_f unless seconds.nil?

          parse_duration(node['duration'])
        end

        def parse_duration(duration_str)
          return 0.0 if duration_str.nil?

          # Handle different duration formats: "1m 5s", "22s", "0,011s"
          if duration_str.include?('m')
            # Parse format like "1m 5s"
            parts = duration_str.split
            minutes = parts.find { |p| p.include?('m') }&.gsub('m', '').to_f
            seconds = parts.find { |p| p.include?('s') }&.gsub(',', '.')&.chomp('s').to_f
            minutes * 60 + seconds
          else
            # Parse format like "22s", "0,011s"
            duration_str.gsub(',', '.').chomp('s').to_f
          end
        end

        def extract_failure_messages(node)
          failure_message_nodes(node).map { |msg| msg['name'] }
        end

        # Locations of the failures, in the same order as `extract_failure_messages`
        #
        # @return [Array<String, nil>] `"path/to/File.swift:42"` for each failure, or nil when xcresulttool gave no location.
        #   The path is relative to the working directory when the file is inside it, absolute otherwise.
        def extract_failure_locations(node)
          failure_message_nodes(node).map do |msg|
            # sourceLocation exists from xcresulttool 25 (Xcode 27); older versions put the location in the message
            location = msg['sourceLocation']
            next nil if location.nil? || location['filePath'].nil?

            "#{Helper.relative_to_working_directory(location['filePath'])}:#{location['lineNumber']}"
          end
        end

        def failure_message_nodes(node)
          node['children']&.select { |child| child['nodeType'] == 'Failure Message' } || []
        end

        def extract_source_references(node)
          node['children']
            &.select { |child| child['nodeType'] == 'Source Code Reference' }
            &.map { |ref| ref['name'] } || []
        end

        def extract_attachments(node)
          node['children']
            &.select { |child| child['nodeType'] == 'Attachment' }
            &.map { |attachment| attachment['name'] } || []
        end
      end
    end
  end
end

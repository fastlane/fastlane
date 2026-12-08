module Fastlane
  module Actions
    # A custom action that the Swift package runner calls through RubyCommand, see run.sh
    class SpmRunnerArrayAction < Action
      def self.run(params)
        ["a", "b"]
      end

      def self.description
        "Returns two strings"
      end

      def self.return_type
        :array_of_strings
      end

      def self.is_supported?(platform)
        true
      end
    end
  end
end

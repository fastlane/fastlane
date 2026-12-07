module Fastlane
  module Actions
    # A custom action that the Swift package runner calls through RubyCommand, see run.sh
    class SpmRunnerBoolAction < Action
      def self.run(params)
        true
      end

      def self.description
        "Returns true"
      end

      def self.return_type
        :bool
      end

      def self.is_supported?(platform)
        true
      end
    end
  end
end

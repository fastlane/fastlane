module Fastlane
  module Actions
    # A custom action that the Swift package runner calls through RubyCommand, see run.sh
    class SpmRunnerIntAction < Action
      def self.run(params)
        3
      end

      def self.description
        "Returns 3"
      end

      def self.return_type
        :int
      end

      def self.is_supported?(platform)
        true
      end
    end
  end
end

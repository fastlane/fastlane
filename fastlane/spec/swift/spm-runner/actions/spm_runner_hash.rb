module Fastlane
  module Actions
    # A custom action that the Swift package runner calls through RubyCommand, see run.sh
    class SpmRunnerHashAction < Action
      def self.run(params)
        { "text" => params[:text] }
      end

      def self.description
        "Returns its text option in a hash"
      end

      def self.available_options
        [FastlaneCore::ConfigItem.new(key: :text, description: "The text to return")]
      end

      def self.return_type
        :hash
      end

      def self.is_supported?(platform)
        true
      end
    end
  end
end

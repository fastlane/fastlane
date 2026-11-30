module Fastlane
  module Actions
    class GooglePlayTrackReleasesAction < Action
      # Define options that are applicable for this action.
      OPTIONS = [
        :package_name,
        :track,
        :key,
        :issuer,
        :json_key,
        :json_key_data,
        :root_url,
        :timeout
      ]

      def self.run(params)
        require 'supply'
        require 'supply/options'
        require 'supply/reader'

        Supply.config = params

        releases = Supply::Reader.new.track_releases || []
        releases
      end

      #####################################################
      # @!group Documentation
      #####################################################

      def self.description
        "Retrieves release information for each release in a Google Play track"
      end

      def self.details
        "More information: [https://docs.fastlane.tools/actions/supply/](https://docs.fastlane.tools/actions/supply/)"
      end

      def self.available_options
        require 'supply'
        require 'supply/options'

        Supply::Options.available_options.select do |option|
          OPTIONS.include?(option.key)
        end
      end

      def self.output; end

      def self.return_value
        "Array of hashes, one per release in the track, each with :name, :version_codes, :status, and :user_fraction"
      end

      def self.authors
        ["brainbicycle"]
      end

      def self.is_supported?(platform)
        platform == :android
      end

      def self.example_code
        [
          'google_play_track_releases(track: "beta")'
        ]
      end

      def self.category
        :misc
      end
    end
  end
end

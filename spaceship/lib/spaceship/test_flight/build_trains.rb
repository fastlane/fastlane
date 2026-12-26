require_relative 'build'

module Spaceship::TestFlight
  class BuildTrains < Hash
    ##
    # BuildTrains represent the collection of builds for a `train_version`
    #
    # Note: builds returned by BuildTrains are _partially_ complete. Properties
    # such as `exportCompliance`, `testInfo` and many others are not provided.
    # It is the responsibility of Build to lazy-load the necessary properties.
    #
    # See `Spaceship::TestFlight::Build#reload`

    def self.all(app_id: nil, platform: nil, retry_count: 3)
      filter_platform = Spaceship::ConnectAPI::Platform.map(platform) if platform
      connect_builds = Spaceship::ConnectAPI::Build.all(
        app_id: app_id,
        sort: "uploadedDate",
        platform: filter_platform
      )

      trains = self.new
      connect_builds.each do |connect_build|
        train_version = connect_build.app_version
        trains[train_version] ||= []
        trains[train_version] << connect_build.to_testflight_build
      end

      trains
    end

    # @deprecated Use {#[]} instead.
    def get(key)
      warn("Spaceship::TestFlight::BuildTrains#get has been deprecated, use #[] instead.")
      self[key]
    end

    # @deprecated Use {#keys} instead.
    def versions
      warn("Spaceship::TestFlight::BuildTrains#versions has been deprecated, use #keys instead.")
      keys
    end
  end
end

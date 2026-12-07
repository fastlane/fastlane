require 'spaceship/connect_api/models/app_screenshot'
require 'spaceship/connect_api/models/app_screenshot_set'

require_relative 'app_screenshot'

module Deliver
  # This clsas enables you to compare equality between different representations of the screenshots
  # in the standard API `Array#-` that requires objects to implements `eql?` and `hash`.
  class ScreenshotComparable
    # A unique key value that is consist of locale, display type, filename, and checksum.
    attr_reader :key

    # locale/display type/filename, to name the screenshot in messages
    attr_reader :path

    # A hash object that contains the source data of this representation class
    attr_reader :context

    def self.create_from_local(screenshot:, app_screenshot_set:)
      raise ArgumentError unless screenshot.kind_of?(Deliver::AppScreenshot)
      raise ArgumentError unless app_screenshot_set.kind_of?(Spaceship::ConnectAPI::AppScreenshotSet)

      new(
        path: "#{screenshot.language}/#{app_screenshot_set.screenshot_display_type}/#{File.basename(screenshot.path)}",
        checksum: calculate_checksum(screenshot.path),
        context: {
          screenshot: screenshot,
          app_screenshot_set: app_screenshot_set
        }
      )
    end

    def self.create_from_remote(app_screenshot:, app_screenshot_set:, locale:)
      raise ArgumentError unless app_screenshot.kind_of?(Spaceship::ConnectAPI::AppScreenshot)
      raise ArgumentError unless app_screenshot_set.kind_of?(Spaceship::ConnectAPI::AppScreenshotSet)
      raise ArgumentError unless locale.kind_of?(String)

      new(
        path: "#{locale}/#{app_screenshot_set.screenshot_display_type}/#{app_screenshot.file_name}",
        checksum: app_screenshot.source_file_checksum,
        context: {
          app_screenshot: app_screenshot,
          locale: locale
        }
      )
    end

    def self.calculate_checksum(path)
      bytes = File.binread(path)
      Digest::MD5.hexdigest(bytes)
    end

    def initialize(path:, checksum:, context:)
      @path = path
      @key = "#{path}/#{checksum}"
      @context = context
    end

    def eql?(other)
      key == other.key
    end

    def hash
      key.hash
    end
  end
end

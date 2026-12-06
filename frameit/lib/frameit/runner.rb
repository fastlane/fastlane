require 'etc'
require 'fastimage'
require 'supply/languages'

require_relative 'frame_downloader'
require_relative 'module'
require_relative 'screenshot'
require_relative 'device_types'

module Frameit
  class Runner
    ANDROID_STORE_IMAGE_NAMES = %w(featureGraphic icon promoGraphic tvBanner).freeze
    SUPPLY_LOCALES = Supply::Languages::ALL_LANGUAGES.map { |locale| locale.tr('_', '-').downcase }.freeze

    def initialize
      downloader = FrameDownloader.new
      unless downloader.frames_exist?
        downloader.download_frames
      end
    end

    def run(path, color = nil, platform = nil)
      unless color
        color = Frameit::Color::SILVER if Frameit.config[:white] || Frameit.config[:silver]
        color = Frameit::Color::GOLD if Frameit.config[:gold]
        color = Frameit::Color::ROSE_GOLD if Frameit.config[:rose_gold]
      end

      screenshots = Dir.glob("#{path}/**/*.{png,PNG}").uniq.reject { |full_path| non_screenshot_asset_path?(full_path) } # uniq because thanks to {png,PNG} there are duplicates

      if screenshots.count > 0
        unsupported_sizes = Queue.new
        requested_workers = Frameit.config[:concurrent_workers].to_i
        if requested_workers > Etc.nprocessors
          UI.important("concurrent_workers is #{requested_workers}, but there are #{Etc.nprocessors} CPUs: more workers than CPUs don't frame faster, and each one uses several hundred MB of memory")
        end
        workers = [requested_workers, screenshots.count].min
        if workers > 1
          # Each screenshot runs its own ImageMagick commands, so they can be framed at the same time
          queue = Queue.new
          screenshots.each { |full_path| queue << full_path }
          queue.close
          Array.new(workers) do
            Thread.new do
              while (full_path = queue.pop)
                frame_screenshot(full_path, color, platform, show_progress: false, unsupported_sizes: unsupported_sizes)
              end
            end
          end.each(&:join)
        else
          screenshots.each { |full_path| frame_screenshot(full_path, color, platform, show_progress: true, unsupported_sizes: unsupported_sizes) }
        end
        report_unsupported_screen_sizes(unsupported_sizes)
      else
        UI.error("Could not find screenshots in current directory: '#{File.expand_path(path)}'")
      end
    ensure
      Editor.clear_reusable_images
    end

    # show_progress: the loading indicator is shared, so it is only shown when framing one screenshot at a time
    def frame_screenshot(full_path, color, platform, show_progress:, unsupported_sizes: nil)
      return if skip_path?(full_path)

      config = create_config(full_path)
      screenshot = Screenshot.new(full_path, color, config, platform)

      return if skip_up_to_date?(screenshot)

      editor = editor(screenshot, config)

      if editor.should_skip?
        UI.message("Skipping framing of screenshot #{screenshot.path}.  No title provided in your Framefile.json or title.strings.")
      elsif show_progress
        Helper.with_loading_indicator("Framing screenshot '#{full_path}'") do
          editor.frame!
        end
      else
        UI.message("Framing screenshot '#{full_path}'")
        editor.frame!
      end
    rescue UnsupportedScreenSizeError => ex
      if unsupported_sizes
        unsupported_sizes << ex.message
      else
        log_error(ex)
      end
    rescue => ex
      log_error(ex)
    end

    # supply keeps store assets directly in <locale>/images; screenshots live in typed directories below it.
    def non_screenshot_asset_path?(path)
      components = Pathname.new(path).each_filename.to_a
      return true if components.any? { |component| component.end_with?(".xcassets") }

      expanded_path = File.expand_path(path)
      basename = File.basename(expanded_path, File.extname(expanded_path))
      return false unless ANDROID_STORE_IMAGE_NAMES.include?(basename)
      return false unless File.basename(File.dirname(expanded_path)) == "images"

      locale = File.basename(File.dirname(expanded_path, 2))
      SUPPLY_LOCALES.include?(locale.tr('_', '-').downcase)
    end

    def report_unsupported_screen_sizes(unsupported_sizes)
      count = unsupported_sizes.size
      return if count == 0

      image_label = count == 1 ? "image" : "images"
      size_label = count == 1 ? "size" : "sizes"
      if FastlaneCore::Globals.verbose?
        UI.important("Skipped #{count} #{image_label} with unsupported screen #{size_label}:")
        messages = Array.new(count) { unsupported_sizes.pop }
        messages.sort_by { |message| unsupported_screen_size_sort_key(message) }.each { |message| UI.verbose(message) }
      else
        paths_label = count == 1 ? "its path" : "their paths"
        UI.important("Skipped #{count} #{image_label} with unsupported screen #{size_label}; run with --verbose to list #{paths_label}")
      end
    end

    def unsupported_screen_size_sort_key(message)
      message[/for path '(.*)'\z/, 1] || message
    end

    def log_error(error)
      UI.error(error.to_s)
      UI.error("Backtrace:\n\t#{error.backtrace.join("\n\t")}") if FastlaneCore::Globals.verbose?
    end

    def skip_path?(path)
      return true if path.include?("_framed.png")
      return true if path.include?(".itmsp/") # a package file, we don't want to modify that
      return true if path.include?("device_frames/") # these are the device frames the user is using
      device = path.rpartition('/').last.partition('-').first # extract device name
      if device.downcase.include?("watch")
        UI.error("Apple Watch screenshots are not framed: '#{path}'")
        return true # we don't care about watches right now
      end
      false
    end

    def skip_up_to_date?(screenshot)
      if !screenshot.outdated? && Frameit.config[:resume]
        UI.message("Skipping framing of screenshot #{screenshot.path} because its framed file seems up-to-date.")
        return true
      end
      false
    end

    def editor(screenshot, config)
      if screenshot.mac?
        return MacEditor.new(screenshot, config)
      else
        return Editor.new(screenshot, config, Frameit.config[:debug_mode])
      end
    end

    # Loads the config (colors, background, texts, etc.)
    # Don't use this method to access the actual text and use `fetch_texts` instead
    def create_config(screenshot_path)
      # Screengrab pulls screenshots to a different folder location
      # frameit only handles two levels of folders, to not break
      # compatibility with Supply we look into a different path for Android
      # Issue https://github.com/fastlane/fastlane/issues/16289
      config_path = File.join(File.expand_path("..", screenshot_path), "Framefile.json")
      config_path = File.join(File.expand_path("../..", screenshot_path), "Framefile.json") unless File.exist?(config_path)
      config_path = File.join(File.expand_path("../../../..", screenshot_path), "Framefile.json") unless File.exist?(config_path)
      file = ConfigParser.new.load(config_path)
      return {} unless file # no config file at all
      file.fetch_value(screenshot_path)
    end
  end
end

require 'did_you_mean'
require_relative 'device_types'

module Frameit
  class ConfigParser
    attr_reader :data

    # The keys frameit reads, by where they appear in Framefile.json. titleHeight is documented for the Mac but unused.
    KNOWN_KEYS = {
      file: %w(device_frame_version default data),
      entry: %w(filter background padding title_min_height stack_title title_below_image show_complete_frame font_scale_factor frame use_platform force_device_type interline_spacing title keyword offset),
      text: %w(text color font fonts font_size font_weight),
      font: %w(font supported),
      offset: %w(offset width titleHeight mask)
    }.freeze

    # A background ImageMagick draws, a color (xc:) or a gradient, instead of an image file
    GENERATED_BACKGROUND = /\A(xc|gradient|radial-gradient):/i

    def self.generated_background?(value)
      GENERATED_BACKGROUND.match?(value.to_s)
    end

    @warned_paths = []
    class << self
      attr_reader :warned_paths
    end

    def load(path)
      return nil unless File.exist?(path) # we are okay with no config at all
      UI.verbose("Parsing config file '#{path}'")
      @path = path
      self.parse(File.read(path))
      # The runner loads the file again for each screenshot
      warn_about_unknown_keys unless ConfigParser.warned_paths.include?(File.expand_path(path))
      ConfigParser.warned_paths << File.expand_path(path)
      self
    end

    # Unknown keys are ignored, so a misspelled one would silently have no effect
    def warn_about_unknown_keys
      return unless @data.kind_of?(Hash)
      check_keys(@data, :file, nil)
      check_entry(@data['default'], 'default')
      Array(@data['data']).each_with_index { |entry, index| check_entry(entry, "data[#{index}]") }
    end

    # @param data (String) the JSON data to be parsed
    def parse(data)
      begin
        @data = JSON.parse(data)
      rescue => ex
        UI.error(ex.message)
        UI.user_error!("Invalid JSON file at path '#{@path}'. Make sure it's a valid JSON file")
      end

      self
    end

    def check_entry(entry, location)
      return unless entry.kind_of?(Hash)
      check_keys(entry, :entry, location)
      %w(title keyword).each do |key|
        next unless entry[key].kind_of?(Hash)
        check_keys(entry[key], :text, "#{location}.#{key}")
        Array(entry[key]['fonts']).each_with_index do |font, index|
          check_keys(font, :font, "#{location}.#{key}.fonts[#{index}]") if font.kind_of?(Hash)
        end
      end
      check_keys(entry['offset'], :offset, "#{location}.offset") if entry['offset'].kind_of?(Hash)
    end

    def check_keys(hash, kind, location)
      (hash.keys - KNOWN_KEYS[kind]).each do |key|
        suggestion = DidYouMean::SpellChecker.new(dictionary: KNOWN_KEYS[kind]).correct(key).first
        hint = suggestion ? " Did you mean '#{suggestion}'?" : ""
        UI.important("frameit ignores the unknown key '#{key}' in #{[location, @path].compact.join(' of ')}.#{hint}")
      end
    end

    # Fetches the finished configuration for a given path. This will try to look for a specific value
    # and fallback to a default value if nothing was found
    def fetch_value(path)
      specifics = @data['data'].select { |a| path.include?(a['filter']) }

      default = @data['default']

      values = default.clone
      specifics.each do |specific|
        values = values.fastlane_deep_merge(specific)
      end

      change_paths_to_absolutes!(values)
      validate_values(values)

      values
    end

    # Use absolute paths instead of relative
    def change_paths_to_absolutes!(values)
      values.each do |key, value|
        if value.kind_of?(Hash)
          change_paths_to_absolutes!(value) # recursive call
        elsif value.kind_of?(Array)
          value.each do |current|
            change_paths_to_absolutes!(current) if current.kind_of?(Hash) # recursive call
          end
        else
          if ['font', 'background'].include?(key) && !ConfigParser.generated_background?(value)
            # Change the paths to relative ones
            # `replace`: to change the content of the string, so it's actually stored
            if @path # where is the config file. We don't have a config file in tests
              containing_folder = File.expand_path('..', @path)
              value.replace(File.expand_path(value, containing_folder))
            end
          end
        end
      end
    end

    # Make sure the paths/colors are valid
    def validate_values(values)
      values.each do |key, value|
        if value.kind_of?(Hash)
          validate_values(value) # recursive call
        else
          validate_key(key, value)
        end
      end
    end

    def validate_key(key, value)
      case key
      when 'font'
        UI.user_error!("Could not find font at path '#{File.expand_path(value)}'") unless File.exist?(value)
      when 'fonts'
        check_fonts(value)
      when 'background'
        UI.user_error!("Could not find background image at path '#{File.expand_path(value)}'") unless File.exist?(value) || ConfigParser.generated_background?(value)
      when 'color'
        UI.user_error!("Invalid color '#{value}'. Must be valid Hex #123123") unless value.include?("#")
      when 'padding'
        unless integer_or_percentage(value) || value.split('x').length == 2
          UI.user_error!("padding must be an integer, or pair of integers of format 'AxB', or a percentage of screen size")
        end
      when 'title_min_height'
        unless integer_or_percentage(value)
          UI.user_error!("title_min_height must be an integer, or a percentage of screen size")
        end
      when 'show_complete_frame', 'title_below_image'
        UI.user_error!("'#{key}' must be a Boolean") unless [true, false].include?(value)
      when 'font_scale_factor'
        UI.user_error!("font_scale_factor must be numeric") unless value.kind_of?(Numeric)
      when 'frame'
        UI.user_error!("Invalid frame color '#{value}'. Frame color must be one of " + Color.all_colors.join(', ')) unless ConfigParser.supported_color?(value)
      when 'use_platform'
        UI.user_error!("Invalid platform type '#{value}'. Available values are " + Platform.all_platforms.join(', ') + ".") unless ConfigParser.supported_platform?(value)
      when 'force_device_type'
        UI.user_error!("Invalid device type '#{value}'. Available values: " + Devices.all_device_names_without_apple.join(', ')) unless ConfigParser.supported_device?(value)
      end
    end

    def check_fonts(value)
      UI.user_error!("`fonts` must be an array") unless value.kind_of?(Array)

      value.each do |current|
        UI.user_error!("You must specify a font path") if current.fetch('font', '').length == 0
        UI.user_error!("Could not find font at path '#{File.expand_path(current.fetch('font'))}'") unless File.exist?(current.fetch('font'))
        UI.user_error!("`supported` must be an array") unless current.fetch('supported', []).kind_of?(Array)
      end
    end

    def integer_or_percentage(value)
      value.kind_of?(Integer) || (value.end_with?('%') && value.to_f > 0)
    end

    def self.supported_color?(value)
      return false if value.nil?
      Color.all_colors.any?(value)
    end

    def self.supported_platform?(value)
      return false if value.nil?
      Platform.all_platforms.any?(value)
    end

    def self.supported_device?(value)
      return !Device.find_device_by_id_or_name(value).nil?
    end
  end
end

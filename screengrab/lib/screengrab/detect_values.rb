require_relative 'module'

module Screengrab
  class DetectValues
    # This is needed to supply default values which are based on config values determined in the initial
    # configuration pass
    def self.set_additional_default_values
      config = Screengrab.config

      # First, try loading the Screengrabfile from the current directory
      config.load_configuration_file(Screengrab.screengrabfile_name)

      # The report only reads output_directory: it needs neither APKs nor app_package_name
      return if config[:report_only]

      validate_apk_paths(config)

      unless config[:tests_package_name]
        config[:tests_package_name] = "#{config[:app_package_name]}.test"
      end
    end

    def self.validate_apk_paths(config)
      [:app_apk_path, :tests_apk_path].each do |key|
        value = config.fetch(key, ask: false)
        next if value.nil? || File.exist?(Helper.resolve_path(value))

        UI.user_error!("Could not find APK file at path '#{value}' for option '#{key}'")
      end
    end
  end
end

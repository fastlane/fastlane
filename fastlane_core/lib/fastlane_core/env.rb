require_relative 'ui/ui'

module FastlaneCore
  class Env
    def self.truthy?(env)
      return false unless ENV[env]
      return false if ["no", "false", "off", "0"].include?(ENV[env].to_s.downcase)
      return true
    end

    # Reads a positive integer, and falls back to the default with a warning on any other value
    def self.positive_integer(env, default)
      value = ENV[env].to_s.strip
      return default if value.empty?

      number = Integer(value, 10, exception: false)
      return number if number&.positive?

      UI.important("Ignoring #{env}=#{value.inspect}, it must be a positive integer. Using #{default} instead")
      return default
    end
  end
end

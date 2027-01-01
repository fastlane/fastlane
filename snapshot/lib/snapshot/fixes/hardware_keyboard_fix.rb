require 'fastlane_core/command_executor'
require_relative '../module'

module Snapshot
  module Fixes
    # Having "Connect Hardware Keyboard" enabled causes issues with entering text in secure textfields
    # Fixes https://github.com/fastlane/fastlane/issues/2494

    class HardwareKeyboardFix
      def self.patch
        UI.verbose("Patching simulator to work with secure text fields")

        FastlaneCore::CommandExecutor.run(
          "defaults", "write", "com.apple.iphonesimulator", "ConnectHardwareKeyboard", "0",
          print_command: FastlaneCore::Globals.verbose?,
          print_output: FastlaneCore::Globals.verbose?,
          error: proc do |output|
            UI.important("Could not disable ConnectHardwareKeyboard default: #{output.to_s.strip}")
          end
        )

        # For > Xcode 9
        # https://stackoverflow.com/questions/38010494/is-it-possible-to-toggle-software-keyboard-via-the-code-in-ui-test/47820883#47820883
        return unless File.exist?(config_path)

        device_preferences = FastlaneCore::CommandExecutor.run(
          "/usr/libexec/PlistBuddy", "-c", "Print :DevicePreferences", config_path,
          print_command: FastlaneCore::Globals.verbose?,
          print_output: FastlaneCore::Globals.verbose?,
          error: proc do |output|
            unless output.to_s.include?("Does Not Exist")
              UI.important("Could not read simulator device preferences from '#{config_path}': #{output.to_s.strip}")
            end
            nil
          end
        )
        return if device_preferences.nil?

        device_preferences.scan(/^    (\S+) =/).flatten.each do |device_id|
          patch_device(device_id)
        end
      end

      def self.patch_device(device_id)
        missing_entry = false
        FastlaneCore::CommandExecutor.run(
          "/usr/libexec/PlistBuddy", "-c", "Set :DevicePreferences:#{device_id}:ConnectHardwareKeyboard false", config_path,
          print_command: FastlaneCore::Globals.verbose?,
          print_output: FastlaneCore::Globals.verbose?,
          error: proc do |output|
            if output.to_s.include?("Does Not Exist")
              missing_entry = true
            else
              UI.important("Could not update ConnectHardwareKeyboard for simulator '#{device_id}': #{output.to_s.strip}")
            end
          end
        )
        return unless missing_entry

        FastlaneCore::CommandExecutor.run(
          "/usr/libexec/PlistBuddy", "-c", "Add :DevicePreferences:#{device_id}:ConnectHardwareKeyboard bool false", config_path,
          print_command: FastlaneCore::Globals.verbose?,
          print_output: FastlaneCore::Globals.verbose?,
          error: proc do |output|
            UI.important("Could not add ConnectHardwareKeyboard for simulator '#{device_id}': #{output.to_s.strip}")
          end
        )
      end
      private_class_method :patch_device

      def self.config_path
        File.join(File.expand_path("~"), "Library", "Preferences", "com.apple.iphonesimulator.plist")
      end
    end
  end
end

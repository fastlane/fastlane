require 'fastlane_core/command_executor'
require_relative '../module'

module Snapshot
  module Fixes
    # This fix is needed due to a bug in UI Tests that creates invalid screenshots when the
    # simulator is not scaled to a 100%
    # Issue: https://github.com/fastlane/fastlane/issues/2578
    # Radar: https://openradar.appspot.com/radar?id=6127019184095232

    class SimulatorZoomFix
      def self.patch
        UI.message("Patching simulators '#{config_path}' to scale to 100%")

        FastlaneCore::DeviceManager.simulators.each do |simulator|
          simulator_name = simulator.name.tr("\s", "-")
          key = "SimulatorWindowLastScale-com.apple.CoreSimulator.SimDeviceType.#{simulator_name}"

          FastlaneCore::CommandExecutor.run(
            "defaults", "write", config_path, key, "1.0",
            print_command: FastlaneCore::Globals.verbose?,
            print_output: FastlaneCore::Globals.verbose?,
            error: proc do |output|
              UI.important("Could not set simulator zoom for '#{simulator.name}': #{output.to_s.strip}")
            end
          )
        end
      end

      def self.config_path
        File.join(File.expand_path("~"), "Library", "Preferences", "com.apple.iphonesimulator.plist")
      end
    end
  end
end

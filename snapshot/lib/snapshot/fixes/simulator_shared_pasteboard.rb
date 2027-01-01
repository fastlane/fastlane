require 'fastlane_core/command_executor'
require_relative '../module'

module Snapshot
  module Fixes
    # Becoming first responder can trigger Pasteboard sync, which can stall and crash the simulator
    # See https://twitter.com/steipete/status/1227551552317140992

    class SharedPasteboardFix
      def self.patch
        UI.verbose("Patching simulator to disable Pasteboard automatic sync")

        FastlaneCore::CommandExecutor.run(
          "defaults", "write", "com.apple.iphonesimulator", "PasteboardAutomaticSync", "-bool", "false",
          print_command: FastlaneCore::Globals.verbose?,
          print_output: FastlaneCore::Globals.verbose?,
          error: proc do |output|
            UI.important("Could not disable simulator Pasteboard automatic sync: #{output.to_s.strip}")
          end
        )
      end
    end
  end
end

module Fastlane
  module Helper
    class AgvtoolHelper
      # For the build number actions' docs: agvtool fails without a Current Project Version, Apple Generic is optional (checked with Xcode 26.2)
      BUILD_NUMBER_SETUP_DOCS = [
        "Set up your Xcode project first, if you haven't already: in your target's Build Settings, set _Current Project Version_ to a number, such as `1`.",
        "Apple's setup also sets _Versioning System_ to _Apple Generic_, which this action doesn't need. Run `man agvtool` for details on the tool this action uses.",
        "Apple's guide, [QA1827](https://developer.apple.com/library/archive/qa/qa1827/_index.html), is archived and shows older versions of Xcode."
      ].join(" ").freeze

      # agvtool edits these files with sed and exits 0 even when a value breaks them:
      # `new-marketing-version release/1.2.3` leaves project.pbxproj empty
      class DamagedProjectError < FastlaneCore::Interface::FastlaneError; end

      # agvtool what-version and next-version exit 6 without a Current Project Version (Xcode 26.2)
      BUILD_NUMBER_SETUP_HINT = "Set up your Xcode project first: in your target's Build Settings, set Current Project Version to a number, such as 1. Run `man agvtool` for details.".freeze

      # Runs an agvtool command in folder, and puts the project files back if it left any unreadable
      def self.run(command, folder:)
        require 'xcodeproj'

        files = files_agvtool_edits(folder)
        originals = files.to_h { |path| [path, File.binread(path)] }

        output = Actions.sh(command)

        damaged = files.reject { |path| readable?(path) }
        unless damaged.empty?
          originals.each { |path, content| File.binwrite(path, content) }
          relative = damaged.map { |path| path.delete_prefix("#{File.expand_path(folder)}/") }
          raise DamagedProjectError.new, "agvtool left #{relative.join(', ')} unreadable, so they were put back as they were. agvtool printed: #{output.to_s.strip}"
        end

        output
      end

      def self.files_agvtool_edits(folder)
        folder = File.expand_path(folder)
        projects = Dir[File.join(folder, '*.xcodeproj')]
        info_plists = projects.flat_map do |project_path|
          Xcodeproj::Project.open(project_path).targets.flat_map do |target|
            target.build_configurations.map { |config| config.build_settings['INFOPLIST_FILE'] }
          end
        rescue StandardError
          []
        end

        paths = projects.map { |project_path| File.join(project_path, 'project.pbxproj') }
        paths += info_plists.compact.uniq.map { |plist| File.expand_path(plist.sub(/\A\$[({]SRCROOT[)}]/, '.'), folder) }
        paths.select { |path| File.file?(path) }.uniq
      end

      def self.readable?(path)
        !File.empty?(path) && Xcodeproj::Plist.read_from_path(path).kind_of?(Hash) && plutil_accepts?(path)
      rescue StandardError
        false
      end

      # Xcodeproj reads the <string> that `new-marketing-version 1.0&x` nests into an Info.plist; plutil refuses it
      def self.plutil_accepts?(path)
        return true unless Helper.mac? # agvtool only runs on macOS
        system('plutil', '-lint', '-s', path, out: File::NULL, err: File::NULL) == true
      end
    end
  end
end

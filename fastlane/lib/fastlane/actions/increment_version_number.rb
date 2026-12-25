module Fastlane
  module Actions
    module SharedValues
      VERSION_NUMBER ||= :VERSION_NUMBER
    end

    class IncrementVersionNumberAction < Action
      require 'fastlane/helper/xcodeproj_helper'
      require 'shellwords'

      def self.is_supported?(platform)
        [:ios, :mac].include?(platform)
      end

      def self.run(params)
        # More information about how to set up your project and how it works:
        # https://developer.apple.com/library/ios/qa/qa1827/_index.html

        project_path = Helper.resolve_path(params[:xcodeproj], absolute: true) if params[:xcodeproj]
        folder = project_path ? File.dirname(project_path) : '.'

        command_prefix = [
          'cd',
          Helper.shell_path(folder, absolute: true),
          '&&'
        ].join(' ')

        version_number_build_setting = nil

        begin
          current_version = Actions
                            .sh("#{command_prefix} agvtool what-marketing-version -terse1", log: FastlaneCore::Globals.verbose?)
                            .split("\n")
                            .last
                            .strip

          if current_version =~ /\$\(([\w\-]+)\)/ || current_version =~ /\$\{([\w\-]+)\}/
            version_number_build_setting = $1
            UI.verbose("agvtool returned #{current_version}, resolving it...")
            current_version = GetVersionNumberAction.run(xcodeproj: project_path)
          end
        rescue
          current_version = ''
        end

        if params[:version_number]
          UI.verbose(version_format_error(current_version)) unless current_version =~ version_regex

          # Specific version
          next_version_number = params[:version_number]
        else
          UI.user_error!(version_format_error(current_version)) unless current_version =~ version_regex
          version_array = current_version.split(".").map(&:to_i)

          case params[:bump_type]
          when "bump"
            version_array[-1] = version_array[-1] + 1
            next_version_number = version_array.join(".")
          when "patch"
            UI.user_error!(version_token_error) if version_array.count < 3
            version_array[2] = version_array[2] + 1
            next_version_number = version_array.join(".")
          when "minor"
            UI.user_error!(version_token_error) if version_array.count < 2
            version_array[1] = version_array[1] + 1
            version_array[2] = 0 if version_array[2]
            next_version_number = version_array.join(".")
          when "major"
            UI.user_error!(version_token_error) if version_array.count == 0
            version_array[0] = version_array[0] + 1
            version_array[1] = 0 if version_array[1]
            version_array[2] = 0 if version_array[2]
            next_version_number = version_array.join(".")
          when "specific_version"
            next_version_number = specific_version_number
          end
        end

        # agvtool exits 0 after emptying project.pbxproj on '/' and corrupting Info.plist on '&' or '\'.
        UI.user_error!("The version number (#{next_version_number}) cannot contain '/', '&' or '\\': agvtool would corrupt the project") if next_version_number.to_s =~ %r{[/&\\]}

        command = [
          command_prefix,
          "agvtool new-marketing-version #{next_version_number.to_s.strip.shellescape}"
        ].join(' ')

        if Helper.test?
          Actions.lane_context[SharedValues::VERSION_NUMBER] = command
        else
          Fastlane::Helper::AgvtoolHelper.run(command, folder: folder)
          version_number_build_setting ||= "MARKETING_VERSION"
          update_project_version_build_setting(
            project_path,
            version_number_build_setting,
            next_version_number.to_s.strip
          )
          Actions.lane_context[SharedValues::VERSION_NUMBER] = next_version_number
        end

        return Actions.lane_context[SharedValues::VERSION_NUMBER]
      rescue => ex
        UI.error('Before being able to increment and read the version number from your Xcode project, you first need to setup your project properly. Please follow the guide at https://developer.apple.com/library/content/qa/qa1827/_index.html') unless ex.kind_of?(Fastlane::Helper::AgvtoolHelper::DamagedProjectError)
        raise ex
      end

      def self.version_regex
        /^\d+(\.\d+){0,2}$/
      end

      def self.version_format_error(version)
        "Your current version (#{version}) does not respect the format A or A.B or A.B.C"
      end

      def self.version_token_error
        "Can't increment version"
      end

      def self.update_project_version_build_setting(xcodeproj_path_or_dir, build_setting, version_number)
        project_path_or_dir = xcodeproj_path_or_dir
        if project_path_or_dir.nil?
          xcodeproj_paths = Dir.glob("./*.xcodeproj")
          return if xcodeproj_paths.empty?

          if xcodeproj_paths.size > 1
            return
          end

          project_path_or_dir = xcodeproj_paths.first
        end

        project = Fastlane::Helper::XcodeprojHelper.get_project!(project_path_or_dir)
        changed = Fastlane::Helper::XcodeprojHelper.update_project_build_setting(project, build_setting, version_number)
        project.save if changed[:project]
      end

      def self.description
        "Increment the version number of your project"
      end

      def self.details
        [
          "This action will increment the version number.",
          "Set up your Xcode project first, if you haven't already, following Apple's [QA1827](https://developer.apple.com/library/archive/qa/qa1827/_index.html). That guide is archived and shows older versions of Xcode. Run `man agvtool` for details on the tool this action uses."
        ].join("\n")
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :bump_type,
                                       env_name: "FL_VERSION_NUMBER_BUMP_TYPE",
                                       description: "The type of this version bump. Available: patch, minor, major",
                                       default_value: "bump",
                                       verify_block: proc do |value|
                                         UI.user_error!("Available values are 'patch', 'minor' and 'major'") unless ['bump', 'patch', 'minor', 'major'].include?(value)
                                       end),
          FastlaneCore::ConfigItem.new(key: :version_number,
                                       env_name: "FL_VERSION_NUMBER_VERSION_NUMBER",
                                       description: "Change to a specific version. This will replace the bump type value",
                                       optional: true),
          FastlaneCore::ConfigItem.new(key: :xcodeproj,
                                       env_name: "FL_VERSION_NUMBER_PROJECT",
                                       description: "optional, you must specify the path to your main Xcode project if it is not in the project root directory",
                                       verify_block: proc do |value|
                                         UI.user_error!("Please pass the path to the project, not the workspace") if value.end_with?(".xcworkspace")
                                         UI.user_error!("Could not find Xcode project") unless File.exist?(Helper.resolve_path(value, absolute: true))
                                       end,
                                       optional: true)
        ]
      end

      def self.output
        [
          ['VERSION_NUMBER', 'The new version number']
        ]
      end

      def self.return_type
        :string
      end

      def self.return_value
        "The new version number"
      end

      def self.author
        "serluca"
      end

      def self.example_code
        [
          'increment_version_number # Automatically increment version number',
          'increment_version_number(
            bump_type: "patch" # Automatically increment patch version number
          )',
          'increment_version_number(
            bump_type: "minor" # Automatically increment minor version number
          )',
          'increment_version_number(
            bump_type: "major" # Automatically increment major version number
          )',
          'increment_version_number(
            version_number: "2.1.1" # Set a specific version number
          )',
          'increment_version_number(
            version_number: "2.1.1",                # specify specific version number (optional, omitting it increments patch version number)
            xcodeproj: "./path/to/MyApp.xcodeproj"  # (optional, you must specify the path to your main Xcode project if it is not in the project root directory)
          )',
          'version = increment_version_number'
        ]
      end

      def self.category
        :project
      end
    end
  end
end

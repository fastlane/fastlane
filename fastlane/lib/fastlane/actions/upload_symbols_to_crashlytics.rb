module Fastlane
  module Actions
    class UploadSymbolsToCrashlyticsAction < Action
      def self.run(params)
        require 'tmpdir'

        find_binary_path(params)
        find_dsym_path(params)
        unless params[:app_id]
          find_gsp_path(params)
          find_api_token(params)
        end

        if !params[:app_id] && !params[:gsp_path] && !params[:api_token]
          UI.user_error!('Either Firebase Crashlytics App ID, path to GoogleService-Info.plist or legacy Fabric API key must be given.')
        end

        dsym_paths = []
        dsym_paths << params[:dsym_path] if params[:dsym_path]
        dsym_paths += Actions.lane_context[SharedValues::DSYM_PATHS] if Actions.lane_context[SharedValues::DSYM_PATHS]

        # Allows adding of additional multiple dsym_paths since :dsym_path can be autoset by other actions
        dsym_paths += params[:dsym_paths] if params[:dsym_paths]

        if dsym_paths.count == 0
          UI.error("Couldn't find any dSYMs, please pass them using the dsym_path option")
          return nil
        end

        # Get rid of duplicates (which might occur when both passed and detected)
        dsym_paths = dsym_paths.collect { |a| Helper.resolve_path(a, absolute: true) }
        dsym_paths.uniq!

        max_worker_threads = params[:dsym_worker_threads]
        if max_worker_threads > 1
          UI.message("Using #{max_worker_threads} threads for Crashlytics dSYM upload 🏎")
        end

        worker = FastlaneCore::QueueWorker.new(max_worker_threads) do |dsym_path|
          handle_dsym(params, dsym_path)
        end
        worker.batch_enqueue(dsym_paths)
        results = worker.start

        if results.all?
          UI.success("Successfully uploaded dSYM files to Crashlytics 💯")
        elsif results.any?
          UI.success("Successfully uploaded some dSYM files to Crashlytics 💯")
          UI.important("Some dSYM files failed to upload, see the errors above")
        else
          UI.user_error!("Service failed to upload any dSYM files to Crashlytics")
        end
      end

      # @param current_path this is a path to either a dSYM or a zipped dSYM
      #   this might also be either nested or not, we're flexible
      def self.handle_dsym(params, current_path)
        if current_path.end_with?(".dSYM", ".zip")
          return upload_dsym(params, current_path)
        else
          UI.error("Don't know how to handle '#{current_path}'")
          return false
        end
      end

      def self.upload_dsym(params, path)
        UI.message("Uploading '#{path}'...")
        command = []
        command << Helper.shell_path(params[:binary_path], absolute: true)
        if params[:debug]
          command << "-d"
        end
        if params[:app_id]
          command << "-ai #{params[:app_id].shellescape}"
        elsif params[:gsp_path]
          command << "-gsp #{Helper.shell_path(params[:gsp_path])}"
        elsif params[:api_token]
          command << "-a #{params[:api_token]}"
        end
        command << "-p #{params[:platform] == 'appletvos' ? 'tvos' : params[:platform]}"
        command << Helper.shell_path(path, absolute: true)

        begin
          command_to_execute = command.join(" ")
          UI.verbose("upload_dsym using command: #{command_to_execute}")
          Actions.sh(command_to_execute, log: params[:debug])
          return true
        rescue => ex
          # If it fails - emit the warning, then continue (or crash) depending on "fail_on_error"
          UI.error(ex.to_s)

          if params[:fail_on_error] == true
            raise
          end

          return false
        end
      end

      def self.find_api_token(params)
        return if params[:gsp_path]
        unless params[:api_token].to_s.length > 0
          Dir["./**/Info.plist"].each do |current|
            result = Actions::GetInfoPlistValueAction.run(path: current, key: "Fabric")
            next unless result
            next unless result.kind_of?(Hash)
            params[:api_token] ||= result["APIKey"]
            UI.verbose("found an APIKey in #{current}")
          end
        end
      end

      def self.find_gsp_path(params)
        return if params[:api_token] && params[:gsp_path].nil?

        if params[:gsp_path].to_s.length > 0
          params[:gsp_path] = Helper.resolve_path(params[:gsp_path], absolute: true)
        else
          gsp_path = Dir["./**/GoogleService-Info.plist"].first
          params[:gsp_path] = Helper.resolve_path(gsp_path, absolute: true) unless gsp_path.nil?
        end
      end

      def self.find_binary_path(params)
        params[:binary_path] ||= (Dir["/Applications/Fabric.app/**/upload-symbols"] + Dir["./Pods/Fabric/upload-symbols"] + Dir["./scripts/upload-symbols"] + Dir["./Pods/FirebaseCrashlytics/upload-symbols"]).last
        params[:binary_path] ||= find_spm_binary_paths(params).last
        UI.user_error!("Failed to find Fabric's upload_symbols binary at /Applications/Fabric.app/**/upload-symbols, ./Pods/**/upload-symbols, ./scripts/upload-symbols or in this project's Swift Package Manager checkouts in derived data. Please specify the location of the binary explicitly by using the binary_path option") unless params[:binary_path]

        params[:binary_path] = Helper.resolve_path(params[:binary_path], absolute: true)
      end

      SPM_BINARY_PATH = "SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/upload-symbols"

      # Only this project's derived data: another project's checkout may hold another Firebase version.
      # Xcode names a project's folder "<workspace or project name>-<hash>"; xcodebuild -derivedDataPath has no such folder.
      def self.find_spm_binary_paths(params)
        derived_data_path = params[:derived_data_path]
        derived_data_path ||= ClearDerivedDataAction.xcode_preferences&.dig('IDECustomDerivedDataLocation')
        derived_data_path = File.expand_path(derived_data_path || "~/Library/Developer/Xcode/DerivedData")

        project_names = (Dir["*.xcworkspace"] + Dir["*.xcodeproj"]).map { |path| File.basename(path, ".*") }.uniq
        patterns = [File.join(derived_data_path, SPM_BINARY_PATH)] + project_names.map { |name| File.join(derived_data_path, "#{name}-*", SPM_BINARY_PATH) }
        Dir[*patterns].sort_by { |path| File.mtime(path) }
      end

      # Searched when the action runs rather than as the option's default, which is computed whenever the options are built
      def self.find_dsym_path(params)
        params[:dsym_path] ||= (Dir["./**/*.dSYM"] + Dir["./**/*.dSYM.zip"]).sort_by { |f| File.mtime(f) }.last
      end

      #####################################################
      # @!group Documentation
      #####################################################

      def self.description
        "Upload dSYM symbolication files to Crashlytics"
      end

      def self.details
        [
          "This action allows you to upload symbolication files to Crashlytics. It's extra useful if you use it to download the latest dSYM files from Apple when you use Bitcode. This action will not fail the build if one of the uploads failed by default.",
          "The reason for that is that sometimes some of dSYM files are invalid, and we don't want them to fail the complete build. However, fail_on_build parameter can be used to prevent this behavior."
        ].join("\n")
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :dsym_path,
                                       env_name: "FL_UPLOAD_SYMBOLS_TO_CRASHLYTICS_DSYM_PATH",
                                       description: "Path to the DSYM file or zip to upload. Defaults to the dSYM of the last build_app, or else the most recent .dSYM or .dSYM.zip under the current directory",
                                       default_value: ENV[SharedValues::DSYM_OUTPUT_PATH.to_s],
                                       default_value_dynamic: true,
                                       optional: true,
                                       verify_block: proc do |value|
                                         UI.user_error!("dsym_path can't be empty: pass a path or leave it out") if value.to_s.empty?
                                         path = Helper.resolve_path(value, absolute: true)
                                         UI.user_error!("Couldn't find file at path '#{path}'") unless File.exist?(path)
                                         UI.user_error!("Symbolication file needs to be dSYM or zip") unless value.end_with?(".zip", ".dSYM")
                                       end),
          FastlaneCore::ConfigItem.new(key: :dsym_paths,
                                       env_name: "FL_UPLOAD_SYMBOLS_TO_CRASHLYTICS_DSYM_PATHS",
                                       description: "Paths to the DSYM files or zips to upload",
                                       optional: true,
                                       type: Array,
                                       verify_block: proc do |values|
                                         values.each do |value|
                                           UI.user_error!("dsym_paths can't be empty: pass a path or leave it out") if value.to_s.empty?
                                           path = Helper.resolve_path(value, absolute: true)
                                           UI.user_error!("Couldn't find file at path '#{path}'") unless File.exist?(path)
                                           UI.user_error!("Symbolication file needs to be dSYM or zip") unless value.end_with?(".zip", ".dSYM")
                                         end
                                       end),
          FastlaneCore::ConfigItem.new(key: :api_token,
                                       env_name: "CRASHLYTICS_API_TOKEN",
                                       sensitive: true,
                                       optional: true,
                                       description: "Crashlytics API Key",
                                       verify_block: proc do |value|
                                         UI.user_error!("No API token for Crashlytics given, pass using `api_token: 'token'`") if value.to_s.length == 0
                                       end),
          FastlaneCore::ConfigItem.new(key: :gsp_path,
                                       env_name: "GOOGLE_SERVICES_INFO_PLIST_PATH",
                                       code_gen_sensitive: true,
                                       optional: true,
                                       description: "Path to GoogleService-Info.plist",
                                       verify_block: proc do |value|
                                         UI.user_error!("No Path to GoogleService-Info.plist for Firebase Crashlytics given, pass using `gsp_path: 'path'`") if value.to_s.empty?
                                         path = Helper.resolve_path(value, absolute: true)
                                         UI.user_error!("Couldn't find file at path '#{path}'") unless File.exist?(path)
                                       end),
          FastlaneCore::ConfigItem.new(key: :app_id,
                                       env_name: "CRASHLYTICS_APP_ID",
                                       sensitive: true,
                                       optional: true,
                                       description: "Firebase Crashlytics APP ID",
                                       verify_block: proc do |value|
                                         UI.user_error!("No App ID for Firebase Crashlytics given, pass using `app_id: 'appId'`") if value.to_s.length == 0
                                       end),
          FastlaneCore::ConfigItem.new(key: :binary_path,
                                       env_name: "FL_UPLOAD_SYMBOLS_TO_CRASHLYTICS_BINARY_PATH",
                                       description: "The path to the upload-symbols file of the Fabric app",
                                       optional: true,
                                       verify_block: proc do |value|
                                         UI.user_error!("binary_path can't be empty: pass a path or leave it out") if value.to_s.empty?
                                         value = Helper.resolve_path(value, absolute: true)
                                         UI.user_error!("Couldn't find file at path '#{value}'") unless File.exist?(value)
                                       end),
          FastlaneCore::ConfigItem.new(key: :derived_data_path,
                                       env_name: "FL_UPLOAD_SYMBOLS_TO_CRASHLYTICS_DERIVED_DATA_PATH",
                                       description: "The derived data folder to look for upload-symbols in when Crashlytics comes from Swift Package Manager, if not Xcode's",
                                       optional: true),
          FastlaneCore::ConfigItem.new(key: :platform,
                                       env_name: "FL_UPLOAD_SYMBOLS_TO_CRASHLYTICS_PLATFORM",
                                       description: "The platform of the app (ios, appletvos, mac)",
                                       default_value: "ios",
                                       verify_block: proc do |value|
                                         available = ['ios', 'appletvos', 'mac']
                                         UI.user_error!("Invalid platform '#{value}', must be #{available.join(', ')}") unless available.include?(value)
                                       end),
          FastlaneCore::ConfigItem.new(key: :dsym_worker_threads,
                                       env_name: "FL_UPLOAD_SYMBOLS_TO_CRASHLYTICS_DSYM_WORKER_THREADS",
                                       type: Integer,
                                       default_value: 1,
                                       optional: true,
                                       description: "The number of threads to use for simultaneous dSYM upload",
                                       verify_block: proc do |value|
                                         min_threads = 1
                                         UI.user_error!("Too few threads (#{value}) minimum number of threads: #{min_threads}") unless value >= min_threads
                                       end),
          FastlaneCore::ConfigItem.new(key: :fail_on_error,
                                       env_name: "FL_UPLOAD_SYMBOLS_TO_CRASHLYTICS_FAIL_ON_ERROR",
                                       description: "Should the action fail when an upload fails?",
                                       type: Boolean,
                                       default_value: false),
          FastlaneCore::ConfigItem.new(key: :debug,
                                       env_name: "FL_UPLOAD_SYMBOLS_TO_CRASHLYTICS_DEBUG",
                                       description: "Enable debug mode for upload-symbols",
                                       type: Boolean,
                                       default_value: false)
        ]
      end

      def self.output
        nil
      end

      def self.return_value
        nil
      end

      def self.authors
        ["KrauseFx"]
      end

      def self.is_supported?(platform)
        [:ios, :appletvos].include?(platform)
      end

      def self.example_code
        [
          'upload_symbols_to_crashlytics(dsym_path: "./App.dSYM.zip")'
        ]
      end

      def self.category
        :misc
      end
    end
  end
end

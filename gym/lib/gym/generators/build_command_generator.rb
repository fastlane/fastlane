require 'shellwords'
require_relative '../module'

module Gym
  # Responsible for building the fully working xcodebuild command
  class BuildCommandGenerator
    class << self
      def generate
        parts = prefix
        parts << Gym.config[:xcodebuild_command]
        parts += options
        parts += buildactions
        parts += setting
        parts += pipe

        parts
      end

      def prefix
        ["set -o pipefail &&"]
      end

      # Path to the project or workspace as parameter
      # This will also include the scheme (if given)
      # @return [Array] The array with all the components to join
      def project_path_array
        proj = Gym.project.xcodebuild_parameters
        return proj if proj.count > 0
        UI.user_error!("No project/workspace found")
      end

      def options
        config = Gym.config

        options = []
        options += project_path_array
        options << "-sdk #{config[:sdk].shellescape}" if config[:sdk]
        options << "-toolchain #{config[:toolchain].shellescape}" if config[:toolchain]
        options << "-destination #{config[:destination].shellescape}" if config[:destination]
        options << "-archivePath #{Helper.shell_path(archive_path)}" unless config[:skip_archive]
        options << "-resultBundlePath #{Helper.shell_path(result_bundle_path)}" if config[:result_bundle]
        options << "-showBuildTimingSummary" if config[:build_timing_summary]
        if config[:use_system_scm] && !options.include?("-scmProvider system")
          options << "-scmProvider system"
        end
        options << config[:xcargs] if config[:xcargs]
        options << "OTHER_SWIFT_FLAGS=\"\\\$(value) -Xfrontend -debug-time-function-bodies\"" if config[:analyze_build_time]

        options
      end

      def buildactions
        config = Gym.config

        buildactions = []
        buildactions << :clean if config[:clean]
        buildactions << :build if config[:skip_archive]
        buildactions << :archive unless config[:skip_archive]

        buildactions
      end

      def setting
        setting = []
        if Gym.config[:skip_codesigning]
          setting << "CODE_SIGN_IDENTITY='' CODE_SIGNING_REQUIRED=NO CODE_SIGN_ENTITLEMENTS='' CODE_SIGNING_ALLOWED=NO"
        elsif Gym.config[:codesigning_identity]
          setting << "CODE_SIGN_IDENTITY=#{Gym.config[:codesigning_identity].shellescape}"
        end
        setting
      end

      def pipe
        pipe = []
        pipe << "| tee #{xcodebuild_log_path.shellescape}"

        formatter = Gym.config[:xcodebuild_formatter].chomp
        options = legacy_xcpretty_options

        if Gym.config[:disable_xcpretty] || formatter == ''
          UI.verbose("Not using an xcodebuild formatter")
        elsif !options.empty?
          UI.important("Detected legacy xcpretty being used, so formatting with xcpretty")
          UI.important("Option(s) used: #{options.join(', ')}")
          pipe += pipe_xcpretty
        elsif formatter == 'xcpretty'
          pipe += pipe_xcpretty
        elsif formatter == 'xcbeautify'
          pipe += pipe_xcbeautify
        else
          pipe << "| #{formatter}"
        end

        pipe << "> /dev/null" if Gym.config[:suppress_xcode_output]
        pipe
      end

      def pipe_xcbeautify
        pipe = ['| xcbeautify']

        if FastlaneCore::Helper.colors_disabled?
          pipe << '--disable-colored-output'
        end

        return pipe
      end

      def legacy_xcpretty_options
        options = []

        options << "xcpretty_test_format" if Gym.config[:xcpretty_test_format]
        options << "xcpretty_formatter" if Gym.config[:xcpretty_formatter]
        options << "xcpretty_report_junit" if Gym.config[:xcpretty_report_junit]
        options << "xcpretty_report_html" if Gym.config[:xcpretty_report_html]
        options << "xcpretty_report_json" if Gym.config[:xcpretty_report_json]
        options << "xcpretty_utf" if Gym.config[:xcpretty_utf]

        return options
      end

      def pipe_xcpretty
        UI.important("Using xcpretty can result in missing some build errors and is slower than the preferred xcbeautify. See https://docs.fastlane.tools/best-practices/xcodebuild-formatters/ for more information.")

        pipe = []

        formatter = Gym.config[:xcpretty_formatter]
        pipe << "| xcpretty"
        pipe << " --test" if Gym.config[:xcpretty_test_format]
        pipe << " --no-color" if Helper.colors_disabled?
        pipe << " --formatter " if formatter
        pipe << formatter if formatter
        pipe << "--utf" if Gym.config[:xcpretty_utf]
        report_output_junit = Gym.config[:xcpretty_report_junit]
        report_output_html = Gym.config[:xcpretty_report_html]
        report_output_json = Gym.config[:xcpretty_report_json]
        if report_output_junit
          pipe << " --report junit --output "
          pipe << report_output_junit.shellescape
        elsif report_output_html
          pipe << " --report html --output "
          pipe << report_output_html.shellescape
        elsif report_output_json
          pipe << " --report json-compilation-database --output "
          pipe << report_output_json.shellescape
        end

        pipe
      end

      def post_build
        commands = []
        commands << %{grep -E '^[0-9.]+ms' #{xcodebuild_log_path.shellescape} | grep -vE '^0\.[0-9]' | sort -nr > culprits.txt} if Gym.config[:analyze_build_time]
        commands
      end

      def xcodebuild_log_path
        # When build settings can't be read there's no app name, so name the log after the
        # output instead, which is always set by now
        app_name = Gym.config[:app_name] || Gym.project.app_name_if_lookup_allowed || Gym.config[:output_name]
        file_name = "#{app_name}-#{Gym.config[:scheme]}.log"
        containing = File.expand_path(Gym.config[:buildlog_path])
        FileUtils.mkdir_p(containing)

        return File.join(containing, file_name)
      end

      # The path where archive will be created
      def build_path
        unless Gym.cache[:build_path]
          Gym.cache[:build_path] = Gym.config[:build_path]
          FileUtils.mkdir_p(Gym.cache[:build_path])
        end
        Gym.cache[:build_path]
      end

      def archive_path
        Gym.cache[:archive_path] ||= Helper.resolve_path(Gym.config[:archive_path]) if Gym.config[:archive_path]
        unless Gym.cache[:archive_path]
          file_name = [Gym.config[:output_name], Time.now.strftime("%F %H.%M.%S")] # e.g. 2015-08-07 14.49.12
          Gym.cache[:archive_path] = File.join(build_path, file_name.join(" ") + ".xcarchive")
        end

        if File.extname(Gym.cache[:archive_path]) != ".xcarchive"
          Gym.cache[:archive_path] += ".xcarchive"
        end
        return Gym.cache[:archive_path]
      end

      def result_bundle_path
        unless Gym.cache[:result_bundle_path]
          path = Gym.config[:result_bundle_path]
          path ||= File.join(Gym.config[:output_directory], Gym.config[:output_name] + ".xcresult")
          path = Helper.resolve_path(path)
          if File.directory?(path)
            # xcodebuild accepts extensionless bundles. Avoid clearing an unrelated directory.
            bundle = File.file?(File.join(path, "Info.plist")) && File.directory?(File.join(path, "Data"))
            unless File.extname(path) == ".xcresult" || bundle || (Dir.empty?(path) && !File.identical?(path, Dir.home))
              UI.user_error!("result_bundle_path points to an unrelated directory: #{path}")
            end
            FileUtils.remove_dir(path)
          end
          Gym.cache[:result_bundle_path] = path
        end
        return Gym.cache[:result_bundle_path]
      end
    end
  end
end

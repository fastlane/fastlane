require 'fastlane_core/test_parser'
require 'json'
require_relative 'simulator_launcher_base'

module Snapshot
  class CPUInspector
    def self.hwprefs_available?
      !!FastlaneCore::Helper.which('hwprefs')
    end

    def self.cpu_count
      @cpu_count ||=
        case RUBY_PLATFORM
        when /darwin9/
          `hwprefs cpu_count`.to_i
        when /darwin10/
          (hwprefs_available? ? `hwprefs thread_count` : `sysctl -n hw.physicalcpu_max`).to_i
        when /linux/
          UI.user_error!("We detected that you are running snapshot on Linux, but snapshot is only supported on macOS")
        when /freebsd/
          UI.user_error!("We detected that you are running snapshot on FreeBSD, but snapshot is only supported on macOS")
        else
          if RbConfig::CONFIG['host_os'] =~ /darwin/
            (hwprefs_available? ? `hwprefs thread_count` : `sysctl -n hw.physicalcpu_max`).to_i
          else
            UI.crash!("Cannot find the machine's processor count.")
          end
        end
    end
  end
  class SimulatorLauncher < SimulatorLauncherBase
    # With Xcode 9's ability to run tests on multiple concurrent simulators,
    # this method sets the maximum number of simulators to run simultaneously
    # to avoid overloading your machine.
    def default_number_of_simultaneous_simulators
      cpu_count = CPUInspector.cpu_count
      if cpu_count <= 2
        return cpu_count
      end

      return cpu_count - 1
    end

    def take_screenshots_simultaneously
      languages_finished = {}
      batch_indexes = Hash.new(0)
      launcher_config.launch_args_set.each do |launch_args|
        launcher_config.languages.each_with_index do |language, language_index|
          locale = nil
          if language.kind_of?(Array)
            locale = language[1]
            language = language[0]
          end

          # Clear logs so subsequent xcodebuild executions don't append to old ones
          log_path = xcodebuild_log_path(language: language, locale: locale)
          File.delete(log_path) if File.exist?(log_path)

          # Break up the array of devices into chunks that can
          # be run simultaneously.
          if launcher_config.concurrent_simulators?
            all_devices = launcher_config.devices
            # We have to break up the concurrent simulators by device version too, otherwise there is an error (see #10969)
            by_simulator_version = all_devices.group_by { |d| FastlaneCore::DeviceManager.latest_simulator_version_for_device(d) }.values
            device_batches = by_simulator_version.flat_map { |a| a.each_slice(default_number_of_simultaneous_simulators).to_a }
          else
            # Put each device in it's own array to run tests one at a time
            device_batches = launcher_config.devices.map { |d| [d] }
          end

          device_batches.each do |devices|
            language_key = locale || language
            batch_index = batch_indexes[language_key]
            batch_indexes[language_key] += 1
            languages_finished[language] = launch_simultaneously(devices, language, locale, launch_args, batch_index: batch_index)
          end
        end
      end
      launcher_config.devices.each_with_object({}) do |device, results_hash|
        results_hash[device] = languages_finished
      end
    end

    def launch_simultaneously(devices, language, locale, launch_arguments, batch_index: 0)
      prepare_for_launch(devices, language, locale, launch_arguments)

      add_media(devices, :photo, launcher_config.add_photos) if launcher_config.add_photos
      add_media(devices, :video, launcher_config.add_videos) if launcher_config.add_videos

      command = TestCommandGenerator.generate(
        devices: devices,
        language: language,
        locale: locale,
        log_path: xcodebuild_log_path(language: language, locale: locale),
        batch_index: batch_index
      )

      devices.each { |device_type| override_status_bar(device_type, launcher_config.override_status_bar_arguments) } if launcher_config.override_status_bar

      UI.important("Running snapshot on: #{devices.join(', ')}")

      execute(command: command, language: language, locale: locale, launch_args: launch_arguments, devices: devices, batch_index: batch_index)

      devices.each { |device_type| clear_status_bar(device_type) } if launcher_config.override_status_bar

      return copy_screenshots(language: language, locale: locale, launch_args: launch_arguments, batch_index: batch_index)
    end

    def execute(retries = 0, command: nil, language: nil, locale: nil, launch_args: nil, devices: nil, batch_index: 0)
      prefix_hash = [
        {
          prefix: "Running Tests: ",
          block: proc do |value|
            value.include?("Touching")
          end
        }
      ]
      error_proc = proc do |output, return_code|
        failures_by_device = failed_devices(language: language, locale: locale, batch_index: batch_index)
        self.collected_errors.concat(failures_by_device.select { |_device, messages| messages.any? }.map do |device, messages|
          "#{device}: #{messages.join(', ')}"
        end)

        cleanup_after_failure(devices, language, locale, launch_args, return_code, batch_index: batch_index)

        # no exception raised... that means we need to retry
        UI.error("Caught error... #{return_code}")

        self.current_number_of_retries_due_to_failing_simulator += 1
        if self.current_number_of_retries_due_to_failing_simulator < 20 && return_code != 65
          # If the return code is not 65, we should assume its a simulator failure and retry
          launch_simultaneously(devices, language, locale, launch_args, batch_index: batch_index)
        elsif retries < launcher_config.number_of_retries
          # If there are retries remaining, run the tests again
          retry_tests(retries, command, language, locale, launch_args, devices, failures_by_device, batch_index: batch_index)
        else
          # It's important to raise an error, as we don't want to collect the screenshots
          UI.crash!("Too many errors... no more retries...") if launcher_config.stop_after_first_error
        end
      end
      FastlaneCore::CommandExecutor.execute(command: command,
                                          print_all: true,
                                      print_command: true,
                                             prefix: prefix_hash,
                                            loading: "Loading...",
                                              error: error_proc)
    end

    def cleanup_after_failure(devices, language, locale, launch_args, return_code, batch_index: 0)
      copy_screenshots(language: language, locale: locale, launch_args: launch_args, batch_index: batch_index)

      UI.important("Tests failed while running on: #{devices.join(', ')}")
      UI.important("For more detail about the test failures, check the logs here:")
      UI.important(xcodebuild_log_path(language: language, locale: locale))
      UI.important(" ")
      UI.important("You can also find the test result data here:")
      UI.important(test_results_path)
      UI.important(" ")
      UI.important("You can find the incomplete screenshots here:")
      UI.important(SCREENSHOTS_DIR)
      UI.important(launcher_config.output_directory)
    end

    def retry_tests(retries, command, language, locale, launch_args, devices, failures_by_device = nil, batch_index: 0)
      failures_by_device ||= failed_devices(language: language, locale: locale, batch_index: batch_index)
      retry_devices = devices.select do |device|
        failures = failures_by_device[device]
        failures.nil? || failures.any?
      end
      retry_devices = devices if retry_devices.empty?

      UI.important("Retrying on devices: #{retry_devices.join(', ')}")
      UI.important("Number of retries remaining: #{launcher_config.number_of_retries - retries - 1}")

      # Make sure all needed directories exist for next retry
      # `copy_screenshots` in `cleanup_after_failure` can delete some needed directories
      # https://github.com/fastlane/fastlane/issues/10786
      prepare_directories_for_launch(language: language, locale: locale, launch_arguments: launch_args)

      # Clear errors so a successful retry isn't reported as an over failure
      self.collected_errors = []

      unless retry_devices == devices
        command = TestCommandGenerator.generate(
          devices: retry_devices,
          language: language,
          locale: locale,
          log_path: xcodebuild_log_path(language: language, locale: locale),
          batch_index: batch_index
        )
      end

      execute(retries + 1, command: command, language: language, locale: locale, launch_args: launch_args, devices: retry_devices, batch_index: batch_index)
    end

    def copy_screenshots(language: nil, locale: nil, launch_args: nil, batch_index: 0)
      raw_output = File.read(xcodebuild_log_path(language: language, locale: locale))
      dir_name = locale || language
      if TestCommandGenerator.macos?
        result_bundle = TestCommandGenerator.result_bundle_path(language, locale, batch_index: batch_index)
        Collector.import_screenshots_from_result_bundle(result_bundle) if File.directory?(result_bundle)
      end
      return Collector.fetch_screenshots(raw_output, dir_name, '', launch_args.first)
    end

    def test_results_path
      derived_data_path = TestCommandGenerator.derived_data_path
      return File.join(derived_data_path, 'Logs/Test')
    end

    # This method returns a hash of { device name => [failure messages] }
    # {
    #   'iPhone 7': [], # this empty array indicates success
    #   'iPhone 7 Plus': ["No tests were executed"],
    #   'iPad Air': ["Launch session expired", "Array out of bounds"]
    # }
    def failed_devices(language: nil, locale: nil, batch_index: 0)
      xcresult_devices = failed_devices_from_xcresult(language: language, locale: locale, batch_index: batch_index)
      return xcresult_devices if xcresult_devices

      failed_devices_from_test_summaries
    end

    def failed_devices_from_xcresult(language: nil, locale: nil, batch_index: 0)
      result_bundle = xcresult_path(language: language, locale: locale, batch_index: batch_index)
      return unless result_bundle

      stdout, _stderr, status = Open3.capture3('xcrun', 'xcresulttool', 'get', 'test-results', 'summary', '--path', result_bundle)
      return unless status.success?

      summary = JSON.parse(stdout)
      device_summaries = summary["devicesAndConfigurations"]
      return unless device_summaries

      failure_texts = Array(summary["testFailures"]).map { |failure| failure["failureText"] }.compact
      failed_device_count = device_summaries.count { |device_summary| device_summary["failedTests"].to_i > 0 }

      device_summaries.each_with_object({}) do |device_summary, hash|
        device = device_summary["device"] || {}
        name = device["deviceName"] || device["modelName"]
        next unless name

        failed_tests = device_summary["failedTests"].to_i
        executed_tests = %w[passedTests failedTests skippedTests expectedFailures].sum { |key| device_summary[key].to_i }
        if failed_tests > 0
          hash[name] = if failed_device_count == 1 && failure_texts.any?
                         failure_texts
                       else
                         [xcresult_failure_count_message(failed_tests)]
                       end
        elsif executed_tests == 0
          hash[name] = ["No tests were executed"]
        else
          hash[name] = []
        end
      end
    rescue JSON::ParserError, Errno::ENOENT
      nil
    end

    def xcresult_failure_count_message(failed_tests)
      test_count = failed_tests == 1 ? "1 test" : "#{failed_tests} tests"
      "#{test_count} failed"
    end

    def xcresult_path(language: nil, locale: nil, batch_index: 0)
      if Snapshot.config && (Snapshot.config[:result_bundle] || TestCommandGenerator.macos?)
        configured_path = TestCommandGenerator.result_bundle_path(language, locale, batch_index: batch_index)
        return configured_path if File.directory?(configured_path)
      end

      Dir[File.join(test_results_path, "*.xcresult")].max_by { |path| File.mtime(path) }
    end

    def failed_devices_from_test_summaries
      test_summaries = Dir["#{test_results_path}/*_TestSummaries.plist"]
      test_summaries.each_with_object({}) do |plist, hash|
        summary = FastlaneCore::TestParser.new(plist)
        name = summary.data.first[:run_destination_name]
        if summary.data.first[:number_of_tests] == 0
          hash[name] = ["No tests were executed"]
        else
          tests = Array(summary.data.first[:tests])
          hash[name] = tests.flat_map { |test| Array(test[:failures]).map { |failure| failure[:failure_message] } }
        end
      end
    end

    def xcodebuild_log_path(language: nil, locale: nil)
      # Without build settings there's no app name, so the log is named after the scheme alone
      name_components = [Snapshot.project.app_name_if_lookup_allowed, Snapshot.config[:scheme]].compact

      if Snapshot.config[:namespace_log_files]
        name_components << launcher_config.devices.join('-') if launcher_config.devices.count >= 1
        name_components << language if language
        name_components << locale if locale
      end

      file_name = "#{name_components.join('-')}.log"

      containing = File.expand_path(Snapshot.config[:buildlog_path])
      FileUtils.mkdir_p(containing)

      return File.join(containing, file_name)
    end
  end
end

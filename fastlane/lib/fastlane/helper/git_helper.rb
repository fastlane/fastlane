module Fastlane
  module Actions
    GIT_MERGE_COMMIT_FILTERING_OPTIONS = [:include_merges, :exclude_merges, :only_include_merges].freeze

    module SharedValues
      GIT_BRANCH_ENV_VARS = %w(GIT_BRANCH BRANCH_NAME TRAVIS_BRANCH BITRISE_GIT_BRANCH CI_BUILD_REF_NAME CI_COMMIT_REF_NAME WERCKER_GIT_BRANCH BUILDKITE_BRANCH APPCENTER_BRANCH CIRCLE_BRANCH).reject do |branch|
        # Removing because tests break on CircleCI
        Helper.test? && branch == "CIRCLE_BRANCH"
      end.freeze
    end

    def self.git_log_between(pretty_format, from, to, matching_pattern, merge_commit_filtering, date_format = nil, ancestry_path, app_path)
      command = %w(git log)
      command << "--pretty=#{pretty_format}"
      command << "--grep=#{matching_pattern}" if matching_pattern
      command << "--date=#{date_format}" if date_format
      command << '--ancestry-path' if ancestry_path
      command << "#{from}...#{to}"
      command << git_log_merge_commit_filtering_option(merge_commit_filtering)
      command << app_path if app_path
      git_log_output(command)
    end

    def self.git_log_last_commits(pretty_format, commit_count, matching_pattern, merge_commit_filtering, date_format = nil, ancestry_path, app_path)
      command = %w(git log)
      command << "--pretty=#{pretty_format}"
      command << "--grep=#{matching_pattern}" if matching_pattern
      command << "--date=#{date_format}" if date_format
      command << '--ancestry-path' if ancestry_path
      command << '-n' << commit_count.to_s
      command << git_log_merge_commit_filtering_option(merge_commit_filtering)
      command << app_path if app_path
      git_log_output(command)
    end

    # @return [String, nil] nil if the command fails, after printing why
    def self.git_log_output(command)
      # "*command" syntax expands "command" array into variable arguments, which
      # will then be individually shell-escaped by Actions.sh.
      Actions.sh(*command.compact, log: false, error_callback: ->(output) { raise output }).chomp
    rescue => err
      UI.important("Could not read the Git log: #{err.message.strip}")
      nil
    end
    private_class_method :git_log_output

    def self.last_git_tag_hash(tag_match_pattern = nil)
      tag_pattern_param = tag_match_pattern ? "=#{tag_match_pattern}" : ''
      Actions.sh('git', 'rev-list', "--tags#{tag_pattern_param}", '--max-count=1').chomp
    rescue
      nil
    end

    def self.last_git_tag_name(match_lightweight = true, tag_match_pattern = nil)
      hash = last_git_tag_hash(tag_match_pattern)
      # If hash is nil (command fails), "git describe" command below will still
      # run and provide some output, although it's definitely not going to be
      # anything reasonably expected. Bail out early.
      return unless hash

      command = %w(git describe)
      command << '--tags' if match_lightweight
      command << hash
      command << '--match' if tag_match_pattern
      command << tag_match_pattern if tag_match_pattern
      Actions.sh(*command.compact, log: false).chomp
    rescue
      nil
    end

    def self.last_git_commit_dict
      return nil if last_git_commit_formatted_with('%an').nil?

      {
          author: last_git_commit_formatted_with('%an'),
          author_email: last_git_commit_formatted_with('%ae'),
          message: last_git_commit_formatted_with('%B'),
          commit_hash: last_git_commit_formatted_with('%H'),
          abbreviated_commit_hash: last_git_commit_formatted_with('%h')
      }
    end

    # Gets the last git commit information formatted into a String by the provided
    # pretty format String. See the git-log documentation for valid format placeholders
    def self.last_git_commit_formatted_with(pretty_format, date_format = nil)
      command = %w(git log -1)
      command << "--pretty=#{pretty_format}"
      command << "--date=#{date_format}" if date_format
      Actions.sh(*command.compact, log: false).chomp
    rescue
      nil
    end

    # @deprecated Use <tt>git_author_email</tt> instead
    # Get the author email of the last git commit
    # <b>DEPRECATED:</b> Use <tt>git_author_email</tt> instead.
    def self.git_author
      UI.deprecated('`git_author` is deprecated. Please use `git_author_email` instead.')
      git_author_email
    end

    # Get the author email of the last git commit
    def self.git_author_email
      s = last_git_commit_formatted_with('%ae')
      return s if s.to_s.length > 0
      return nil
    end

    # Returns the unwrapped subject and body of the last commit
    # <b>DEPRECATED:</b> Use <tt>last_git_commit_message</tt> instead.
    def self.last_git_commit
      UI.important('`last_git_commit` is deprecated. Please use `last_git_commit_message` instead.')
      last_git_commit_message
    end

    # Returns the unwrapped subject and body of the last commit
    def self.last_git_commit_message
      s = (last_git_commit_formatted_with('%B') || "").strip
      return s if s.to_s.length > 0
      nil
    end

    # Get the hash of the last commit
    def self.last_git_commit_hash(short)
      format_specifier = short ? '%h' : '%H'
      string = last_git_commit_formatted_with(format_specifier).to_s
      return string unless string.empty?
      return nil
    end

    # Returns the current git branch, or "HEAD" if it's not checked out to any branch
    # Can be replaced using the environment variable `GIT_BRANCH`
    # unless `FL_GIT_BRANCH_DONT_USE_ENV_VARS` is `true`
    def self.git_branch
      return self.git_branch_name_using_HEAD if FastlaneCore::Env.truthy?('FL_GIT_BRANCH_DONT_USE_ENV_VARS')

      env_name = SharedValues::GIT_BRANCH_ENV_VARS.find { |env_var| FastlaneCore::Env.truthy?(env_var) }
      ENV.fetch(env_name.to_s) do
        self.git_branch_name_using_HEAD
      end
    end

    # Returns the checked out git branch name or "HEAD" if you're in detached HEAD state
    def self.git_branch_name_using_HEAD
      # Rescues if not a git repo or no commits in a git repo
      Actions.sh("git rev-parse --abbrev-ref HEAD", log: false).chomp
    rescue => err
      UI.verbose("Error getting git branch: #{err.message}")
      nil
    end

    # Returns the default git remote branch name
    def self.git_remote_branch_name(remote_name)
      git_output = lambda do |*command|
        FastlaneCore::CommandExecutor.run(*command, print_command: false, separate_stderr: true, error: proc { nil })
      end

      unless remote_name
        current_branch = git_output.call("git", "branch", "--show-current").to_s.chomp
        remote_name = git_output.call("git", "config", "branch.#{current_branch}.remote").to_s.chomp unless current_branch.empty?
        remote_name = nil if remote_name.to_s.empty? || remote_name == "."
        if remote_name.nil?
          remotes = git_output.call("git", "remote").to_s.split("\n")
          remote_name = "origin" if remotes.include?("origin")
          remote_name = remotes.first if remote_name.nil? && remotes.length == 1
        end
      end

      unless remote_name
        UI.verbose("Could not determine which git remote to use. Pass remote_name to git_remote_branch.")
        return nil
      end

      output = FastlaneCore::CommandExecutor.run("git", "ls-remote", "--symref", remote_name, "HEAD", print_command: false, separate_stderr: true)
      output[%r{^ref: refs/heads/(.+)\tHEAD$}, 1]
    rescue => err
      UI.verbose("Error getting git default remote branch: #{err.message}")
      nil
    end

    private_class_method
    def self.git_log_merge_commit_filtering_option(merge_commit_filtering)
      case merge_commit_filtering
      when :exclude_merges
        "--no-merges"
      when :only_include_merges
        "--merges"
      when :include_merges
        nil
      end
    end
  end
end

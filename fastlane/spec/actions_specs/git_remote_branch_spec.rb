describe Fastlane do
  describe Fastlane::FastFile do
    def run_git(*command)
      FastlaneCore::CommandExecutor.run(*command, print_command: false, separate_stderr: true)
    end

    def create_bare_remote(path, branch)
      seed = "#{path}-seed"
      run_git("git", "-c", "init.defaultBranch=#{branch}", "init", seed)
      File.write(File.join(seed, "test_file"), "test")
      run_git("git", "-C", seed, "add", "test_file")
      run_git("git", "-C", seed, "-c", "user.name=fastlane", "-c", "user.email=fastlane@example.com", "commit", "--message", "initial")
      run_git("git", "-c", "init.defaultBranch=#{branch}", "init", "--bare", path)
      run_git("git", "-C", seed, "remote", "add", "origin", path)
      run_git("git", "-C", seed, "push", "origin", branch)
    end

    def create_working_repository(path, remotes)
      run_git("git", "-c", "init.defaultBranch=main", "init", path)
      File.write(File.join(path, "test_file"), "test")
      run_git("git", "-C", path, "add", "test_file")
      run_git("git", "-C", path, "-c", "user.name=fastlane", "-c", "user.email=fastlane@example.com", "commit", "--message", "initial")
      remotes.each do |name, remote_path|
        run_git("git", "-C", path, "remote", "add", name, remote_path)
      end
    end

    def within_repository(remote_branches)
      Dir.mktmpdir("fl_spec_git_remote_branch") do |directory|
        remotes = remote_branches.each_with_object({}) do |(name, branch), result|
          remote_path = File.join(directory, name)
          create_bare_remote(remote_path, branch)
          result[name] = remote_path
        end
        repository = File.join(directory, "work")
        create_working_repository(repository, remotes)
        Dir.chdir(repository) { yield }
      end
    end

    def run_git_remote_branch(remote_name = nil)
      arguments = remote_name ? "(remote_name: '#{remote_name}')" : ""
      FastlaneSpec::Env.with_env_values("FASTLANE_LANE_NAME" => nil) do
        Fastlane::FastFile.new.parse("lane :test do
            git_remote_branch#{arguments}
          end").runner.execute(:test)
      end
    end

    describe "Git Remote Branch Action" do
      it "uses the given remote name" do
        within_repository("fork" => "fork-default", "origin" => "origin-default", "upstream" => "upstream-default") do
          expect(run_git_remote_branch("upstream")).to eq("upstream-default")
        end
      end

      it "uses the upstream remote of the current branch" do
        within_repository("fork" => "fork-default", "origin" => "origin-default", "upstream" => "upstream-default") do
          run_git("git", "fetch", "upstream")
          run_git("git", "branch", "--set-upstream-to=upstream/upstream-default")

          expect(run_git_remote_branch).to eq("upstream-default")
        end
      end

      it "uses origin on a detached HEAD" do
        within_repository("fork" => "fork-default", "origin" => "origin-default") do
          run_git("git", "checkout", "--detach", "HEAD")

          expect(run_git_remote_branch).to eq("origin-default")
        end
      end

      it "uses the only remote on a detached HEAD" do
        within_repository("upstream" => "upstream-default") do
          run_git("git", "checkout", "--detach", "HEAD")

          expect(run_git_remote_branch).to eq("upstream-default")
        end
      end

      it "skips a local branch upstream" do
        within_repository("origin" => "origin-default") do
          run_git("git", "branch", "local-upstream")
          run_git("git", "branch", "--set-upstream-to=local-upstream")

          expect(run_git_remote_branch).to eq("origin-default")
        end
      end

      it "returns nil and asks for remote_name when there is no upstream remote or origin" do
        within_repository("fork" => "fork-default", "upstream" => "upstream-default") do
          expect(UI).to receive(:verbose).with(/remote_name/)

          expect(run_git_remote_branch).to be_nil
        end
      end

      it "returns the branch under a non-English locale" do
        within_repository("origin" => "origin-default") do
          FastlaneSpec::Env.with_env_values("LC_ALL" => "de_DE.UTF-8", "LANG" => "de_DE.UTF-8", "LANGUAGE" => "de") do
            expect(run_git_remote_branch).to eq("origin-default")
          end
        end
      end
    end
  end
end

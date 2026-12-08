describe "shell completion", unless: FastlaneCore::Helper.windows? do
  let(:completions) { File.expand_path("../lib/assets/completions", __dir__) }

  def complete(shell, word, dir)
    command = case shell
              when "/bin/bash"
                "source #{File.join(completions, 'completion.bash').shellescape}; COMP_WORDS=(fastlane #{word}); COMP_CWORD=1; _fastlane_complete; printf '%s\\n' \"${COMPREPLY[@]}\""
              when "/bin/zsh"
                "source #{File.join(completions, 'completion.zsh').shellescape}; _fastlane_complete #{word}; printf '%s\\n' \"${reply[@]}\""
              end
    output, status = Open3.capture2e(shell, "-c", command, chdir: dir)
    expect(status).to be_success, output
    output.split("\n")
  end

  def with_project
    Dir.mktmpdir do |dir|
      FileUtils.mkdir(File.join(dir, "fastlane"))
      File.write(File.join(dir, "fastlane", "Fastfile"), "import(\"../FastfileGlobal\")\n\nlane :beta do\nend\n\nlane :build do\nend\n")
      File.write(File.join(dir, "FastfileGlobal"), "lane :bump do\nend\n\nlane :release do\nend\n")
      yield(dir)
    end
  end

  it "completes lane names with the system bash" do
    with_project do |dir|
      expect(complete("/bin/bash", "b", dir)).to eq(["beta", "build", "bump"])
    end
  end

  ["/bin/bash", "/bin/zsh"].each do |shell|
    it "completes the lanes of imported Fastfiles with #{shell}", if: File.executable?(shell) do
      with_project do |dir|
        expect(complete(shell, "", dir)).to match_array(["beta", "build", "bump", "release", "update_fastlane"])
      end
    end
  end
end

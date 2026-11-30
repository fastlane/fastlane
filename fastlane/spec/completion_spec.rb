describe "bash completion", unless: FastlaneCore::Helper.windows? do
  let(:script) { File.expand_path("../lib/assets/completions/completion.bash", __dir__) }

  it "completes lane names with the system bash" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "Fastfile"), "lane :beta do\nend\n\nlane :build do\nend\n\nlane :release do\nend\n")
      command = "source #{script.shellescape}; COMP_WORDS=(fastlane b); COMP_CWORD=1; _fastlane_complete; printf '%s\\n' \"${COMPREPLY[@]}\""

      output, status = Open3.capture2e("/bin/bash", "-c", command, chdir: dir)

      expect(status).to be_success, output
      expect(output.split("\n")).to eq(["beta", "build"])
    end
  end
end

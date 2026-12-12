describe Fastlane do
  describe Fastlane::FastFile do
    describe "Sonar Integration" do
      # Not a fixed path under /tmp: parallel rspec processes share it. See fastlane#30184.
      let(:test_path) { Dir.mktmpdir("fl_spec_sonar") }
      let(:sonar_project_path) { "sonar-project.properties" }

      before do
        # Set up example sonar-project.properties file
        File.write(File.join(test_path, sonar_project_path), '')
      end

      after(:each) do
        FileUtils.remove_entry(test_path)
      end

      it "Should not print sonar command" do
        allow(FastlaneCore::FastlaneFolder).to receive(:path).and_return(nil)
        expected_command = "cd #{File.expand_path('.').shellescape} && sonar-scanner -Dsonar.token=asdf"
        expect(Fastlane::Actions::SonarAction).to receive(:verify_sonar_scanner_binary).and_return(true)
        expect(Fastlane::Actions).to receive(:sh_control_output).with(expected_command, print_command: false, print_command_output: true).and_call_original
        Fastlane::FastFile.new.parse("lane :sonar_test do
          sonar(sonar_token: 'asdf')
        end").runner.execute(:sonar_test)
      end

      it "works with all parameters" do
        expect(Fastlane::Actions::SonarAction).to receive(:verify_sonar_scanner_binary).and_return(true)
        allow(FastlaneCore::FastlaneFolder).to receive(:path).and_return(nil)

        result = Fastlane::FastFile.new.parse("lane :test do
          sonar({
            project_configuration_path: '#{test_path}/#{sonar_project_path}',
            project_key: 'project-key',
            project_name: 'project-name',
            project_version: '1.0.0',
            sources_path: '/Sources',
            exclusions: '/Sources/Excluded',
            project_language: 'ruby',
            source_encoding: 'utf-8',
            sonar_token: 'sonar-token',
            sonar_url: 'http://www.sonarqube.com',
            sonar_organization: 'org-key',
            branch_name: 'branch-name',
            pull_request_branch: 'pull-request-branch-name',
            pull_request_base: 'pull-request-base',
            pull_request_key: 'pull-request-key'
          })
        end").runner.execute(:test)

        expected = "cd #{File.expand_path('.').shellescape} && sonar-scanner
                    -Dproject.settings=#{"#{test_path}/#{sonar_project_path}".shellescape}
                    -Dsonar.projectKey=project-key
                    -Dsonar.projectName=project-name
                    -Dsonar.projectVersion=1.0.0
                    -Dsonar.sources=/Sources
                    -Dsonar.exclusions=/Sources/Excluded
                    -Dsonar.language=ruby
                    -Dsonar.sourceEncoding=utf-8
                    -Dsonar.token=sonar-token
                    -Dsonar.host.url=http://www.sonarqube.com
                    -Dsonar.organization=org-key
                    -Dsonar.branch.name=branch-name
                    -Dsonar.pullrequest.branch=pull-request-branch-name
                    -Dsonar.pullrequest.base=pull-request-base
                    -Dsonar.pullrequest.key=pull-request-key".gsub(/\s+/, ' ')
        expect(result).to eq(expected)
      end

      it "escapes the property values" do
        expect(Fastlane::Actions::SonarAction).to receive(:verify_sonar_scanner_binary).and_return(true)
        allow(FastlaneCore::FastlaneFolder).to receive(:path).and_return(nil)

        result = Fastlane::FastFile.new.parse("lane :test do
          sonar(project_name: 'iOS - AwesomeApp', exclusions: '**/*Tests.swift', branch_name: 'feature/price-$5-fix', pull_request_branch: 'release/2.0 (beta)')
        end").runner.execute(:test)

        expected = "cd #{File.expand_path('.').shellescape} && sonar-scanner " \
                   "-Dsonar.projectName=#{'iOS - AwesomeApp'.shellescape} " \
                   "-Dsonar.exclusions=#{'**/*Tests.swift'.shellescape} " \
                   "-Dsonar.branch.name=#{'feature/price-$5-fix'.shellescape} " \
                   "-Dsonar.pullrequest.branch=#{'release/2.0 (beta)'.shellescape}"
        expect(result).to eq(expected)
      end

      unless FastlaneCore::Helper.windows?
        it "passes the property values to the shell unchanged" do
          expect(Fastlane::Actions::SonarAction).to receive(:verify_sonar_scanner_binary).and_return(true)
          allow(FastlaneCore::FastlaneFolder).to receive(:path).and_return(nil)

          result = Fastlane::FastFile.new.parse("lane :test do
            sonar(project_name: 'iOS - AwesomeApp', exclusions: '**/*Tests.swift', sonar_token: 'token-$ecret', branch_name: 'feature/price-$5-fix', pull_request_branch: 'release/2.0 (beta)', pull_request_base: 'main', pull_request_key: '518')
          end").runner.execute(:test)

          arguments = result.split(" && sonar-scanner ", 2).last
          expected = [
            "-Dsonar.projectName=iOS - AwesomeApp",
            "-Dsonar.exclusions=**/*Tests.swift",
            "-Dsonar.token=token-$ecret",
            "-Dsonar.branch.name=feature/price-$5-fix",
            "-Dsonar.pullrequest.branch=release/2.0 (beta)",
            "-Dsonar.pullrequest.base=main",
            "-Dsonar.pullrequest.key=518"
          ]
          expect(`printf '%s\\n' #{arguments}`.lines.map(&:chomp)).to eq(expected)
        end
      end
    end
  end

  it "passes sources_path under the home directory as one argument" do
    allow(Fastlane::Actions::SonarAction).to receive(:verify_sonar_scanner_binary)
    command = Fastlane::Actions::SonarAction.run(sources_path: "~/My Sources")

    expect(Shellwords.split(command)).to include("-Dsonar.sources=#{File.join(Dir.home, 'My Sources')}")
  end

  it "expands each source path in the comma-separated property" do
    allow(Fastlane::Actions::SonarAction).to receive(:verify_sonar_scanner_binary)
    command = Fastlane::Actions::SonarAction.run(sources_path: "Sources,~/My Tests,~/Extras")
    sources = ["Sources", File.join(Dir.home, "My Tests"), File.join(Dir.home, "Extras")]

    expect(Shellwords.split(command)).to include("-Dsonar.sources=#{sources.join(',')}")
  end
end

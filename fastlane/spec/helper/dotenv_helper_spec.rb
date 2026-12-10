require 'dotenv'

describe Fastlane::Helper::DotenvHelper do
  describe "#load_dot_env" do
    it "does not load dotenvs when there is no directory" do
      expect(subject.class).to receive(:find_dotenv_directory).and_return(nil)
      expect(subject.class).to_not(receive(:load_dot_envs_from))
      subject.class.load_dot_env(nil)
    end

    it "loads dotenvs when there is a directory" do
      expect(subject.class).to receive(:find_dotenv_directory).and_return("./some/path")
      expect(subject.class).to receive(:load_dot_envs_from).with("one", "./some/path")
      subject.class.load_dot_env("one")
    end
  end

  describe "#find_dotenv_directory" do
    it "discovers in fastlane directory" do
      expect(FastlaneCore::FastlaneFolder).to receive(:path).and_return("./fastlane/spec/fixtures/dotenvs/withFastfiles/fastlaneonly/fastlane").at_least(:once)
      expect(subject.class.find_dotenv_directory).to eq("./fastlane/spec/fixtures/dotenvs/withFastfiles/fastlaneonly/fastlane")
    end

    it "discovers in the parent directory" do
      expect(FastlaneCore::FastlaneFolder).to receive(:path).and_return("./fastlane/spec/fixtures/dotenvs/withFastfiles/parentonly/fastlane").at_least(:once)
      expect(subject.class.find_dotenv_directory).to eq("./fastlane/spec/fixtures/dotenvs/withFastfiles/parentonly/fastlane/..")
    end

    it "prioritises fastlane directory" do
      expect(FastlaneCore::FastlaneFolder).to receive(:path).and_return("./fastlane/spec/fixtures/dotenvs/withFastfiles/parentandfastlane/fastlane").at_least(:once)
      expect(subject.class.find_dotenv_directory).to eq("./fastlane/spec/fixtures/dotenvs/withFastfiles/parentandfastlane/fastlane")
    end

    it "returns nil when no .env files exist" do
      expect(FastlaneCore::FastlaneFolder).to receive(:path).and_return("./fastlane/spec/fixtures/fastfiles").at_least(:once)
      expect(subject.class.find_dotenv_directory).to eq(nil)
    end
  end

  describe "#load_dot_envs_from" do
    it "loads the .env and .env.default files" do
      expect(Dotenv).to receive(:load).with('/base/path/.env', '/base/path/.env.default')
      expect(Dotenv).not_to(receive(:overload))
      subject.class.load_dot_envs_from(nil, '/base/path')
    end

    it "overloads additional files with param" do
      expect(Dotenv).to receive(:load).with('/base/path/.env', '/base/path/.env.default')
      expect(Dotenv).to receive(:overload).with('/base/path/.env.one')
      expect(Dotenv).to receive(:overload).with('/base/path/.env.two')
      subject.class.load_dot_envs_from('one,two', '/base/path')
    end

    describe "\\n in a double-quoted value" do
      around do |example|
        Dir.mktmpdir do |dir|
          File.write(File.join(dir, ".env"), %(DOTENV_HELPER_SPEC_DEFAULT="a\\nb"\n))
          File.write(File.join(dir, ".env.one"), %(DOTENV_HELPER_SPEC_ONE="a\\nb"\n))
          @dir = dir
          example.run
        ensure
          %w(DOTENV_HELPER_SPEC_DEFAULT DOTENV_HELPER_SPEC_ONE DOTENV_LINEBREAK_MODE).each { |key| ENV.delete(key) }
        end
      end

      it "becomes a line break, as with dotenv 2, and the mode is not left in ENV" do
        subject.class.load_dot_envs_from('one', @dir)

        expect(ENV.values_at("DOTENV_HELPER_SPEC_DEFAULT", "DOTENV_HELPER_SPEC_ONE")).to eq(["a\nb", "a\nb"])
        expect(ENV.key?("DOTENV_LINEBREAK_MODE")).to be(false)
      end

      it "follows the DOTENV_LINEBREAK_MODE the user set" do
        ENV["DOTENV_LINEBREAK_MODE"] = "strict"
        subject.class.load_dot_envs_from('one', @dir)

        expect(ENV["DOTENV_HELPER_SPEC_ONE"]).to eq(Gem.loaded_specs["dotenv"].version >= Gem::Version.new("3") ? "a\\nb" : "a\nb")
        expect(ENV["DOTENV_LINEBREAK_MODE"]).to eq("strict")
      end
    end
  end
end

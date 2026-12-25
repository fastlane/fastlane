describe Fastlane do
  describe Fastlane::FastFile do
    describe "CLOC Integration" do
      it "does run cloc using only default options" do
        result = Fastlane::FastFile.new.parse("lane :test do
            cloc
          end").runner.execute(:test)

        expect(result).to eq("/usr/local/bin/cloc  --by-file --xml  --out=build/cloc.xml")
      end

      it 'does set the exclude directories' do
        result = Fastlane::FastFile.new.parse("lane :test do
            cloc(exclude_dir: 'test1,test2,build')
          end").runner.execute(:test)

        expect(result).to eq("/usr/local/bin/cloc --exclude-dir=test1,test2,build --by-file --xml  --out=build/cloc.xml")
      end

      it 'does set the output directory' do
        result = Fastlane::FastFile.new.parse("lane :test do
            cloc(output_directory: '/tmp')
          end").runner.execute(:test)

        expect(result).to eq("/usr/local/bin/cloc  --by-file --xml  --out=/tmp/cloc.xml")
      end

      it 'does set the source directory' do
        result = Fastlane::FastFile.new.parse("lane :test do
            cloc(source_directory: 'MyCoolApp')
          end").runner.execute(:test)

        expect(result).to eq("/usr/local/bin/cloc  --by-file --xml  --out=build/cloc.xml MyCoolApp")
      end

      it 'does switch to plain text when xml is toggled off' do
        result = Fastlane::FastFile.new.parse("lane :test do
            cloc(xml: false)
          end").runner.execute(:test)

        expect(result).to eq("/usr/local/bin/cloc  --by-file  --out=build/cloc.txt")
      end
    end
  end

  it "keeps each source directory and the report path together" do
    command = Fastlane::FastFile.new.parse("lane :test do
      cloc(source_directory: ['My App', '~/My Tests'], output_directory: 'My Reports')
    end").runner.execute(:test)

    expect(Shellwords.split(command).last(3)).to eq(["--out=My Reports/cloc.xml", "My App", File.join(Dir.home, "My Tests")])
  end

  it "warns and still passes space-separated directories separately" do
    expect(FastlaneCore::UI).to receive(:deprecated).with(/source_directory/)
    command = Fastlane::FastFile.new.parse("lane :test do
      cloc(source_directory: 'Sources Tests')
    end").runner.execute(:test)

    expect(Shellwords.split(command).last(2)).to eq(%w(Sources Tests))
  end

  it "keeps excluded directory names literal" do
    command = Fastlane::FastFile.new.parse("lane :test do
      cloc(exclude_dir: '~/Build')
    end").runner.execute(:test)

    expect(Shellwords.split(command)).to include("--exclude-dir=~/Build")
  end

  it "explains how to pass an apostrophe in a literal source directory" do
    expect do
      Fastlane::Actions::ClocAction.run(binary_path: "cloc", output_directory: "out", source_directory: "Bob's Code")
    end.to raise_error(FastlaneCore::Interface::FastlaneError, /source_directory.*array/)
  end
end

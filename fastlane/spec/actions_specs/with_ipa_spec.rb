require 'zip'
require 'fastlane_core/core_ext/cfpropertylist'

describe Fastlane do
  describe Fastlane::FastFile do
    describe "with_ipa" do
      let(:dir) { Dir.mktmpdir }
      let(:ipa) { File.join(dir, "App.ipa") }

      after { FileUtils.rm_rf(dir) }

      def binary_plist(hash)
        hash.to_binary_plist
      end

      def read_plist(data)
        CFPropertyList.native_types(CFPropertyList::List.new(data: data).value)
      end

      # Payload/App.app with a binary Info.plist, an executable, a symbolic link inside the app and a widget extension
      def build_ipa(link_target: "Resources/data.txt")
        source = File.join(dir, "source")
        app = File.join(source, "Payload", "App.app")
        FileUtils.mkdir_p(File.join(app, "PlugIns", "Widget.appex"))
        FileUtils.mkdir_p(File.join(app, "Resources"))
        FileUtils.mkdir_p(File.join(source, "SwiftSupport", "iphoneos"))
        File.binwrite(File.join(app, "Info.plist"), binary_plist("CFBundleIdentifier" => "com.example.app", "CFBundleURLTypes" => [{ "CFBundleURLSchemes" => ["keep", "drop"] }]))
        File.binwrite(File.join(app, "PlugIns", "Widget.appex", "Info.plist"), binary_plist("CFBundleIdentifier" => "com.example.app.widget"))
        File.write(File.join(app, "App"), "binary")
        FileUtils.chmod(0o755, File.join(app, "App"))
        File.write(File.join(app, "Resources", "data.txt"), "data")
        File.symlink(link_target, File.join(app, "Link"))
        File.write(File.join(source, "SwiftSupport", "iphoneos", "libswiftCore.dylib"), "swift")
        expect(system("zip", "-qry", ipa, "Payload", "SwiftSupport", chdir: source)).to be(true)
      end

      def entries(path)
        Zip::File.open(path) { |zip| zip.entries.map { |e| [e.name, e.ftype, e.crc, e.compressed_size, e.time.to_i, e.unix_perms] } }
      end

      def read_entry(path, name)
        Zip::File.open(path) { |zip| zip.read(name) }
      end

      def run_lane(body)
        Fastlane::FastFile.new.parse("lane :test do\n#{body}\nend").runner.execute(:test)
      end

      it "writes the block's changes, and copies the other entries as they are" do
        build_ipa
        before = entries(ipa)

        result = run_lane(<<~LANE)
          with_ipa(path: '#{ipa}') do |unpacked|
            update_plist(plist_path: unpacked.app_path("Info.plist"), block: proc do |plist|
              plist["CFBundleURLTypes"].each { |type| type["CFBundleURLSchemes"].delete("drop") }
              plist["ITSAppUsesNonExemptEncryption"] = false
            end)
            "done"
          end
        LANE

        expect(result).to eq("done")
        info = read_entry(ipa, "Payload/App.app/Info.plist")
        expect(info).to start_with("bplist00")
        expect(read_plist(info)).to eq("CFBundleIdentifier" => "com.example.app", "CFBundleURLTypes" => [{ "CFBundleURLSchemes" => ["keep"] }], "ITSAppUsesNonExemptEncryption" => false)
        after = entries(ipa)
        expect(after.map(&:first)).to eq(before.map(&:first))
        expect(after.reject { |e| e.first == "Payload/App.app/Info.plist" }).to eq(before.reject { |e| e.first == "Payload/App.app/Info.plist" })
        expect(after.find { |e| e.first == "Payload/App.app/Link" }[1]).to eq(:symlink)
        expect(read_entry(ipa, "Payload/App.app/Link")).to eq("Resources/data.txt")
      end

      it "drops deleted files, adds new ones, and reaches files outside the app" do
        build_ipa

        run_lane(<<~LANE)
          with_ipa(path: '#{ipa}') do |unpacked|
            File.delete(unpacked.app_path("Resources/data.txt"))
            File.write(unpacked.app_path("GoogleService-Info.plist"), "<plist version=\\"1.0\\"><dict/></plist>")
            FileUtils.mkdir_p(File.join(unpacked.path, "Symbols"))
            File.write(File.join(unpacked.path, "Symbols", "App.symbols"), "symbols")
          end
        LANE

        names = entries(ipa).map(&:first)
        expect(names).not_to include("Payload/App.app/Resources/data.txt")
        expect(names.last(3)).to eq(["Payload/App.app/GoogleService-Info.plist", "Symbols/", "Symbols/App.symbols"])
      end

      it "keeps the ipa's file mode when it replaces it" do
        build_ipa
        File.chmod(0o640, ipa)

        run_lane("with_ipa(path: '#{ipa}') { |unpacked| File.write(unpacked.app_path('Resources/data.txt'), 'changed') }")

        expect(File.stat(ipa).mode & 0o7777).to eq(0o640)
      end

      it "writes to output_path and leaves the ipa unchanged" do
        build_ipa
        original = File.binread(ipa)
        output = File.join(dir, "Changed.ipa")

        run_lane(<<~LANE)
          with_ipa(path: '#{ipa}', output_path: '#{output}') do |unpacked|
            File.write(unpacked.app_path("Resources/data.txt"), "changed")
          end
        LANE

        expect(File.binread(ipa)).to eq(original)
        expect(read_entry(output, "Payload/App.app/Resources/data.txt")).to eq("changed")
        expect(entries(output).find { |e| e.first == "Payload/App.app/App" }.last).to eq(0o755)
      end

      it "leaves the ipa unchanged, and no temporary file next to it, when the block fails" do
        build_ipa
        original = File.binread(ipa)

        expect do
          run_lane(<<~LANE)
            with_ipa(path: '#{ipa}') do |unpacked|
              File.write(unpacked.app_path("Resources/data.txt"), "changed")
              UI.user_error!("stop")
            end
          LANE
        end.to raise_error(FastlaneCore::Interface::FastlaneError, "stop")

        expect(File.binread(ipa)).to eq(original)
        expect(Dir.children(dir).sort).to eq(["App.ipa", "source"])
      end

      it "finds the app when Payload/ is in a folder, ignoring macOS metadata" do
        Zip::OutputStream.open(ipa) do |zip|
          zip.put_next_entry("__MACOSX/Folder/Payload/App.app/._Info.plist")
          zip.write("metadata")
          zip.put_next_entry("Folder/Payload/App.app/Info.plist")
          zip.write(binary_plist("CFBundleIdentifier" => "com.example.app"))
        end

        run_lane(<<~LANE)
          with_ipa(path: '#{ipa}') do |unpacked|
            update_plist(plist_path: unpacked.app_path("Info.plist"), block: proc { |plist| plist["Key"] = "value" })
          end
        LANE

        expect(read_plist(read_entry(ipa, "Folder/Payload/App.app/Info.plist"))).to eq("CFBundleIdentifier" => "com.example.app", "Key" => "value")
      end

      it "needs a block" do
        build_ipa

        expect { run_lane("with_ipa(path: '#{ipa}')") }.to raise_error(FastlaneCore::Interface::FastlaneError, /needs a block/)
      end

      it "refuses a symbolic link that points outside the ipa" do
        build_ipa(link_target: "../../../outside")

        expect { run_lane("with_ipa(path: '#{ipa}') { |unpacked| }") }.to raise_error(FastlaneCore::Interface::FastlaneError, %r{'Payload/App.app/Link' is a symbolic link to '../../../outside', outside the IPA})
      end

      it "refuses an entry whose path leaves the ipa" do
        Zip::OutputStream.open(ipa) do |zip|
          zip.put_next_entry("Payload/App.app/Info.plist")
          zip.write(binary_plist("CFBundleIdentifier" => "com.example.app"))
          zip.put_next_entry("Payload/../../evil")
          zip.write("evil")
        end

        expect { run_lane("with_ipa(path: '#{ipa}') { |unpacked| }") }.to raise_error(FastlaneCore::Interface::FastlaneError, %r{Unsafe path in the IPA: 'Payload/../../evil'})
        expect(File).not_to exist(File.join(dir, "..", "evil"))
      end
    end
  end
end

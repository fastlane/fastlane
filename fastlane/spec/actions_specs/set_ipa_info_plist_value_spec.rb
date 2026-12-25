require 'tmpdir'
require 'zip'
require 'fastlane_core/core_ext/cfpropertylist'

describe Fastlane do
  describe Fastlane::FastFile do
    describe "set_ipa_info_plist_value" do
      let(:fixture_path) { File.expand_path("../../../fastlane_core/spec/fixtures/ipas/very-capable-app.ipa", __dir__) }
      let(:ipa_dir) { Dir.mktmpdir("fl_spec_set_ipa_info_plist") }
      let(:ipa_path) { File.join(ipa_dir, "Sample.ipa") }

      before(:each) do
        FileUtils.cp(fixture_path, ipa_path)
      end

      after(:each) do
        FileUtils.remove_entry(ipa_dir) if File.directory?(ipa_dir)
      end

      def run_lane(code)
        FastlaneSpec::Env.with_env_values("FASTLANE_LANE_NAME" => nil, "FASTLANE_PLATFORM_NAME" => nil) do
          Fastlane::FastFile.new.parse("lane :test do
            #{code}
          end").runner.execute(:test)
        end
      end

      def info_plist_data(path)
        Zip::File.open(path) do |zipfile|
          entry = zipfile.glob('**/Payload/*.app/Info.plist').first
          zipfile.read(entry)
        end
      end

      def read_info_plist(path)
        CFPropertyList.native_types(CFPropertyList::List.new(data: info_plist_data(path)).value)
      end

      def archive_entry_metadata(path)
        Zip::File.open(path) do |zipfile|
          zipfile.entries.map do |entry|
            [entry.name, entry.crc, entry.size, entry.compressed_size, entry.compression_method, entry.unix_perms, entry.time]
          end
        end
      end

      it "writes a string value that get_ipa_info_plist_value can read back" do
        original_plist = read_info_plist(ipa_path)
        result = run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CFBundleDisplayName', value: 'New Display Name')")

        expect(result).to eq("New Display Name")
        expected_plist = original_plist.merge("CFBundleDisplayName" => "New Display Name")
        expect(read_info_plist(ipa_path)).to eq(expected_plist)
        expect(info_plist_data(ipa_path).byteslice(0, 8)).to eq("bplist00")

        readback = run_lane("get_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CFBundleDisplayName')")
        expect(readback).to eq("New Display Name")
      end

      it "updates an existing subkey without removing sibling values" do
        run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CustomDictionary', subkey: 'Enabled', value: true)")
        run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CustomDictionary', subkey: 'Title', value: 'Nested')")

        expect(read_info_plist(ipa_path)["CustomDictionary"]).to eq({ "Enabled" => true, "Title" => "Nested" })
      end

      it "creates a dictionary when setting a subkey for a missing key" do
        run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CustomDictionary', subkey: 'Enabled', value: true)")

        expect(read_info_plist(ipa_path)["CustomDictionary"]).to eq({ "Enabled" => true })
      end

      it "raises an error when setting a subkey on a non-dictionary value" do
        allow(FastlaneCore::UI).to receive(:user_error!).and_call_original

        expect do
          run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CFBundleName', subkey: 'Nested', value: 'Value')")
        end.to raise_error(/Unable to set value to plist file in ipa/)
        expect(FastlaneCore::UI).to have_received(:user_error!).with("'CFBundleName' is not a dictionary, cannot set 'Nested' in it")
        expect(read_info_plist(ipa_path)["CFBundleName"]).to eq("very-capable-app")
      end

      it "updates the target file when the IPA path is a symlink" do
        skip("File.symlink requires additional privileges on Windows") if FastlaneCore::Helper.windows?

        target_path = File.join(ipa_dir, "Target.ipa")
        FileUtils.mv(ipa_path, target_path)
        File.symlink(target_path, ipa_path)

        run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CFBundleDisplayName', value: 'Linked Name')")

        expect(File.symlink?(ipa_path)).to eq(true)
        expect(read_info_plist(target_path)["CFBundleDisplayName"]).to eq("Linked Name")
      end

      it "writes native array, numeric, and boolean values" do
        run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CustomArray', value: ['one', 2, true])")
        run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CustomNumber', value: 42)")
        run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CustomBoolean', value: false)")

        plist = read_info_plist(ipa_path)
        expect(plist["CustomArray"]).to eq(["one", 2, true])
        expect(plist["CustomNumber"]).to eq(42)
        expect(plist["CustomBoolean"]).to eq(false)
      end

      it "preserves the archive entry order and unmodified entries" do
        original_metadata = archive_entry_metadata(ipa_path)

        run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CFBundleDisplayName', value: 'New Display Name')")

        updated_metadata = archive_entry_metadata(ipa_path)
        info_plist_entry_name = 'Payload/very-capable-app.app/Info.plist'
        expect(updated_metadata.map(&:first)).to eq(original_metadata.map(&:first))
        expect(updated_metadata.reject { |entry| entry.first == info_plist_entry_name }).to eq(original_metadata.reject { |entry| entry.first == info_plist_entry_name })
      end

      it "uses the IPA output path from lane context when ipa is omitted" do
        Fastlane::Actions.lane_context[Fastlane::Actions::SharedValues::IPA_OUTPUT_PATH] = ipa_path

        result = run_lane("set_ipa_info_plist_value(key: 'CFBundleDisplayName', value: 'Context Name')")

        expect(result).to eq("Context Name")
        expect(read_info_plist(ipa_path)["CFBundleDisplayName"]).to eq("Context Name")
      end

      it "raises an error when the IPA does not exist" do
        missing_path = File.join(ipa_dir, "missing.ipa")

        expect do
          run_lane("set_ipa_info_plist_value(ipa: #{missing_path.inspect}, key: 'CFBundleDisplayName', value: 'New Display Name')")
        end.to raise_error(/Couldn't find ipa file at path/)
      end

      it "raises an error and leaves the archive unchanged when it contains no app Info.plist" do
        no_app_fixture = File.expand_path("../../../fastlane_core/spec/fixtures/ipas/no-app-bundle.ipa", __dir__)
        FileUtils.cp(no_app_fixture, ipa_path)
        original_contents = File.binread(ipa_path)

        expect do
          run_lane("set_ipa_info_plist_value(ipa: #{ipa_path.inspect}, key: 'CFBundleDisplayName', value: 'New Display Name')")
        end.to raise_error(/Unable to set value to plist file in ipa/)
        expect(File.binread(ipa_path)).to eq(original_contents)
      end
    end
  end
end

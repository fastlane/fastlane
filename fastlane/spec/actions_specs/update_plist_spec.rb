describe Fastlane do
  describe Fastlane::FastFile do
    describe "Update Plist Integration" do
      # Not a fixed path under /tmp: parallel rspec processes share it. See fastlane#30184.
      let(:test_path) { Dir.mktmpdir("fl_spec_update_plist") }
      let(:fixtures_path) { "./fastlane/spec/fixtures/xcodeproj" }
      let(:proj_file) { "bundle.xcodeproj" }
      let(:plist_path) { "Info.plist" }
      let(:app_identifier) { "com.test.plist" }
      let(:display_name) { "Update Info Plist Test" }

      before do
        # Set up example info.plist
        source = File.join(fixtures_path, proj_file)
        destination = File.join(test_path, proj_file)

        # Copy .xcodeproj fixture, as it will be modified during the test
        FileUtils.cp_r(source, destination)
        File.write(File.join(test_path, plist_path), '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleDisplayName</key><string>empty</string><key>CFBundleIdentifier</key><string>empty</string></dict></plist>')
      end

      it "updates the plist based on the given block" do
        result = Fastlane::FastFile.new.parse("lane :test do
          update_plist ({
            plist_path: '#{test_path}/#{plist_path}',
            block: proc do |plist|
              plist['CFBundleIdentifier'] = '#{app_identifier}'
              plist['CFBundleDisplayName'] = '#{display_name}'
            end
          })
        end").runner.execute(:test)
        expect(result).to include("<string>#{display_name}</string>")
        expect(result).to include("<string>#{app_identifier}</string>")
      end

      it "updates a binary plist, and keeps it binary" do
        require 'fastlane_core/core_ext/cfpropertylist'
        path = File.join(test_path, "Binary.plist")
        File.binwrite(path, { "CFBundleIdentifier" => "empty", "Count" => 1, "Flag" => true }.to_binary_plist)

        Fastlane::FastFile.new.parse("lane :test do
          update_plist(plist_path: '#{path}', block: proc { |plist| plist['CFBundleIdentifier'] = '#{app_identifier}'; plist.delete('Flag') })
        end").runner.execute(:test)

        expect(File.binread(path)).to start_with("bplist00")
        expect(CFPropertyList.native_types(CFPropertyList::List.new(file: path).value)).to eq("CFBundleIdentifier" => app_identifier, "Count" => 1)
      end

      it "throws an error when the plist file does not exist" do
        # This is path update_plist creates to locate the plist file.
        full_path = [test_path, proj_file, '..', "NOEXIST-#{plist_path}"].join(File::SEPARATOR)

        expect do
          Fastlane::FastFile.new.parse("lane :test do
            update_plist ({
              plist_path: 'NOEXIST-#{plist_path}',
              block: proc do |plist|
                plist['CFBundleDisplayName'] = '#{app_identifier}'
              end
            })
          end").runner.execute(:test)
        end.to raise_error("Couldn't find plist file at path 'NOEXIST-#{plist_path}'")
      end

      after do
        FileUtils.remove_entry(test_path)
      end
    end
  end
end

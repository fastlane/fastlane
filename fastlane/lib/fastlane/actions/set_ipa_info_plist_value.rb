module Fastlane
  module Actions
    class SetIpaInfoPlistValueAction < Action
      def self.run(params)
        require 'zip'
        require 'tempfile'
        require 'fileutils'
        require 'fastlane_core/core_ext/cfpropertylist'

        ipa = File.realpath(File.expand_path(params[:ipa]))
        key = params[:key]
        subkey = params[:subkey]
        value = params[:value]

        update_info_plist(ipa, key, subkey, value)

        UI.important("Updating Info.plist invalidates the IPA's code signature. Re-sign the IPA before installing or distributing it, for example with the `resign` action.")
        UI.success("Updated '#{key}' in Info.plist inside '#{ipa}'")
        return value
      rescue => ex
        UI.error(ex)
        UI.user_error!("Unable to set value to plist file in ipa at '#{ipa}'")
      end

      def self.update_info_plist(ipa, key, subkey, value)
        original_mode = File.stat(ipa).mode & 07777
        temporary = Tempfile.new(["fastlane-ipa", ".ipa"], File.dirname(ipa))
        temporary.close

        begin
          Zip::File.open(ipa) do |zipfile|
            entry = zipfile.glob('**/Payload/*.app/Info.plist').first
            UI.user_error!("Unable to find plist file in ipa at '#{ipa}'") unless entry

            plist = CFPropertyList.native_types(CFPropertyList::List.new(data: zipfile.read(entry)).value)
            if subkey
              existing = plist[key]
              unless existing.nil? || existing.kind_of?(Hash)
                UI.user_error!("'#{key}' is not a dictionary, cannot set '#{subkey}' in it")
              end
              plist[key] = (existing || {}).merge(subkey => value)
            else
              plist[key] = value
            end

            write_ipa(zipfile, entry.name, plist.to_binary_plist, temporary.path)
          end

          FileUtils.chmod(original_mode, temporary.path)
          FileUtils.mv(temporary.path, ipa)
        ensure
          temporary.unlink if File.exist?(temporary.path)
        end
      end
      private_class_method :update_info_plist

      def self.write_ipa(zipfile, info_plist_entry_name, info_plist_data, output_path)
        Zip::OutputStream.open(output_path) do |output|
          output.comment = zipfile.comment
          zipfile.entries.each do |source_entry|
            if source_entry.name == info_plist_entry_name
              output.put_next_entry(source_entry.dup)
              output.write(info_plist_data)
            else
              output.copy_raw_entry(source_entry)
            end
          end
        end
      end
      private_class_method :write_ipa

      #####################################################
      # @!group Documentation
      #####################################################

      def self.description
        "Sets a value in the Info.plist inside a .ipa file"
      end

      def self.details
        "This action rewrites the main app bundle's Info.plist inside an already-built `.ipa` and repackages the archive in place. Updating the plist invalidates the existing code signature, so the `.ipa` must be re-signed before it can be installed or distributed."
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :key,
                                       env_name: "FL_SET_IPA_INFO_PLIST_VALUE_KEY",
                                       description: "Name of key in plist",
                                       optional: false),
          FastlaneCore::ConfigItem.new(key: :subkey,
                                       env_name: "FL_SET_IPA_INFO_PLIST_VALUE_SUBKEY",
                                       description: "Name of subkey in plist",
                                       optional: true),
          FastlaneCore::ConfigItem.new(key: :value,
                                       env_name: "FL_SET_IPA_INFO_PLIST_VALUE_VALUE",
                                       description: "Value to set",
                                       skip_type_validation: true, # allow String, Hash, Array, Numeric and Boolean values
                                       optional: false),
          FastlaneCore::ConfigItem.new(key: :ipa,
                                       env_name: "FL_SET_IPA_INFO_PLIST_VALUE_IPA",
                                       description: "Path to IPA",
                                       default_value: Actions.lane_context[SharedValues::IPA_OUTPUT_PATH],
                                       default_value_dynamic: true,
                                       verify_block: proc do |value|
                                         UI.user_error!("Couldn't find ipa file at path '#{value}'") unless File.exist?(value)
                                       end)
        ]
      end

      def self.return_value
        "Returns the value that was written to the .ipa's Info.plist"
      end

      def self.authors
        ["sanketpatel32"]
      end

      def self.is_supported?(platform)
        [:ios, :mac].include?(platform)
      end

      def self.example_code
        [
          'set_ipa_info_plist_value(ipa: "path.ipa", key: "CFBundleDisplayName", value: "New Name")',
          'set_ipa_info_plist_value(
            ipa: "path.ipa",
            key: "NSAppTransportSecurity",
            subkey: "NSAllowsArbitraryLoads",
            value: true
          )
          resign(ipa: "path.ipa") # Required after changing Info.plist'
        ]
      end

      def self.category
        :project
      end
    end
  end
end

module Fastlane
  module Actions
    class WithIpaAction < Action
      # What the block receives: the IPA unpacked in a temporary directory
      class UnpackedIpa
        # @return [String] the directory the IPA is unpacked in, which holds Payload/
        attr_reader :path

        def initialize(path)
          @path = path
        end

        # @return [String] the path of the application bundle, or of `relative` inside it
        def app_path(relative = nil)
          # Like get_ipa_info_plist_value, also find Payload/ in a folder, ignoring macOS metadata
          apps = Dir.glob("**/Payload/*.app", base: @path).reject { |app| app.start_with?("__MACOSX/") }.map { |app| File.join(@path, app) }
          UI.user_error!("Expected one application in Payload/, found #{apps.count}") unless apps.count == 1
          relative ? File.join(apps.first, relative) : apps.first
        end
      end

      def self.run(params)
        UI.user_error!("with_ipa needs a block, e.g. `with_ipa(path: \"app.ipa\") do |ipa| ... end`") unless block_given?
        require 'zip'
        require 'tempfile'
        require 'fileutils'

        ipa = File.realpath(File.expand_path(params[:path]))
        output = File.expand_path(params[:output_path] || ipa)
        output = File.realpath(output) if File.exist?(output)
        temporary = Tempfile.new(["fastlane-ipa", ".ipa"], File.dirname(output))
        temporary.close

        begin
          result = nil
          Dir.mktmpdir("fastlane-ipa") do |dir|
            dir = File.realpath(dir)
            Zip::File.open(ipa) do |zip|
              unpacked = unpack(zip, dir)
              result = yield(UnpackedIpa.new(dir))
              repack(zip, dir, unpacked, temporary.path)
            end
          end
          FileUtils.chmod(File.stat(ipa).mode & 0o7777, temporary.path)
          FileUtils.mv(temporary.path, output)
        ensure
          temporary.unlink if File.exist?(temporary.path)
        end

        UI.important("Changing an IPA invalidates its code signature: re-sign it, for example with `resign`, before installing or distributing it.")
        UI.success("Updated '#{output}'")
        result
      end

      # Extracts every entry, and returns what each looked like once extracted, by entry name
      def self.unpack(zip, dir)
        zip.entries.to_h do |entry|
          UI.user_error!("Unsafe path in the IPA: '#{entry.name}'") unless entry.name_safe?
          path = File.join(dir, entry.name)
          FileUtils.mkdir_p(File.dirname(path))
          if entry.symlink?
            # rubyzip does not extract symbolic links
            target = entry.get_input_stream.read
            unless File.expand_path(target, File.dirname(path)).start_with?(dir + File::SEPARATOR)
              UI.user_error!("'#{entry.name}' is a symbolic link to '#{target}', outside the IPA")
            end
            File.symlink(target, path)
          else
            entry.extract(destination_directory: dir)
          end
          [entry.name, state(path)]
        end
      end
      private_class_method :unpack

      def self.state(path)
        stat = File.lstat(path)
        {
          ftype: stat.ftype,
          size: stat.size,
          mtime: stat.mtime.to_r,
          target: stat.symlink? ? File.readlink(path) : nil
        }
      end
      private_class_method :state

      def self.unchanged?(path, before)
        return false unless File.symlink?(path) || File.exist?(path)
        now = state(path)
        return now[:ftype] == "directory" if before[:ftype] == "directory" # adding files changes a directory's mtime
        now.values_at(:ftype, :size, :mtime, :target) == before.values_at(:ftype, :size, :mtime, :target)
      end
      private_class_method :unchanged?

      # Writes the IPA: the entries the block did not touch are copied as they are, the others are compressed again
      def self.repack(zip, dir, unpacked, output_path)
        Zip::OutputStream.open(output_path) do |output|
          output.comment = zip.comment
          zip.entries.each do |entry|
            path = File.join(dir, entry.name)
            if !File.symlink?(path) && !File.exist?(path)
              UI.verbose("Removed '#{entry.name}'")
            elsif unchanged?(path, unpacked[entry.name])
              output.copy_raw_entry(entry)
            elsif entry.symlink? || File.symlink?(path)
              UI.user_error!("Changing a symbolic link in an IPA is not supported: '#{entry.name}'")
            else
              add_entry(output, entry.name, path)
            end
          end

          (names_on_disk(dir) - known_names(unpacked.keys)).sort.each do |name|
            UI.verbose("Added '#{name}'")
            add_entry(output, name, File.join(dir, name))
          end
        end
      end
      private_class_method :repack

      def self.add_entry(output, name, path)
        UI.user_error!("Adding a symbolic link to an IPA is not supported: '#{name}'") if File.symlink?(path)
        entry = Zip::Entry.new("", name)
        entry.gather_fileinfo_from_srcpath(path)
        output.put_next_entry(entry)
        output.write(File.binread(path)) unless entry.directory?
      end
      private_class_method :add_entry

      def self.names_on_disk(dir)
        Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).reject { |name| File.basename(name) == "." }.map do |name|
          File.directory?(File.join(dir, name)) && !File.symlink?(File.join(dir, name)) ? "#{name}/" : name
        end
      end
      private_class_method :names_on_disk

      # The entry names, and the directories they imply, which an archive does not always list
      def self.known_names(names)
        names.flat_map do |name|
          parents = File.dirname(name.chomp("/")).split("/").reject { |part| part == "." }
          [name] + parents.each_index.map { |i| "#{parents[0..i].join('/')}/" }
        end.uniq
      end
      private_class_method :known_names

      #####################################################
      # @!group Documentation
      #####################################################

      def self.description
        "Unpacks an ipa, runs the given block on its files, and packs it again"
      end

      def self.details
        [
          "The block receives the unpacked ipa: `path` is the directory holding `Payload/`, and `app_path` gives the application bundle or a file inside it. Change its files with other actions, such as `update_plist`, or plain Ruby.",
          "The ipa is written once, after the block, and only if the block succeeds. Entries the block did not change are copied as they are.",
          "Changing any file invalidates the ipa's code signature: re-sign it before installing or distributing it, for example with `resign`."
        ].join("\n\n")
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :path,
                                       env_name: "FL_WITH_IPA_PATH",
                                       description: "Path to the ipa file to change",
                                       default_value: Actions.lane_context[SharedValues::IPA_OUTPUT_PATH],
                                       default_value_dynamic: true,
                                       verify_block: proc do |value|
                                         UI.user_error!("Couldn't find ipa file at path '#{value}'") unless File.exist?(value)
                                       end),
          FastlaneCore::ConfigItem.new(key: :output_path,
                                       env_name: "FL_WITH_IPA_OUTPUT_PATH",
                                       description: "Where to write the changed ipa. Defaults to replacing the ipa at `path`",
                                       optional: true)
        ]
      end

      def self.return_value
        "The value of the block"
      end

      def self.authors
        ["lacostej"]
      end

      def self.is_supported?(platform)
        [:ios, :mac].include?(platform)
      end

      def self.example_code
        [
          'with_ipa(path: "MyApp.ipa") do |ipa|
            update_plist(plist_path: ipa.app_path("Info.plist"), block: proc do |plist|
              plist["ITSAppUsesNonExemptEncryption"] = false
              plist["CFBundleURLTypes"].each { |type| type["CFBundleURLSchemes"].delete("unwanted-scheme") }
            end)
            update_plist(plist_path: ipa.app_path("PlugIns/Widget.appex/Info.plist"), block: proc do |plist|
              plist["CFBundleDisplayName"] = "Widget"
            end)
          end
          resign(ipa: "MyApp.ipa", signing_identity: "...", provisioning_profile: "...")'
        ]
      end

      def self.category
        :building
      end
    end
  end
end

module Fastlane
  module Actions
    class ClocAction < Action
      def self.run(params)
        cloc_binary = Helper.shell_path(params[:binary_path])
        exclude_dirs = params[:exclude_dir].nil? ? '' : "--exclude-dir=#{params[:exclude_dir].shellescape}"
        xml_format = params[:xml]
        out_dir = Helper.resolve_path(params[:output_directory])
        output_file = xml_format ? "#{out_dir}/cloc.xml" : "#{out_dir}/cloc.txt"
        sources = source_directories(params[:source_directory])

        command = [
          cloc_binary,
          exclude_dirs,
          '--by-file',
          xml_format ? '--xml ' : '',
          "--out=#{Helper.shell_path(output_file)}",
          *sources.map { |source| Helper.shell_path(source) }
        ].join(' ').strip

        Actions.sh(command)
      end

      def self.source_directories(value)
        return value if value.kind_of?(Array)

        sources = Shellwords.split(value)
        UI.deprecated("Pass source_directory as an array for multiple directories") if sources.length > 1
        sources
      rescue ArgumentError
        UI.user_error!("Unmatched quote in source_directory. Pass an array of literal directory names instead.")
      end

      def self.description
        "Generates a Code Count that can be read by Jenkins (xml format)"
      end

      def self.details
        [
          "This action will run cloc to generate a SLOC report that the Jenkins SLOCCount plugin can read.",
          "See [https://wiki.jenkins-ci.org/display/JENKINS/SLOCCount+Plugin](https://wiki.jenkins-ci.org/display/JENKINS/SLOCCount+Plugin) and [https://github.com/AlDanial/cloc](https://github.com/AlDanial/cloc) for more information."
        ].join("\n")
      end

      def self.available_options
        [
          FastlaneCore::ConfigItem.new(key: :binary_path,
                                       env_name: "FL_CLOC_BINARY_PATH",
                                       description: "Where the cloc binary lives on your system (full path including 'cloc')",
                                       optional: true,
                                       default_value: '/usr/local/bin/cloc'),
          FastlaneCore::ConfigItem.new(key: :exclude_dir,
                                       env_name: "FL_CLOC_EXCLUDE_DIR",
                                       description: "Comma separated list of directories to exclude",
                                       optional: true),
          FastlaneCore::ConfigItem.new(key: :output_directory,
                                       env_name: "FL_CLOC_OUTPUT_DIRECTORY",
                                       description: "Where to put the generated report file",
                                       default_value: "build"),
          FastlaneCore::ConfigItem.new(key: :source_directory,
                                       env_name: "FL_CLOC_SOURCE_DIRECTORY",
                                       description: "Source directories relative to the project root. Use an array for multiple paths or paths containing spaces",
                                       skip_type_validation: true,
                                       verify_block: proc do |value|
                                         UI.user_error!("Pass source_directory as a string or an array of paths") unless value.kind_of?(String) || (value.kind_of?(Array) && value.all?(String))
                                       end,
                                       default_value: ""),
          FastlaneCore::ConfigItem.new(key: :xml,
                                       env_name: "FL_CLOC_XML",
                                       description: "Should we generate an XML File (if false, it will generate a plain text file)?",
                                       type: Boolean,
                                       default_value: true)
        ]
      end

      def self.authors
        ["intere"]
      end

      def self.is_supported?(platform)
        [:ios, :mac].include?(platform)
      end

      def self.example_code
        [
          'cloc(
             exclude_dir: "ThirdParty,Resources",
             output_directory: "reports",
             source_directory: ["My App", "Tests"]
          )'
        ]
      end

      def self.category
        :misc
      end
    end
  end
end

require_relative 'module'

module Screengrab
  class ReportsGenerator
    require 'erb'

    def generate
      UI.message("Generating HTML Report")

      screens_path = Screengrab.config[:output_directory]

      @data = {}
      @framed_paths = {}

      Dir[File.join(screens_path, "*")].each do |language_folder|
        language = File.basename(language_folder)
        Dir[File.join(language_folder, 'images', '*', '*.png')].each do |screenshot|
          device_type_folder = File.basename(File.dirname(screenshot))
          @data[language] ||= {}
          @data[language][device_type_folder] ||= []
          resulting_path = File.join('.', language, 'images', device_type_folder, File.basename(screenshot))
          @framed_paths[resulting_path] = framed_path(resulting_path) if File.exist?(framed_path(screenshot))
          @data[language][device_type_folder] << resulting_path
        end
      end

      html_path = File.join(Screengrab::ROOT, "lib", "screengrab/page.html.erb")
      html = ERB.new(File.read(html_path)).result(binding) # https://web.archive.org/web/20160430190141/www.rrn.dk/rubys-erb-templating-system

      export_path = "#{screens_path}/screenshots.html"
      File.write(export_path, html)

      export_path = File.expand_path(export_path)
      UI.success("Successfully created HTML file with an overview of all the screenshots: '#{export_path}'")
      system("open", export_path) unless Screengrab.config[:skip_open_summary]
    end

    # frameit writes the framed screenshot next to the original
    def framed_path(path)
      path.sub(/\.png\z/, '_framed.png')
    end
  end
end

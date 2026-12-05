require 'mini_magick'

module Frameit
  # The background with the images composited onto it, drawn in one ImageMagick command by render.
  # Until then, each composite only records its options, so the full-size image is written once.
  class Canvas
    attr_reader :width
    attr_reader :height

    # operations: ImageMagick options applied to the background before compositing, such as a resize
    def initialize(image, width:, height:, operations: [])
      @image = image
      @width = width
      @height = height
      @operations = operations
      @layers = []
    end

    # Takes the options of MiniMagick::Image#composite, e.g. `{ |c| c.compose("Over") }`
    def composite(other, _output_extension = nil)
      options = MiniMagick::Tool::Convert.new
      yield(options) if block_given?
      @layers << [other, options.args] # the image, not its path: a temporary file goes when its image is collected
      self
    end

    # Returns the composed image as a PNG written without date and time chunks
    def render
      MiniMagick::Image.create(".png", false) do |tempfile|
        MiniMagick::Tool::Convert.new do |c|
          c << @image.path
          @operations.each { |arg| c << arg }
          @layers.each do |layer_image, options|
            c.stack { |layer| layer << layer_image.path }
            options.each { |arg| c << arg }
            c.composite
          end
          # Without the date and time chunks, framing the same screenshot again writes the same file
          c.define("png:exclude-chunks=date,time")
          c << tempfile.path
        end
      end
    end
  end
end

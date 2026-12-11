require 'fastimage'
require 'mini_magick'

module Frameit
  # Reads the size of a PNG or MIFF from its header: MiniMagick asks ImageMagick, which decodes the whole image
  class Image < MiniMagick::Image
    # Without the date and time chunks, framing the same screenshot again writes the same file.
    # ImageMagick 6 writes the dates despite the define, unless their properties are removed first.
    PNG_WITHOUT_DATES = ["+set", "date:create", "+set", "date:modify", "+set", "date:timestamp", "-define", "png:exclude-chunks=date,time"].freeze

    # The image the block writes to a temporary file. mini_magick 4 would check it, which has ImageMagick read it all
    def self.create(ext = nil, &block)
      return super(ext, false, &block) if MiniMagick.version < Gem::Version.new("5")

      super
    end

    def width(*args)
      return super if args.any?

      header_size ? header_size[0] : super
    end

    def height(*args)
      return super if args.any?

      header_size ? header_size[1] : super
    end

    # The colorspace of a MIFF is in its header too
    def [](value)
      return miff_header[/\bcolorspace=(\S+)/, 1] || super if value == "%[colorspace]" && miff_header

      super
    end

    private

    # Not for JPEGs: FastImage swaps their width and height by their EXIF orientation, ImageMagick doesn't
    def header_size
      return FastImage.size(path) if FastImage.type(path) == :png

      miff_size
    end

    # A MIFF starts with a text header that has "columns=<width> rows=<height>"
    def miff_size
      header = miff_header
      return nil unless header

      width = header[/\bcolumns=(\d+)/, 1]
      height = header[/\brows=(\d+)/, 1]
      [width.to_i, height.to_i] if width && height
    end

    def miff_header
      return nil unless File.file?(path)

      header = File.binread(path, 4096).to_s
      header if header.start_with?("id=ImageMagick")
    end
  end
end

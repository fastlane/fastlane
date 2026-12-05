require 'fastimage'
require 'mini_magick'

module Frameit
  # Reads a PNG's size from its header: MiniMagick asks ImageMagick, which decodes the whole image
  class Image < MiniMagick::Image
    def width(*args)
      return super if args.any?

      png_size ? png_size[0] : super
    end

    def height(*args)
      return super if args.any?

      png_size ? png_size[1] : super
    end

    private

    # Only for PNGs: FastImage swaps a JPEG's width and height by its EXIF orientation, ImageMagick doesn't
    def png_size
      FastImage.size(path) if FastImage.type(path) == :png
    end
  end
end

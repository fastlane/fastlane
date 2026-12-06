require 'fastimage'
require 'mini_magick'

module Frameit
  # Reads the size of a PNG or MIFF from its header: MiniMagick asks ImageMagick, which decodes the whole image
  class Image < MiniMagick::Image
    def width(*args)
      return super if args.any?

      header_size ? header_size[0] : super
    end

    def height(*args)
      return super if args.any?

      header_size ? header_size[1] : super
    end

    private

    # Not for JPEGs: FastImage swaps their width and height by their EXIF orientation, ImageMagick doesn't
    def header_size
      return FastImage.size(path) if FastImage.type(path) == :png

      miff_size
    end

    # A MIFF starts with a text header that has "columns=<width> rows=<height>"
    def miff_size
      header = File.binread(path, 4096).to_s
      return nil unless header.start_with?("id=ImageMagick")

      width = header[/\bcolumns=(\d+)/, 1]
      height = header[/\brows=(\d+)/, 1]
      [width.to_i, height.to_i] if width && height
    end
  end
end

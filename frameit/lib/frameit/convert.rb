require 'mini_magick'

module Frameit
  # ImageMagick's `convert` command, run when created with a block.
  # Not MiniMagick.convert: with ImageMagick 7 that runs `magick`, which reads its arguments in
  # another way than `magick convert`, and fails on the `\'` in a text to draw.
  class Convert < MiniMagick::Tool
    DEPRECATION = /\AWARNING: The convert command is deprecated in IMv7/

    def initialize(**)
      super("convert", **)
    end

    # Prints ImageMagick's warnings except the one ImageMagick 7 gives for every `convert` command
    def call(**options)
      super do |_stdout, stderr, _status|
        lines = stderr.lines
        lines.shift(2) if lines.first.to_s.match?(DEPRECATION) # the warning and the empty line after it
        $stderr.print(lines.join)
      end
    end
  end
end

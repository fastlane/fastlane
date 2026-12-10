require 'mini_magick'

require_relative 'template_finder'
require_relative 'trim_box'
require_relative 'canvas'
require_relative 'image'
require_relative 'module'
require_relative 'offsets'
require_relative 'config_parser'
require_relative 'strings_parser'
require_relative 'device_types'

module Frameit
  # Currently the class is 2 lines too long. Reevaluate refactoring when it's length changes significantly
  class Editor # rubocop:disable Metrics/ClassLength
    attr_accessor :screenshot # reference to the screenshot object to fetch the path, title, etc.
    attr_accessor :debug_mode
    attr_accessor :frame_path
    attr_accessor :frame # the frame of the device
    attr_accessor :image # the current image used for editing
    attr_accessor :space_to_device

    @reusable_images = {}
    @reusable_images_mutex = Mutex.new

    # Images that are the same for every screenshot of a size, such as the resized background, are made once per run.
    # The workers framing screenshots in parallel share them.
    def self.reusable_image(key)
      @reusable_images_mutex.synchronize do
        @reusable_images[key] ||= yield
      end
    end

    # Lets the images, and their temporary files, go once a run is done
    def self.clear_reusable_images
      @reusable_images_mutex.synchronize { @reusable_images.clear }
    end

    def initialize(screenshot, config, debug_mode = false)
      @screenshot = screenshot
      @config = config
      self.debug_mode = debug_mode
    end

    def frame!
      prepare_image

      @frame_path = load_frame
      if @frame_path # Mac doesn't need a frame
        # Read where it is: it's only read by the command that puts the screenshot into it
        self.frame = Frameit::Image.new(@frame_path)
        # Rotate the frame according to the device orientation, in the command that puts the screenshot into it
        rotation = self.rotation_for_device_orientation
        @frame_operations = rotation.zero? ? [] : [["-rotate", rotation.to_s]]
      elsif self.class == Editor
        # Couldn't find device frame (probably an iPhone 4, for which there are no images available any more)
        # Message is already shown elsewhere
        return
      end

      if is_complex_framing_mode?
        @image = complex_framing
      else
        # easy mode from 1.0 - no title or background
        put_into_frame # put it in the frame
      end

      store_result # write to file system
    end

    def load_frame
      color = fetch_frame_color
      if color
        screenshot.color = color
      end
      TemplateFinder.get_template(screenshot)
    end

    def prepare_image
      @image = Frameit::Image.open(screenshot.path)
    end

    def rotation_for_device_orientation
      return 90 if self.screenshot.landscape_right?
      return -90 if self.screenshot.landscape_left?
      return 0
    end

    def should_skip?
      return is_complex_framing_mode? && !fetch_text(:title)
    end

    private

    def store_result
      output_path = screenshot.output_path
      # Without the date and time chunks, framing the same screenshot again writes the same file
      image.format("png") { |convert| convert.define("png:exclude-chunks=date,time") } unless @rendered
      image.write(output_path)
      Helper.hide_loading_indicator
      UI.success("Added frame: '#{File.expand_path(output_path)}'")
    end

    # puts the screenshot into the frame, in one ImageMagick command
    # shrink_to_width: the width to shrink the framed screenshot to, if it's wider
    def put_into_frame(shrink_to_width: nil)
      # We have to rotate the screenshot, since the offset information is for portrait
      # only. Instead of doing the calculations ourselves, it's much easier to let
      # imagemagick do the hard lifting for landscape screenshots
      rotation = self.rotation_for_device_orientation
      portrait_width, portrait_height = rotation.zero? ? [image.width, image.height] : [image.height, image.width]

      # Optional screen masks preserve asymmetric corners and camera cutouts.
      # A portrait mask is applied after normalizing the screenshot orientation.
      if offset['mask']
        mask_path = File.join(FrameDownloader.templates_path, offset['mask'])
        UI.user_error!("Could not find screen mask '#{mask_path}'") unless File.file?(mask_path)
      end

      # Apply rounded corners for the specifically matched iPhone 14, 16, and 17 device identifiers
      rounded_corners = ["iphone-14", "iphone14", "iphone-16", "iphone16", "iphone-17", "iphone17"].any? { |id| screenshot.device.id.to_s.include?(id) }

      # MIFF, as only the next command reads it: ImageMagick writes it ten times faster than a PNG
      @image = Frameit::Image.create(".miff", false) do |tempfile|
        MiniMagick::Tool::Convert.new do |c|
          c << frame.path
          @frame_operations.each { |option, value| c << option << value }
          c.rotate(-rotation) unless rotation.zero?
          add_debug_label(c) if self.debug_mode

          c.stack do |screen|
            screen << image.path
            screen.rotate(-rotation) unless rotation.zero?
            if mask_path
              screen.stack { |mask| mask << mask_path << "-resize" << "#{portrait_width}x#{portrait_height}!" }
              screen.compose("CopyOpacity").composite
            end
            if rounded_corners
              screen.stack { |mask| mask << rounded_corners_mask(portrait_width, portrait_height).path }
              screen.alpha("on").channel("A").compose("DstIn").composite
              screen.channel.+
            end
          end

          c.compose("DstOver").geometry(offset['offset']).composite
          # Revert the rotation from above
          c.rotate(rotation) unless rotation.zero?
          c.resize("#{shrink_to_width}x>") if shrink_to_width # `>` only shrinks
          c << tempfile.path
        end
      end
    end

    # The size of the screenshot as turned above: a landscape one is in portrait by now
    def rounded_corners_mask(width, height)
      Editor.reusable_image([:rounded_corners_mask, width, height]) do
        Frameit::Image.create(".miff", false) do |tempfile|
          MiniMagick::Tool::Convert.new do |c|
            c.size("#{width}x#{height}")
            c.canvas('none')
            c.draw("roundrectangle 0,0,#{width},#{height},100,100")
            c << tempfile.path
          end
        end
      end
    end

    # Debug Mode: Add filename to frame
    def add_debug_label(convert)
      filename = File.basename(@frame_path, ".*")
      filename.sub!('Apple', '') # remove 'Apple'

      width = screenshot.size[0]
      font_size = width / 20 # magic number that works well

      offset_top = offset['offset'].split("+")[2].to_f
      annotate_offset = "+0+#{offset_top}" # magic number that works semi well

      convert.gravity('North')
      convert.undercolor('#00000080')
      convert.fill('white')
      convert.pointsize(font_size)
      convert.annotate(annotate_offset.to_s, filename.to_s)
      convert.gravity.+
    end

    def offset
      return @offset_information if @offset_information

      @offset_information = @config['offset'] || Offsets.image_offset(screenshot).dup

      if @offset_information && (@offset_information['offset'] || @offset_information['offset'])
        return @offset_information
      end
      UI.user_error!("Could not find offset_information for '#{screenshot}'")
    end

    #########################################################################################
    # Everything below is related to title, background, etc. and is not used in the easy mode
    #########################################################################################

    # this is used to correct the 1:1 offset information
    # the offset information is stored to work for the template images
    # since we resize the template images to have higher quality screenshots
    # we need to modify the offset information by a certain factor
    def modify_offset(multiplicator)
      # Format: "+133+50"
      hash = offset['offset']
      x = hash.split("+")[1].to_f * multiplicator
      y = hash.split("+")[2].to_f * multiplicator
      new_offset = "+#{x.round}+#{y.round}"
      @offset_information['offset'] = new_offset
    end

    # Do we add a background and title as well?
    def is_complex_framing_mode?
      return (@config['background'] and (@config['title'] or @config['keyword']))
    end

    # more complex mode: background, frame and title
    def complex_framing
      background = generate_background

      self.space_to_device = vertical_frame_padding

      if @config['title']
        background = put_title_into_background(background, @config['stack_title'])
      end

      if self.frame # we have no frame on le mac
        resize_frame!
        shrink_to_width = width_to_shrink_in_frame_command(background)
        put_into_frame(shrink_to_width: shrink_to_width)

        # Decrease the size of the framed screenshot to fit into the defined padding + background
        frame_width = background.width - horizontal_frame_padding * 2
        frame_height = background.height - effective_text_height - vertical_frame_padding

        if @config['show_complete_frame']
          # calculate the final size of the screenshot to resize in one go
          # it may be limited either by the width or height of the frame
          image_aspect_ratio = @image.width.to_f / @image.height.to_f
          image_width = [frame_width, @image.width].min
          image_height = [frame_height, image_width / image_aspect_ratio].min
          image_width = image_height * image_aspect_ratio
          @image.resize("#{image_width}x#{image_height}") if image_width < @image.width || image_height < @image.height
        else
          # the screenshot size is only limited by width.
          # If higher than the frame, the screenshot is cut off at the bottom
          @image.resize("#{frame_width}x") if shrink_to_width.nil? && frame_width < @image.width
        end
      end

      @image = put_device_into_background(background).render
      @rendered = true # Canvas#render writes the PNG store_result would

      image
    end

    # The width complex_framing shrinks the framed screenshot to, when the command that frames it can do it:
    # without show_complete_frame, and with a padding that doesn't depend on the framed screenshot's size
    def width_to_shrink_in_frame_command(background)
      return nil if @config['show_complete_frame'] || @config['padding'].to_s.include?('%')

      width = background.width - horizontal_frame_padding * 2
      width == width.round ? width : nil
    end

    # Horizontal adding around the frames
    def horizontal_frame_padding
      padding = @config['padding']
      if padding.kind_of?(String) && padding.split('x').length == 2
        padding = padding.split('x')[0]
        padding = padding.to_i unless padding.end_with?('%')
      end
      return scale_padding(padding)
    end

    # Vertical adding around the frames
    def vertical_frame_padding
      padding = @config['padding']
      if padding.kind_of?(String) && padding.split('x').length == 2
        padding = padding.split('x')[1]
        padding = padding.to_i unless padding.end_with?('%')
      end
      return scale_padding(padding)
    end

    # Minimum height for the title
    def title_min_height
      @title_min_height ||= begin
        height = @config['title_min_height'] || 0
        if height.kind_of?(String) && height.end_with?('%')
          height = ([image.width, image.height].min * height.to_f * 0.01).ceil
        end
        height
      end
    end

    def scale_padding(padding)
      if padding.kind_of?(String) && padding.end_with?('%')
        padding = ([image.width, image.height].min * padding.to_f * 0.01).ceil
      end
      multi = 1.0
      multi = 1.7 if self.screenshot.triple_density?
      return padding * multi
    end

    def effective_text_height
      [space_to_device, title_min_height].max
    end

    def device_top(background)
      @device_top ||= begin
        if title_below_image
          background.height - effective_text_height - image.height
        else
          effective_text_height
        end
      end
    end

    def title_below_image
      @title_below_image ||= @config['title_below_image']
    end

    # Returns a correctly sized background, drawn with the title and device by Canvas#render
    def generate_background
      path = @config['background']
      width, height = screenshot.size
      return Canvas.new(Editor.reusable_image([:background, path, width, height]) { draw_background(path, width, height) }) if ConfigParser.generated_background?(path)

      stat = File.exist?(path) && File.stat(path)
      background = Editor.reusable_image([:background, File.expand_path(path), stat && stat.mtime, stat && stat.size, width, height]) do
        image = Frameit::Image.open(path)
        next image if image.height == height

        Frameit::Image.create(".miff", false) do |tempfile|
          MiniMagick::Tool::Convert.new do |c|
            c << image.path
            c.resize("#{width}x#{height}^") # `^` says it should fill area
            c.gravity("center").crop("#{width}x#{height}+0+0").gravity.+ # crop from center
            c << tempfile.path
          end
        end
      end
      Canvas.new(background)
    end

    # The color or gradient of `background`, drawn by ImageMagick at the size of the screenshot
    def draw_background(background, width, height)
      Frameit::Image.create(".miff", false) do |tempfile|
        MiniMagick::Tool::Convert.new do |c|
          c.size("#{width}x#{height}")
          c << background
          c << tempfile.path
        end
      end
    end

    def put_device_into_background(background)
      left_space = (background.width / 2.0 - image.width / 2.0).round

      @image = background.composite(image, "png") do |c|
        # Ask for the colorspace alone: `image.data` makes ImageMagick compute
        # statistics over every pixel to print them all as JSON
        colorspace = image["%[colorspace]"]
        c.colorspace(colorspace) unless colorspace.to_s.empty?

        c.compose("Over")
        c.geometry("+#{left_space}+#{device_top(background) + visible_frame_shift}")
      end

      return image
    end

    # Frame images can have transparent rows above and below the frame. The device is moved by them,
    # so that the frame people see, not its image, is where the texts are laid out against.
    def visible_frame_shift
      top, bottom = frame_margins
      title_below_image ? bottom : -top
    end

    # The transparent rows above and below the frame in its image, scaled to the framed screenshot
    def frame_margins
      return [0, 0] unless @frame_path

      rotation = rotation_for_device_orientation
      top, bottom, height = Editor.reusable_image([:frame_margins, @frame_path, rotation]) do
        output = MiniMagick::Tool::Convert.new do |c|
          c << @frame_path
          c.rotate(rotation) unless rotation.zero?
          c.alpha("extract").threshold(0) # the frame, without its transparent rows
          c.format("%@ %h")
          c << "info:-"
        end
        # "<width>x<height>+<x>+<y> <image height>"
        match = output.to_s.strip.match(/\A\d+x(\d+)\+\d+\+(\d+) (\d+)\z/)
        box_height, box_top, full_height = match.captures.map(&:to_i) if match
        full_height.to_i > 0 ? [box_top, full_height - box_top - box_height, full_height] : [0, 0, nil]
      end
      return [0, 0] unless height

      scale = image.height.to_f / height
      [(top * scale).round, (bottom * scale).round]
    end

    # Resize the frame as it's too low quality by default
    def resize_frame!
      screenshot_width = self.screenshot.portrait? ? screenshot.size[0] : screenshot.size[1]

      multiplicator = (screenshot_width.to_f / offset['width'].to_f) # by how much do we have to change this?
      frame_width = rotation_for_device_orientation.zero? ? frame.width : frame.height # once rotated to the device orientation
      new_frame_width = multiplicator * frame_width # the new width for the frame
      @frame_operations << ["-resize", "#{new_frame_width.round}x"] # resize it to the calculated width
      modify_offset(multiplicator) # modify the offset to properly insert the screenshot into the frame later
    end

    def resize_text(text)
      width = text.width
      ratio = width / (image.width.to_f - horizontal_frame_padding * 2)
      if ratio > 1.0
        # too large - resizing now
        text.resize("#{((1.0 / ratio) * text.width).round}x")
      end
    end

    # Add the title above or below the device
    def put_title_into_background_stacked(background, title, keyword)
      resize_text(title)
      resize_text(keyword)

      vertical_padding = vertical_frame_padding # assign padding to variable
      spacing_between_title_and_keyword = (actual_font_size('keyword') / 2)
      title_left_space = (background.width / 2.0 - title.width / 2.0).round
      keyword_left_space = (background.width / 2.0 - keyword.width / 2.0).round

      self.space_to_device += title.height + keyword.height + spacing_between_title_and_keyword + vertical_padding

      if title_below_image
        keyword_top = background.height - effective_text_height / 2 - (keyword.height + spacing_between_title_and_keyword + title.height) / 2
      else
        keyword_top = device_top(background) / 2 - spacing_between_title_and_keyword / 2 - keyword.height
      end
      title_top = keyword_top + keyword.height + spacing_between_title_and_keyword

      # keyword
      background = background.composite(keyword, "png") do |c|
        c.compose("Over")
        c.geometry("+#{keyword_left_space}+#{keyword_top}")
      end
      # Place the title below the keyword
      background = background.composite(title, "png") do |c|
        c.compose("Over")
        c.geometry("+#{title_left_space}+#{title_top}")
      end
      background
    end

    def put_title_into_background(background, stack_title)
      text_images = build_text_images(image.width - 2 * horizontal_frame_padding, image.height - 2 * vertical_frame_padding)

      keyword = text_images[:keyword]
      title = text_images[:title]
      # With a blank title, the keyword takes its place
      if title.nil?
        title = keyword
        keyword = nil
      end
      if title.nil?
        # Nothing to draw: keep the space of a title, so the device is where it is on the other screenshots
        self.space_to_device += actual_font_size('title') + vertical_frame_padding
        return background
      end

      if stack_title && !keyword.nil? && !title.nil? && keyword.width > 0 && title.width > 0
        background = put_title_into_background_stacked(background, title, keyword)
        return background
      end
      # sum_width: the width of both labels together including the space in-between
      #   is used to calculate the ratio
      sum_width = title.width
      sum_width += keyword.width + keyword_padding if keyword

      title_below_image = @config['title_below_image']

      # Resize the 2 labels if they exceed the available space either horizontally or vertically:
      image_scale_factor = 1.0 # default
      ratio_horizontal = sum_width / (image.width.to_f - horizontal_frame_padding * 2) # The fraction of the text images compared to the left and right padding
      ratio_vertical = title.height.to_f / effective_text_height # The fraction of the actual height of the images compared to the available space
      if ratio_horizontal > 1.0 || ratio_vertical > 1.0
        # If either is too large, resize with the maximum ratio:
        image_scale_factor = (1.0 / [ratio_horizontal, ratio_vertical].max)

        UI.verbose("Text for image #{self.screenshot.path} is quite long, reducing font size by #{(100 * (1.0 - image_scale_factor)).round(1)}%")

        title.resize("#{(image_scale_factor * title.width).round}x")
        keyword.resize("#{(image_scale_factor * keyword.width).round}x") if keyword
        sum_width *= image_scale_factor
      end

      vertical_padding = vertical_frame_padding # assign padding to variable
      left_space = (background.width / 2.0 - sum_width / 2.0).round

      self.space_to_device += actual_font_size('title') + vertical_padding

      if title_below_image
        title_top = background.height - effective_text_height / 2 - title.height / 2
      else
        title_top = device_top(background) / 2 - title.height / 2
      end

      # First, put the keyword on top of the screenshot, if we have one
      if keyword
        background = background.composite(keyword, "png") do |c|
          c.compose("Over")
          c.geometry("+#{left_space}+#{title_top}")
        end

        left_space += keyword.width + (keyword_padding * image_scale_factor)
      end

      # Then, put the title on top of the screenshot next to the keyword
      background = background.composite(title, "png") do |c|
        c.compose("Over")
        c.geometry("+#{left_space}+#{title_top}")
      end
      background
    end

    def actual_font_size(key)
      font_size = @config[key.to_s]['font_size']
      return font_size if !font_size.nil? && font_size > 0

      font_scale_factor = @config['font_scale_factor'] || 0.1
      UI.user_error!("Parameter 'font_scale_factor' cannot be 0. Please provide a value larger than 0.0 (default = 0.1).") if font_scale_factor == 0.0
      [@image.width * font_scale_factor].max.round
    end

    # The space between the keyword and the title
    def keyword_padding
      (actual_font_size('keyword') / 3.0).round
    end

    # This will build up to 2 individual images with the title and optional keyword, which will then be added to the real image
    def build_text_images(max_width, max_height)
      words = [:keyword, :title].keep_if { |a| fetch_text(a) } # optional keyword/title
      words.reject! { |a| fetch_text(a).strip.empty? } # a blank text draws nothing, so it takes no space
      results = {}
      trim_boxes = {}
      top_vertical_trim_offset = Float::INFINITY # Init at a large value, as the code will search for a minimal value.
      bottom_vertical_trim_offset = 0
      empty_path = File.join(Frameit::ROOT, "lib/assets/empty.png")
      image_height = max_height # gets trimmed afterwards anyway, and on the iPad the `y` would get cut
      # Oversize as the text might be larger than the actual image
      full_canvas = [max_width * 5.0, image_height]

      texts = words.to_h do |key|
        current_font = font(key)
        text = fetch_text(key)
        UI.verbose("Using #{current_font} as font the #{key} of #{screenshot.path}") if current_font
        UI.verbose("Adding text '#{text}'")

        text.gsub!('\n', "\n")
        text.gsub!(/(?<!\\)(')/) { |s| "\\#{s}" } # escape unescaped apostrophes with a backslash
        [key, text]
      end

      # Finding the text on the full canvas takes most of the time, so try a canvas just large enough for it first
      small_canvas = text_canvas_for(texts, full_canvas)
      drawn = draw_texts(texts, small_canvas, empty_path) if small_canvas
      if drawn.nil? || drawn.values.any? { |_image, canvas_size, trimmed_size| reaches_canvas_edge?(canvas_size, trimmed_size) }
        drawn = draw_texts(texts, full_canvas, empty_path)
      end

      words.each do |key|
        text = texts[key]
        current_font = font(key)
        text_image, canvas_size, trimmed_size = drawn[key]

        if trimmed_size.include?("-")
          # Nothing to trim: keep the whole canvas, with an empty trim box at its far corner
          text_image = Frameit::Image.create(".png", false) do |tempfile|
            MiniMagick::Tool::Convert.new { |c| c << empty_path << "-resize" << "#{full_canvas[0]}x#{full_canvas[1]}!" << tempfile.path }
          end
          trimmed_size = "0x0+#{canvas_size.sub('x', '+')}"
        end

        results[key] = text_image

        # Create a Trimbox object from the string with syntax "<width>x<height>+<offset_x>+<offset_y>":
        trim_box = Frameit::Trimbox.new(trimmed_size)
        if trim_box.width == 0 && !text.strip.empty?
          UI.user_error!("The #{key} '#{text.gsub("\\'", "'")}' came out empty for '#{screenshot.path}': its font, #{current_font || "ImageMagick's default"}, may not have these characters. Set a font that has them, per language with `fonts`")
        end

        # Get the minimum top offset of the trim box:
        if trim_box.offset_y < top_vertical_trim_offset
          top_vertical_trim_offset = trim_box.offset_y
        end

        # Get the maximum bottom offset of the trim box, this is the top offset + height:
        if (trim_box.offset_y + trim_box.height) > bottom_vertical_trim_offset
          bottom_vertical_trim_offset = trim_box.offset_y + trim_box.height
        end

        # Store for the crop action:
        trim_boxes[key] = trim_box
      end

      # Pad the trimmed text images to the common top and bottom:
      words.each do |key|
        # Get matching trim box:
        trim_box = trim_boxes[key]
        next if trim_box.width == 0 # the whole canvas, as nothing was drawn

        trimmed_top = trim_box.offset_y
        trimmed_bottom = trim_box.offset_y + trim_box.height

        # Adjust the trim box based on top_vertical_trim_offset and bottom_vertical_trim_offset to maintain the text baseline:
        # Determine the trim area by maintaining the same vertical top offset based on the smallest value from all trim boxes (top_vertical_trim_offset).
        # When the vertical top offset is larger than the smallest vertical top offset, the trim box needs to be adjusted:
        if trim_box.offset_y > top_vertical_trim_offset
          # Increase the height of the trim box with the difference in vertical top offset:
          trim_box.height += trim_box.offset_y - top_vertical_trim_offset
          # Change the vertical top offset to match that of the others:
          trim_box.offset_y = top_vertical_trim_offset

          UI.verbose("Trim box for key \"#{key}\" is adjusted to align top: #{trim_box.json_string_format}")
        end

        # Check if the height needs to be adjusted to reach the bottom offset:
        if (trim_box.offset_y + trim_box.height) < bottom_vertical_trim_offset
          # Set the height of the trim box to the difference between vertical bottom and top offset:
          trim_box.height = bottom_vertical_trim_offset - trim_box.offset_y

          UI.verbose("Trim box for key \"#{key}\" is adjusted to align bottom: #{trim_box.json_string_format}")
        end

        # Add the transparent rows between the trimmed text and the adjusted trim box:
        pad_top = trimmed_top - trim_box.offset_y
        pad_bottom = (trim_box.offset_y + trim_box.height) - trimmed_bottom
        next if pad_top == 0 && pad_bottom == 0

        results[key].combine_options do |c|
          c.background("none")
          c.gravity("North").splice("0x#{pad_top}") if pad_top > 0
          c.gravity("South").splice("0x#{pad_bottom}") if pad_bottom > 0
        end
      end

      results
    rescue MiniMagick::Error => ex
      raise unless ex.message.include?("unable to read font `'")
      UI.user_error!("ImageMagick has no default font to draw the text for '#{screenshot.path}'. Set `font` for the title and keyword in Framefile.json")
    end

    # Draws each text on a canvas of the given size and trims it in one command, so the canvas is never written to disk.
    # The trimmed image keeps its offset on the canvas, which aligns the texts on a common baseline.
    # Returns { key => [image, canvas size, trimmed size and offset] }
    def draw_texts(texts, canvas, empty_path)
      texts.to_h do |key, text|
        current_font = font(key)
        interline_spacing = @config['interline_spacing']
        output = nil
        text_image = Frameit::Image.create(".png", false) do |tempfile|
          output = MiniMagick::Tool::Convert.new do |c|
            c << empty_path
            c.resize("#{canvas[0]}x#{canvas[1]}!") # `!` says it should ignore the ratio
            c.font(current_font) if current_font
            c.weight(@config[key.to_s]['font_weight']) if @config[key.to_s]['font_weight']
            c.gravity("Center")
            c.pointsize(actual_font_size(key))
            c.interline_spacing(interline_spacing) if interline_spacing
            c.fill(@config[key.to_s]['color'])
            c.draw("text 0,0 '#{text}'")
            c.format("%wx%h ").write("info:-")
            c.trim
            c.format("%wx%h%X%Y").write("info:-")
            c.repage.+
            c << tempfile.path
          end
        end
        [key, [text_image, *output.split]]
      end
    end

    # A canvas a few lines high and wide for the texts, or nil when it wouldn't be smaller than the full one.
    # Its sizes differ from the full canvas by even numbers, so the centered text lands on the same pixels.
    def text_canvas_for(texts, full_canvas)
      return nil if texts.empty? # both blank: draw_texts has nothing to draw
      return nil unless full_canvas.all? { |size| size == size.round }

      font_sizes = texts.keys.map { |key| actual_font_size(key) }
      lines = texts.values.map { |text| text.split("\n") }
      spacing = [@config['interline_spacing'].to_f, 0].max
      width = (lines.flatten.map(&:length).max.to_i * font_sizes.max * 1.2).ceil
      height = (lines.map(&:count).max * (font_sizes.max * 3 + spacing)).ceil

      canvas = [width, height].zip(full_canvas).map do |needed, full|
        full = full.round
        needed >= full ? full : needed + ((full - needed) % 2)
      end
      canvas == full_canvas.map(&:round) ? nil : canvas
    end

    # Whether the text may continue past the canvas, or nothing was drawn
    def reaches_canvas_edge?(canvas_size, trimmed_size)
      return true if trimmed_size.include?("-")

      canvas_width, canvas_height = canvas_size.split("x").map(&:to_i)
      width, height, x, y = trimmed_size.split(/[x+]/).map(&:to_i)
      x <= 0 || y <= 0 || x + width >= canvas_width || y + height >= canvas_height
    end

    # Fetches the title + keyword for this particular screenshot
    def fetch_text(type)
      UI.user_error!("Valid parameters :keyword, :title") unless [:keyword, :title].include?(type)

      # Try to get it from a keyword.strings or title.strings file
      strings_path = File.join(File.expand_path("../", screenshot.path), "#{type}.strings")
      strings_path = File.join(File.expand_path("../../", screenshot.path), "#{type}.strings") unless File.exist?(strings_path)
      strings_path = File.join(File.expand_path("../../../", screenshot.path), "#{type}.strings") unless File.exist?(strings_path)
      if File.exist?(strings_path)
        parsed = StringsParser.parse(strings_path)
        text_array = parsed.find { |k, v| screenshot.path.upcase.include?(k.upcase) }
        return text_array.last if text_array && text_array.last.length > 0 # Ignore empty string
      end

      UI.verbose("Falling back to text in Framefile.json as there was nothing specified in the #{type}.strings file")

      # No string files, fallback to Framefile config
      text = @config[type.to_s]['text'] if @config[type.to_s] && @config[type.to_s]['text'] && @config[type.to_s]['text'].length > 0 # Ignore empty string
      return text
    end

    def fetch_frame_color
      color = @config['frame']
      unless color.nil?
        Frameit::Color.constants.each do |c|
          constant = Frameit::Color.const_get(c)
          if color == constant.upcase.gsub(' ', '_')
            return constant
          end
        end
      end

      return nil
    end

    # The font we want to use
    def font(key)
      single_font = @config[key.to_s]['font']
      return single_font if single_font

      fonts = @config[key.to_s]['fonts']
      if fonts
        fonts.each do |font|
          if font['supported']
            font['supported'].each do |language|
              if screenshot.language == language
                return font["font"]
              end
            end
          else
            # No `supported` array, this will always be true
            UI.verbose("Found a font with no list of supported languages, using this now")
            return font["font"]
          end
        end
      end

      UI.verbose("No custom font specified for #{screenshot}, using the default one")
      return nil
    end
  end
end

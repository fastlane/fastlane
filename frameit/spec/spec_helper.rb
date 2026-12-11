def before_each_frameit
  # Frameit.config is module level state, normally set by the commands generator.
  # Screenshot#initialize reads it, so a spec that builds a Screenshot without
  # setting it depends on an earlier example having left one behind, and fails
  # with "undefined method '[]' for nil" when it runs first. Give every example
  # an empty one to start from; specs that need a populated config still set
  # their own, since example group hooks run after this one.
  Frameit.config = {}
end

# Stands in for ImageMagick. MiniMagick runs every command through MiniMagick::Tool,
# so the tool's name tells `mogrify` (the changes to a MiniMagick::Image) from `convert`.
def stub_imagemagick(mogrify: ->(_tool) { '' }, convert: ->(_tool) { '' })
  allow_any_instance_of(MiniMagick::Tool).to receive(:call) do |tool|
    (tool.name == "mogrify" ? mogrify : convert).call(tool)
  end
end

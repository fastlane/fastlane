describe Frameit::Screenshot do
  describe "language" do
    before { Frameit.config = {} }

    it "is the folder of an iOS screenshot" do
      screenshot = Frameit::Screenshot.new('./frameit/spec/fixtures/editor/apostrophes.png', Frameit::Color::BLACK, {}, Frameit::Platform::IOS)
      expect(screenshot.language).to eq('editor')
    end

    it "is the language folder of an Android screenshot, above images/<type>Screenshots" do
      screenshot = Frameit::Screenshot.new('./frameit/spec/fixtures/editor/android/en-US/images/phoneScreenshots/screen1.png', Frameit::Color::BLACK, {}, Frameit::Platform::IOS)
      expect(screenshot.language).to eq('en-US')
    end
  end
end

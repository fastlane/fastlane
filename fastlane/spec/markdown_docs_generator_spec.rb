require 'fastlane/documentation/markdown_docs_generator'

describe Fastlane::MarkdownDocsGenerator do
  it "lists only the actions that get a page, not local actions" do
    stub_const("Fastlane::Actions::SpecLocalAction", Class.new(Fastlane::Action) do
      def self.description
        "An action defined outside fastlane"
      end

      def self.category
        :misc
      end
    end)

    listed = described_class.new.categories.values.flat_map(&:values)

    expect(listed).to include(Fastlane::Actions::GymAction)
    expect(listed).not_to include(Fastlane::Actions::SpecLocalAction)
  end
end

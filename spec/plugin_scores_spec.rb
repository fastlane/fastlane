require_relative '../internal/docs/plugin_scores'

describe Fastlane::Internal::Docs::PluginScores::FastlaneActionFileParser do
  describe 'parsing' do
    it "parses single line action's description" do
      action_file = './spec/fixtures/plugin_scores/single_line_description_action.rb'
      actions = Fastlane::Internal::Docs::PluginScores::FastlaneActionFileParser.new.parse_file(File.expand_path(action_file))
      expect(actions.length).to equal(1)
      expect(actions.first.description).to match('This is single line description.') if actions.length == 1
    end

    it "parses multi line action's description" do
      action_file = './spec/fixtures/plugin_scores/multi_line_description_action.rb'
      actions = Fastlane::Internal::Docs::PluginScores::FastlaneActionFileParser.new.parse_file(File.expand_path(action_file))
      expect(actions.length).to equal(1)
      expect(actions.first.description).to match('This is multi line description.') if actions.length == 1
    end
  end
end

describe Fastlane::Internal::Docs::PluginScores::FastlanePluginScore do
  describe ".github_page?" do
    it "accepts a github.com repository" do
      expect(described_class.github_page?("https://github.com/fastlane/fastlane")).to be(true)
    end

    it "rejects hosts that only start with github.com" do
      expect(described_class.github_page?("https://github.com.evil.example/fastlane/fastlane")).to be(false)
      expect(described_class.github_page?("https://github.company.example/fastlane/fastlane")).to be(false)
    end

    it "rejects non https and unparsable homepages" do
      expect(described_class.github_page?("http://github.com/fastlane/fastlane")).to be(false)
      expect(described_class.github_page?("not a url")).to be(false)
      expect(described_class.github_page?(nil)).to be(false)
    end
  end

  let(:api_url) { "https://api.github.com/repos/fastlane/fastlane-plugin-example" }

  def plugin_hash(overrides = {})
    {
      "name" => "fastlane-plugin-example",
      "downloads" => 0,
      "info" => "An example plugin",
      "homepage_uri" => "https://example.com/fastlane-plugin-example",
      "version" => "1.0.0",
      "licenses" => ["MIT"],
      "sha" => "abc123"
    }.merge(overrides)
  end

  def build_score(hash, cache: nil)
    Dir.mktmpdir("plugin-scores") do |tmp|
      cache_path = File.join(tmp, "cache.yml")
      File.write(cache_path, cache.to_yaml) if cache
      FastlaneSpec::Env.with_env_values("FL_GITHUB_RELEASE_API_BEARER" => "token") do
        yield(described_class.new(hash, cache_path), cache_path)
      end
    end
  end

  describe ".escape" do
    it "keeps plain text and turns everything else into character references" do
      expect(described_class.escape("Upload dSYMs to example.com (v2)")).to eq("Upload dSYMs to example.com (v2)")
      expect(described_class.escape("<img src=x onerror=alert(1)>")).to eq("&#60;img src=x onerror=alert(1)&#62;")
      expect(described_class.escape('a" onmouseover="x')).to eq("a&#34; onmouseover=&#34;x")
      expect(described_class.escape("[x](javascript:alert(1))")).to eq("&#91;x&#93;(javascript:alert(1))")
      expect(described_class.escape("{!secrets.md!}")).to eq("&#123;&#33;secrets.md&#33;&#125;")
      expect(described_class.escape("&lt;")).to eq("&#38;lt;")
    end

    it "puts the text on one line, so it cannot leave the block it is rendered in" do
      expect(described_class.escape(" one\n\ntwo\t three ")).to eq("one two three")
      expect(described_class.escape(nil)).to eq("")
    end
  end

  describe "#homepage_link" do
    it "keeps an http(s) homepage" do
      build_score(plugin_hash("homepage_uri" => "https://example.com/plugin?a=1&b=2")) do |score|
        expect(score.homepage_link).to eq("https://example.com/plugin?a=1&#38;b=2")
      end
      build_score(plugin_hash("homepage_uri" => "http://example.com/plugin")) do |score|
        expect(score.homepage_link).to eq("http://example.com/plugin")
      end
    end

    it "links to RubyGems for any other homepage" do
      ["javascript:alert(1)", "data:text/html,x", "https://", "not a url", "", nil].each do |homepage|
        build_score(plugin_hash("homepage_uri" => homepage)) do |score|
          expect(score.homepage_link).to eq("https://rubygems.org/gems/fastlane-plugin-example")
        end
      end
    end
  end

  describe "rendering" do
    def render(score)
      require "erb"
      @plugin = score
      ERB.new(File.read("fastlane/assets/render_plugin.md.erb"), trim_mode: '-').result(binding)
    end

    it "renders plugin metadata as text" do
      payload = "<img src=x onerror=alert(1)>\n\n[x](javascript:alert(1)) {!secrets.md!}"
      hash = plugin_hash(
        "name" => "fastlane-plugin-\"><script>",
        "info" => payload,
        "authors" => payload,
        "homepage_uri" => "javascript:alert(1)"
      )
      build_score(hash) do |score|
        action = Fastlane::Internal::Docs::PluginScores::FastlanePluginAction
        score.data[:actions] = [action.new(name: payload, category: payload, description: payload)]
        rendered = render(score)

        expect(rendered).not_to include("<img", "<script", "[x]", "{!", 'href="javascript')
        expect(rendered.lines.grep(/onerror/)).to all(match(/\A(> |\s*<td>(<strong>)?|<p class="via-text">via )&#60;img src=x onerror=alert\(1\)&#62; &#91;x&#93;\(javascript:alert\(1\)\) &#123;&#33;secrets.md&#33;&#125;(<|$)/))
        expect(rendered.scan('href="https://rubygems.org/gems/fastlane-plugin-&#34;&#62;&#60;script&#62;"').count).to eq(2)
      end
    end

    it "renders an ordinary plugin as before" do
      build_score(plugin_hash("authors" => "Jane Doe, John Doe")) do |score|
        rendered = render(score)

        expect(rendered).to include('<h3 id="example"><a href="https://example.com/fastlane-plugin-example" target="_blank"><code>example</code></a></h3>')
        expect(rendered).to include('<p class="via-text">via Jane Doe, John Doe</p>')
        expect(rendered).to include("\n> An example plugin\n")
      end
    end
  end

  describe "#log_score" do
    it "gives the points once per order of magnitude, without a cap" do
      build_score(plugin_hash) do |score|
        expect(score.log_score(0, 30)).to eq(0)
        expect(score.log_score(9, 30)).to eq(30)
        expect(score.log_score(999, 30)).to eq(90)
        expect(score.log_score(9_999_999, 40)).to eq(280)
      end
    end

    it "treats negative and missing counts as zero" do
      build_score(plugin_hash) do |score|
        expect(score.log_score(-5, 30)).to eq(0)
        expect(score.log_score(nil, 30)).to eq(0)
      end
    end

    it "counts downloads per 1,000 for the downloads rating" do
      build_score(plugin_hash("downloads" => 999)) do |score|
        expect(score.data[:ratings][:downloads]).to eq(0)
      end
      build_score(plugin_hash("downloads" => 1_000_000)) do |score|
        expect(score.data[:ratings][:downloads]).to eq(120)
      end
    end
  end

  describe "#recently_updated_score" do
    it "rewards a commit in the last year, less for the last two years" do
      build_score(plugin_hash) do |score|
        expect(score.recently_updated_score(Date.today - 10)).to eq(40)
        expect(score.recently_updated_score(Date.today - 400)).to eq(20)
        expect(score.recently_updated_score(Date.today - 800)).to eq(0)
        expect(score.recently_updated_score(nil)).to eq(0)
      end
    end
  end

  describe "public GitHub repo rating" do
    it "does not rate a plugin without a GitHub homepage" do
      build_score(plugin_hash) do |score|
        expect(score.data[:public_github_repo]).to be_nil
        expect(score.data[:ratings][:public_github_repo]).to eq(0)
      end
    end

    context "with a cached GitHub plugin" do
      let(:hash) { plugin_hash("homepage_uri" => "https://github.com/fastlane/fastlane-plugin-example") }

      def cache_entry(extra = {})
        { "fastlane-plugin-example" => { sha: "abc123", cache_version: described_class::CACHE_VERSION, initial_commit: Date.new(2020, 1, 1) }.merge(extra) }
      end

      it "rewards a cached public repo" do
        build_score(hash, cache: cache_entry(public_github_repo: true)) do |score|
          expect(score.data[:public_github_repo]).to be(true)
          expect(score.data[:ratings][:public_github_repo]).to eq(20)
        end
      end

      it "scores cached GitHub stats per order of magnitude" do
        stats = { github_stars: 99, github_forks: 9, github_contributors: 9, github_subscribers: 9, last_commit: Date.today - 10 }
        build_score(hash, cache: cache_entry(stats)) do |score|
          expect(score.data[:ratings]).to include(stars: 60, forks: 30, contributors: 30, subscribers: 20, recently_updated: 40, archived: 0)
        end
      end

      it "penalizes a cached archived repo, without a recency bonus" do
        build_score(hash, cache: cache_entry(github_archived: true, last_commit: Date.today - 10)) do |score|
          expect(score.data[:ratings]).to include(archived: -100, recently_updated: 0)
          expect(score.color_to_use).to eq("999999")
        end
      end

      it "penalizes a cached private or missing repo" do
        build_score(hash, cache: cache_entry(public_github_repo: false)) do |score|
          expect(score.data[:ratings][:public_github_repo]).to eq(-50)
        end
      end

      it "refetches a plugin cached by an older cache version" do
        expect_any_instance_of(described_class).to receive(:append_git_data)
        expect_any_instance_of(described_class).to receive(:append_github_data)

        build_score(hash, cache: cache_entry(cache_version: nil, public_github_repo: false)) { |score| }
      end

      it "refetches a plugin cached before cache versions existed" do
        old_entry = cache_entry
        old_entry["fastlane-plugin-example"].delete(:cache_version)
        expect_any_instance_of(described_class).to receive(:append_git_data)
        expect_any_instance_of(described_class).to receive(:append_github_data)

        build_score(hash, cache: old_entry) { |score| }
      end
    end

    describe "#append_github_data" do
      let(:contributors_url) { "#{api_url}/contributors?per_page=1&anon=1" }

      def fetch_github_data(homepage: "https://github.com/fastlane/fastlane-plugin-example/")
        build_score(plugin_hash) do |score|
          score.homepage = homepage
          score.cache[score.name] = { github_stars: 99, github_contributors: 3 }
          allow(score).to receive(:puts)
          score.append_github_data
          yield(score)
        end
      end

      def stub_repo(private: false, archived: false)
        stub_request(:get, api_url).to_return(status: 200, body: { "private" => private, "archived" => archived, "stargazers_count" => 7 }.to_json)
      end

      def stub_contributors(**response)
        stub_request(:get, contributors_url).to_return(**response)
      end

      it "marks a public repo" do
        stub_repo
        stub_contributors(status: 200, body: [{}].to_json)

        fetch_github_data do |score|
          expect(score.data[:public_github_repo]).to be(true)
          expect(score.cache[score.name][:public_github_repo]).to be(true)
          expect(score.data[:github_stars]).to eq(7)
          expect(score.data[:github_archived]).to be(false)
        end
      end

      it "sends the token as a Bearer, which GitHub App tokens need" do
        stub_repo
        stub_contributors(status: 200, body: [{}].to_json)

        fetch_github_data do |score|
          expect(a_request(:get, api_url).with(headers: { "Authorization" => "Bearer token" })).to have_been_made
        end
      end

      it "marks an archived repo" do
        stub_repo(archived: true)
        stub_contributors(status: 200, body: [{}].to_json)

        fetch_github_data do |score|
          expect(score.data[:github_archived]).to be(true)
          expect(score.cache[score.name][:github_archived]).to be(true)
        end
      end

      it "marks a private repo as not public" do
        stub_repo(private: true)
        stub_contributors(status: 200, body: [{}].to_json)

        fetch_github_data do |score|
          expect(score.data[:public_github_repo]).to be(false)
          expect(score.cache[score.name][:public_github_repo]).to be(false)
        end
      end

      it "marks a missing repo as not public and clears its cached stats" do
        stub_request(:get, api_url).to_return(status: 404, body: { "message" => "Not Found" }.to_json)

        fetch_github_data do |score|
          expect(score.data[:public_github_repo]).to be(false)
          expect(score.cache[score.name]).to include(public_github_repo: false, github_stars: 0, github_contributors: 0)
          expect(a_request(:get, contributors_url)).not_to have_been_made
        end
      end

      it "drops a trailing .git from the homepage" do
        stub_repo
        stub_contributors(status: 200, body: [{}].to_json)

        fetch_github_data(homepage: "https://github.com/fastlane/fastlane-plugin-example.git") do |score|
          expect(score.data[:public_github_repo]).to be(true)
        end
      end

      it "raises instead of caching a rate limited response" do
        stub_request(:get, api_url).to_return(status: 403, body: { "message" => "API rate limit exceeded" }.to_json)

        expect { fetch_github_data { |score| } }.to raise_error(/GitHub returned 403/)
      end

      it "raises on a 403 with no rate limit left" do
        stub_repo
        stub_contributors(status: 403, body: "{}", headers: { "X-RateLimit-Remaining" => "0" })

        expect { fetch_github_data { |score| } }.to raise_error(/GitHub returned 403/)
      end

      it "raises on a secondary rate limit, which sends Retry-After" do
        stub_repo
        stub_contributors(status: 403, body: "{}", headers: { "Retry-After" => "60" })

        expect { fetch_github_data { |score| } }.to raise_error(/GitHub returned 403/)
      end

      it "raises on a bad token instead of skipping every plugin" do
        stub_request(:get, api_url).to_return(status: 401, body: { "message" => "Bad credentials" }.to_json)

        expect { fetch_github_data { |score| } }.to raise_error(/GitHub returned 401 .* - Bad credentials/)
      end

      it "raises on a 429" do
        stub_repo
        stub_contributors(status: 429, body: "{}")

        expect { fetch_github_data { |score| } }.to raise_error(/GitHub returned 429/)
      end

      it "raises on a server error" do
        stub_request(:get, api_url).to_return(status: 502, body: "Bad Gateway")

        expect { fetch_github_data { |score| } }.to raise_error(/GitHub returned 502/)
      end

      it "skips a repo GitHub refuses, keeping its cached stats and fetching it again next time" do
        stub_repo
        stub_contributors(status: 403, body: { "message" => "Resource not accessible by integration" }.to_json)

        fetch_github_data do |score|
          expect(score.data).to include(github_stars: 99, github_contributors: 3)
          expect(score.cache[score.name]).to include(github_stars: 99, github_contributors: 3)
          expect(score.cache[score.name]).not_to have_key(:cache_version)
        end
      end

      it "skips a refused repo before fetching its contributors" do
        stub_request(:get, api_url).to_return(status: 451, body: { "message" => "Repository access blocked" }.to_json)

        fetch_github_data do |score|
          expect(score.data[:github_stars]).to eq(99)
          expect(a_request(:get, contributors_url)).not_to have_been_made
        end
      end

      it "logs GitHub's message and headers when it skips a repo" do
        stub_repo
        stub_contributors(status: 403,
                          body: { "message" => "Resource not accessible by integration" }.to_json,
                          headers: { "X-RateLimit-Remaining" => "4800", "X-Accepted-GitHub-Permissions" => "metadata=read" })

        fetch_github_data do |score|
          expect(score).to have_received(:puts).with(
            "Skipping GitHub data for #{score.name}: GitHub returned 403 for #{api_url}/contributors - " \
            "Resource not accessible by integration - x-ratelimit-remaining: 4800, x-accepted-github-permissions: metadata=read"
          )
        end
      end

      it "includes a body that is not JSON in the error" do
        stub_request(:get, api_url).to_return(status: 502, body: "<html>bad gateway</html>")

        expect { fetch_github_data { |score| } }.to raise_error(%r{GitHub returned 502 .* - <html>bad gateway</html>})
      end

      it "counts contributors from the last page link" do
        stub_repo
        link = '<https://api.github.com/repositories/1/contributors?per_page=1&anon=1&page=2>; rel="next", ' \
               '<https://api.github.com/repositories/1/contributors?per_page=1&anon=1&page=49>; rel="last"'
        stub_contributors(status: 200, body: [{}].to_json, headers: { "Link" => link })

        fetch_github_data do |score|
          expect(score.data[:github_contributors]).to eq(49)
          expect(score.cache[score.name][:github_contributors]).to eq(49)
        end
      end

      it "counts contributors when page comes before per_page in the link" do
        stub_repo
        link = '<https://api.github.com/repositories/1/contributors?page=2&per_page=1>; rel="next", ' \
               '<https://api.github.com/repositories/1/contributors?page=49&per_page=1>; rel="last"'
        stub_contributors(status: 200, body: [{}].to_json, headers: { "Link" => link })

        fetch_github_data do |score|
          expect(score.data[:github_contributors]).to eq(49)
        end
      end

      it "counts a single contributor without a page link" do
        stub_repo
        stub_contributors(status: 200, body: [{ "type" => "Anonymous" }].to_json)

        fetch_github_data do |score|
          expect(score.data[:github_contributors]).to eq(1)
        end
      end

      it "counts no contributors for a repo without commits" do
        stub_repo
        stub_contributors(status: 204, body: "")

        fetch_github_data do |score|
          expect(score.data[:github_contributors]).to eq(0)
        end
      end
    end
  end
end

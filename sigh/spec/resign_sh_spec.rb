require "open3"
require "tempfile"
require "openssl"
require "plist"
require "shellwords"

describe "resign.sh" do
  RESIGN_SH_PATH = File.expand_path("../lib/assets/resign.sh", File.dirname(__FILE__))

  before(:all) do
    skip("resign.sh not found") unless File.exist?(RESIGN_SH_PATH)
    @resign_sh_content = File.read(RESIGN_SH_PATH)
  end

  before(:each) do
    skip("Tests require bash") if Gem.win_platform?
  end

  # Extract a bash function definition from resign.sh by counting brace depth
  def extract_function(content, func_name)
    lines = content.lines
    start_idx = lines.index { |l| l.match?(/^\s*function\s+#{Regexp.escape(func_name)}\b/) }
    raise "Function '#{func_name}' not found in resign.sh" unless start_idx

    depth = 0
    end_idx = nil
    lines[start_idx..].each_with_index do |line, i|
      depth += line.count('{') - line.count('}')
      if depth <= 0 && i > 0
        end_idx = start_idx + i
        break
      end
    end
    raise "Could not find end of function '#{func_name}'" unless end_idx

    lines[start_idx..end_idx].join
  end

  # Run a bash script and return [stdout, stderr, status]
  def run_bash(script)
    Open3.capture3("bash", "-c", script)
  end

  # A provisioning profile: the plist, signed as CMS by a throwaway self-signed certificate.
  def signed_profile(plist)
    key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=Test Profile Signing")
    cert.public_key = key.public_key
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 3600
    cert.sign(key, OpenSSL::Digest.new("SHA256"))
    OpenSSL::PKCS7.sign(cert, key, plist, [], OpenSSL::PKCS7::BINARY).to_der
  end

  # Stubs `security`, which logs its arguments and fails, and `xcodebuild`, and signs ad hoc ("-"), so no keychain is used.
  def resign_ipa(dir, input: "ipa", args: [])
    bin = File.join(dir, "bin")
    FileUtils.mkdir_p(bin)
    File.write(File.join(bin, "xcodebuild"), "#!/bin/bash\necho 'Xcode 16.0'\n")
    File.write(File.join(bin, "security"), "#!/bin/bash\necho \"$*\" >> '#{File.join(dir, 'security.log')}'\nexit 1\n")
    FileUtils.chmod(0o755, Dir[File.join(bin, "*")])
    File.binwrite(File.join(dir, "new.mobileprovision"), signed_profile('<plist version="1.0"><dict><key>Entitlements</key><dict><key>application-identifier</key><string>ABCDE12345.com.example.test</string><key>com.apple.developer.team-identifier</key><string>ABCDE12345</string></dict></dict></plist>'))

    app = File.join(dir, "content", "Payload", "Test.app")
    FileUtils.mkdir_p(app)
    File.write(File.join(app, "Info.plist"), '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.example.test</string><key>CFBundleExecutable</key><string>Test</string></dict></plist>')
    FileUtils.cp("/usr/bin/true", File.join(app, "Test"))
    yield(app)
    original = app
    if input == "ipa"
      content = File.join(dir, "content")
      expect(system("zip", "-qry", "../test.ipa", *Dir.children(content), chdir: content)).to be(true)
      original = File.join(dir, "test.ipa")
    end

    work = File.join(dir, "work")
    FileUtils.mkdir_p(work)
    env = { "PATH" => "#{bin}:#{ENV.fetch('PATH')}" }
    Open3.capture3(env, "bash", RESIGN_SH_PATH, original, "-", "-p", File.join(dir, "new.mobileprovision"), *args, File.join(dir, "resigned.ipa"), chdir: work)
  end

  describe "decode_provision" do
    before(:each) do
      skip("/usr/bin/openssl required") unless File.executable?("/usr/bin/openssl")
      @func = extract_function(@resign_sh_content, "decode_provision")
    end

    def decode(path)
      run_bash("#{@func}\ndecode_provision #{path.shellescape}")
    end

    it "prints the plist inside the profile, and nothing on stderr" do
      Dir.mktmpdir do |dir|
        plist = '<plist version="1.0"><dict><key>Name</key><string>Test</string></dict></plist>'
        path = File.join(dir, "test.mobileprovision")
        File.binwrite(path, signed_profile(plist))

        stdout, stderr, status = decode(path)

        expect(status.success?).to be(true)
        expect(stdout).to eq(plist)
        expect(stderr).to eq("")
      end
    end

    it "decodes a profile whose signature does not match its content, as `security cms -D` does" do
      stdout, _, status = decode(File.expand_path("../../match/spec/fixtures/test.provisionprofile", __dir__))

      expect(status.success?).to be(true)
      expect(stdout).to include("<key>UUID</key>")
    end

    it "fails on a file that is not a profile" do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "not.mobileprovision")
        File.write(path, "not a profile")

        stdout, stderr, status = decode(path)

        expect(status.success?).to be(false)
        expect(stdout).to eq("")
        expect(stderr).not_to eq("")
      end
    end
  end

  # ─── Group A: does_bundle_id_match ────────────────────────────────────
  describe "does_bundle_id_match" do
    before(:all) do
      skip("resign.sh not found") unless File.exist?(RESIGN_SH_PATH)
      @func = extract_function(@resign_sh_content, "does_bundle_id_match")
    end

    def check_match(pattern, bundle_id, mode = nil)
      script = <<~BASH
        #{@func}
        does_bundle_id_match "#{pattern}" "#{bundle_id}" #{mode ? "\"#{mode}\"" : '""'}
        echo $?
      BASH
      stdout, = run_bash(script)
      stdout.strip.split("\n").last.to_i
    end

    it "matches exact bundle IDs" do
      expect(check_match("com.example.app", "com.example.app")).to eq(0)
    end

    it "does not match different bundle IDs" do
      expect(check_match("com.example.app", "com.example.other")).to eq(1)
    end

    it "matches universal wildcard '*' to any bundle ID" do
      expect(check_match("*", "com.example.app")).to eq(0)
    end

    it "matches suffix wildcard 'com.example.*'" do
      expect(check_match("com.example.*", "com.example.app")).to eq(0)
    end

    it "does not match wildcard when prefix differs" do
      expect(check_match("com.example.*", "com.other.app")).to eq(1)
    end

    it "STRICT mode disables suffix wildcard" do
      expect(check_match("com.example.*", "com.example.app", "STRICT")).to eq(1)
    end

    it "STRICT mode disables universal wildcard" do
      expect(check_match("*", "com.example.app", "STRICT")).to eq(1)
    end

    it "STRICT mode still allows exact match" do
      expect(check_match("com.example.app", "com.example.app", "STRICT")).to eq(0)
    end

    it "matches middle wildcard 'com.*.app'" do
      expect(check_match("com.*.app", "com.example.app")).to eq(0)
    end

    it "wildcard matches nested bundle IDs" do
      expect(check_match("com.example.*", "com.example.app.ext")).to eq(0)
    end

    it "does not match when candidate has extra suffix" do
      expect(check_match("com.example.app", "com.example.app2")).to eq(1)
    end

    it "does not match when candidate is shorter" do
      expect(check_match("com.example.app", "com.example.ap")).to eq(1)
    end

    it "treats dots as literal characters" do
      expect(check_match("com.example.*", "comXexampleXapp")).to eq(1)
    end
  end

  # ─── Group B: provision_for_bundle_id ─────────────────────────────────
  describe "provision_for_bundle_id" do
    before(:all) do
      skip("resign.sh not found") unless File.exist?(RESIGN_SH_PATH)
      @match_func = extract_function(@resign_sh_content, "does_bundle_id_match")
      @provision_func = extract_function(@resign_sh_content, "provision_for_bundle_id")
    end

    def find_provision(provisions, bundle_id, mode = nil)
      provisions_bash = provisions.map { |k, v| "\"#{k}=#{v}\"" }.join(" ")
      script = <<~BASH
        #{@match_func}
        #{@provision_func}
        PROVISIONS_BY_ID=(#{provisions_bash})
        provision_for_bundle_id "#{bundle_id}" #{mode ? "\"#{mode}\"" : '""'}
      BASH
      stdout, = run_bash(script)
      stdout.strip
    end

    it "returns provision path for exact match" do
      provisions = { "com.example.app" => "/path/to/profile.mobileprovision" }
      expect(find_provision(provisions, "com.example.app")).to eq("/path/to/profile.mobileprovision")
    end

    it "returns empty string when no match" do
      provisions = { "com.example.app" => "/path/to/profile.mobileprovision" }
      expect(find_provision(provisions, "com.other.app")).to eq("")
    end

    it "wildcard provision matches any bundle ID" do
      provisions = { "*" => "/path/to/wildcard.mobileprovision" }
      expect(find_provision(provisions, "com.anything.here")).to eq("/path/to/wildcard.mobileprovision")
    end

    it "STRICT mode prevents wildcard match" do
      provisions = { "*" => "/path/to/wildcard.mobileprovision" }
      expect(find_provision(provisions, "com.anything.here", "STRICT")).to eq("")
    end

    it "returns first match when multiple provisions exist" do
      provisions = {
        "com.example.*" => "/path/to/first.mobileprovision",
        "com.example.app" => "/path/to/second.mobileprovision"
      }
      expect(find_provision(provisions, "com.example.app")).to eq("/path/to/first.mobileprovision")
    end
  end

  describe "entitlements_for_bundle_id" do
    before(:all) do
      skip("resign.sh not found") unless File.exist?(RESIGN_SH_PATH)
      @match_func = extract_function(@resign_sh_content, "does_bundle_id_match")
      @entitlements_func = extract_function(@resign_sh_content, "entitlements_for_bundle_id")
    end

    def find_entitlements(entitlements, bundle_id)
      entitlements_bash = entitlements.map { |k, v| "\"#{k}=#{v}\"" }.join(" ")
      script = <<~BASH
        #{@match_func}
        #{@entitlements_func}
        ENTITLEMENTS_BY_ID=(#{entitlements_bash})
        entitlements_for_bundle_id "#{bundle_id}"
      BASH
      stdout, = run_bash(script)
      stdout.strip
    end

    it "returns the entitlements file given for the bundle identifier" do
      entitlements = { "com.example.app" => "/path/app.entitlements", "com.example.app.ext" => "/path/ext.entitlements" }
      expect(find_entitlements(entitlements, "com.example.app.ext")).to eq("/path/ext.entitlements")
    end

    it "returns an empty string when none was given for it, so the default applies" do
      expect(find_entitlements({ "com.example.app" => "/path/app.entitlements" }, "com.example.app.ext")).to eq("")
    end
  end

  # ─── Group C: Bundle ID replacement sed ───────────────────────────────
  # resign.sh uses BSD sed's `-i .bak` syntax which only works on macOS
  describe "bundle ID replacement sed" do
    before(:each) do
      skip("BSD sed required (macOS only)") unless RUBY_PLATFORM.include?("darwin")
    end

    def run_sed_replacement(input_xml, old_id, new_id, old_team_id = "TEAM", new_team_id = "TEAM")
      Dir.mktmpdir do |dir|
        file_path = File.join(dir, "entitlements.plist")
        File.write(file_path, input_xml)
        script = <<~BASH
          OLD_BUNDLE_ID="#{old_id}"
          NEW_BUNDLE_ID="#{new_id}"
          OLD_TEAM_ID="#{old_team_id}"
          NEW_TEAM_ID="#{new_team_id}"
          ESCAPED_OLD_BUNDLE_ID="${OLD_BUNDLE_ID//./\\\\.}"
          if [ -n "$OLD_TEAM_ID" ] && [ -n "$NEW_TEAM_ID" ]; then
              /usr/bin/sed -i .bak "s!<string>${OLD_TEAM_ID}\\.${ESCAPED_OLD_BUNDLE_ID}</string>!<string>${NEW_TEAM_ID}.${NEW_BUNDLE_ID}</string>!g" "#{file_path}"
          fi
          /usr/bin/sed -i .bak "s!<string>group\\.${ESCAPED_OLD_BUNDLE_ID}</string>!<string>group.${NEW_BUNDLE_ID}</string>!g" "#{file_path}"
          /usr/bin/sed -i .bak "s!<string>${ESCAPED_OLD_BUNDLE_ID}</string>!<string>${NEW_BUNDLE_ID}</string>!g" "#{file_path}"
          cat "#{file_path}"
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true), "sed command failed"
        stdout
      end
    end

    it "replaces bundle ID before </string> tag" do
      input = "<string>AB1GP98Q19.com.old.app</string>"
      result = run_sed_replacement(input, "com.old.app", "com.new.app", "AB1GP98Q19", "AB1GP98Q19")
      expect(result.strip).to eq("<string>AB1GP98Q19.com.new.app</string>")
    end

    it "replaces multiple occurrences" do
      input = <<~XML
        <string>TEAM.com.old.app</string>
        <string>group.com.old.app</string>
        <string>com.old.app</string>
      XML
      result = run_sed_replacement(input, "com.old.app", "com.new.app", "TEAM", "TEAM")
      expect(result).to include("<string>TEAM.com.new.app</string>")
      expect(result).to include("<string>group.com.new.app</string>")
      expect(result).to include("<string>com.new.app</string>")
    end

    it "only replaces before </string> tag, not </key>" do
      input = <<~XML
        <key>com.old.app</key>
        <string>TEAM.com.old.app</string>
      XML
      result = run_sed_replacement(input, "com.old.app", "com.new.app", "TEAM", "TEAM")
      expect(result).to include("<key>com.old.app</key>")
      expect(result).to include("<string>TEAM.com.new.app</string>")
    end

    it "preserves team ID prefix" do
      input = "<string>TEAMIDPREF.com.old.app</string>"
      result = run_sed_replacement(input, "com.old.app", "com.new.app", "TEAMIDPREF", "TEAMIDPREF")
      expect(result.strip).to eq("<string>TEAMIDPREF.com.new.app</string>")
    end

    it "replaces app group entries" do
      input = "<string>group.com.old.app</string>"
      result = run_sed_replacement(input, "com.old.app", "com.new.app")
      expect(result.strip).to eq("<string>group.com.new.app</string>")
    end

    it "replaces un-prefixed bundle ID entries" do
      input = "<string>com.old.app</string>"
      result = run_sed_replacement(input, "com.old.app", "com.new.app")
      expect(result.strip).to eq("<string>com.new.app</string>")
    end

    it "does not match partial IDs with extra suffix" do
      input = <<~XML
        <string>TEAM.com.old.app.extra</string>
        <string>TEAM.com.old.app</string>
      XML
      result = run_sed_replacement(input, "com.old.app", "com.new.app", "TEAM", "TEAM")
      expect(result).to include("<string>TEAM.com.old.app.extra</string>")
      expect(result).to include("<string>TEAM.com.new.app</string>")
    end

    it "does not match unescaped dots in bundle ID regex" do
      input = "<string>comXoldXapp</string>"
      result = run_sed_replacement(input, "com.old.app", "com.new.app")
      expect(result.strip).to eq("<string>comXoldXapp</string>")
    end

    it "handles multi-component bundle IDs" do
      input = "<string>TEAM.com.example.my.app</string>"
      result = run_sed_replacement(input, "com.example.my.app", "com.newco.other.app", "TEAM", "TEAM")
      expect(result.strip).to eq("<string>TEAM.com.newco.other.app</string>")
    end

    it "does not duplicate prefix when new bundle ID has old bundle ID as suffix (issue #30167)" do
      input = <<~XML
        <string>NEWTEAM.enterprise.com.old.app</string>
        <string>OLDTEAM.com.old.app</string>
        <string>group.enterprise.com.old.app</string>
        <string>group.com.old.app</string>
        <string>com.old.app</string>
      XML
      result = run_sed_replacement(input, "com.old.app", "enterprise.com.old.app", "OLDTEAM", "NEWTEAM")
      expect(result).to include("<string>NEWTEAM.enterprise.com.old.app</string>")
      expect(result).not_to include("<string>NEWTEAM.enterprise.enterprise.com.old.app</string>")
      expect(result).to include("<string>group.enterprise.com.old.app</string>")
      expect(result).not_to include("<string>group.enterprise.enterprise.com.old.app</string>")
      expect(result).to include("<string>enterprise.com.old.app</string>")
    end

    it "handles same-team resign with prefixed bundle ID (issue #30167)" do
      input = <<~XML
        <string>TEAMID.enterprise.com.old.app</string>
        <string>TEAMID.com.old.app</string>
        <string>group.enterprise.com.old.app</string>
        <string>group.com.old.app</string>
        <string>com.old.app</string>
      XML
      result = run_sed_replacement(input, "com.old.app", "enterprise.com.old.app", "TEAMID", "TEAMID")
      expect(result).to include("<string>TEAMID.enterprise.com.old.app</string>")
      expect(result).not_to include("<string>TEAMID.enterprise.enterprise.com.old.app</string>")
      expect(result).to include("<string>group.enterprise.com.old.app</string>")
      expect(result).not_to include("<string>group.enterprise.enterprise.com.old.app</string>")
      expect(result).to include("<string>enterprise.com.old.app</string>")
    end
  end

  # ─── Group D: Entitlements sed patterns ───────────────────────────────
  # These tests use BSD sed syntax from resign.sh which only runs on macOS
  describe "entitlements sed patterns" do
    before(:each) do
      skip("BSD sed required (macOS only)") unless RUBY_PLATFORM.include?("darwin")
    end

    describe "plist wrapper stripping" do
      it "extracts content between <plist> tags" do
        input = '<?xml version="1.0"?><plist version="1.0"><array><string>value</string></array></plist>'
        script = <<~BASH
          echo '#{input}' | tr -d '\\n' | /usr/bin/sed -e 's,.*<plist[^>]*>\\(.*\\)</plist>,\\1,g'
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true)
        expect(stdout.strip).to eq("<array><string>value</string></array>")
      end

      it "handles plist with attributes" do
        input = '<?xml version="1.0"?><plist version="1.0"><dict><key>k</key></dict></plist>'
        script = <<~BASH
          echo '#{input}' | tr -d '\\n' | /usr/bin/sed -e 's,.*<plist[^>]*>\\(.*\\)</plist>,\\1,g'
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true)
        expect(stdout.strip).to eq("<dict><key>k</key></dict>")
      end
    end

    describe "APP_ID replacement" do
      it "replaces old app ID with new app ID" do
        script = <<~BASH
          OLD_APP_ID="AB123.com.old.app"
          NEW_APP_ID="CD456.com.new.app"
          echo "<string>AB123.com.old.app</string>" | /usr/bin/sed -e "s/$OLD_APP_ID/$NEW_APP_ID/g"
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true)
        expect(stdout.strip).to eq("<string>CD456.com.new.app</string>")
      end

      it "replaces multiple occurrences of app ID" do
        script = <<~BASH
          OLD_APP_ID="AB123.com.old.app"
          NEW_APP_ID="CD456.com.new.app"
          echo "<string>AB123.com.old.app</string><string>AB123.com.old.app</string>" | /usr/bin/sed -e "s/$OLD_APP_ID/$NEW_APP_ID/g"
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true)
        expect(stdout.strip).to eq("<string>CD456.com.new.app</string><string>CD456.com.new.app</string>")
      end
    end

    describe "TEAM_ID replacement" do
      it "replaces old team ID with new team ID" do
        script = <<~BASH
          OLD_TEAM_ID="OLDTEAM123"
          NEW_TEAM_ID="NEWTEAM456"
          echo "<string>OLDTEAM123.com.example.app</string>" | /usr/bin/sed -e "s/$OLD_TEAM_ID/$NEW_TEAM_ID/g"
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true)
        expect(stdout.strip).to eq("<string>NEWTEAM456.com.example.app</string>")
      end
    end

    describe "iCloud environment extraction" do
      it "extracts value from <string> tags" do
        script = <<~BASH
          echo "<string>Production</string>" | /usr/bin/sed -e 's,<string>\\(.*\\)</string>,\\1,g'
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true)
        expect(stdout.strip).to eq("Production")
      end

      it "extracts Development environment" do
        script = <<~BASH
          echo "<string>Development</string>" | /usr/bin/sed -e 's,<string>\\(.*\\)</string>,\\1,g'
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true)
        expect(stdout.strip).to eq("Development")
      end
    end

    describe "dot escaping for plutil key paths" do
      it "escapes dots in key path" do
        script = <<~BASH
          echo "com.apple.security.application-groups" | /usr/bin/sed -e 's/\\./\\\\\\./g'
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true)
        expect(stdout.strip).to eq('com\.apple\.security\.application-groups')
      end

      it "does not escape hyphens" do
        script = <<~BASH
          echo "com.apple.developer.icloud-container-identifiers" | /usr/bin/sed -e 's/\\./\\\\\\./g'
        BASH
        stdout, _, status = run_bash(script)
        expect(status.success?).to be(true)
        expect(stdout.strip).to eq('com\.apple\.developer\.icloud-container-identifiers')
      end
    end
  end

  # ─── Group E: symbolic links in the ipa ───────────────────────────────
  describe "symbolic links in the ipa" do
    before(:each) do
      skip("PlistBuddy and codesign required (macOS only)") unless RUBY_PLATFORM.include?("darwin")
    end

    it "stops when a link points outside the ipa and leaves its target unchanged" do
      Dir.mktmpdir do |outside|
        sentinel = File.join(outside, "sentinel.mobileprovision")
        File.write(sentinel, "unchanged")
        Dir.mktmpdir do |dir|
          _, stderr, status = resign_ipa(dir) do |app|
            File.symlink(sentinel, File.join(app, "embedded.mobileprovision"))
          end

          expect(status.success?).to be(false)
          # Since macOS 26.7.2, unzip refuses to create the link, before resign.sh's own check runs
          expect(stderr).to include("'Payload/Test.app/embedded.mobileprovision' is a symbolic link to '#{sentinel}'").or(include("symlink error: Permission denied"))
          expect(File.read(sentinel)).to eq("unchanged")
        end
      end
    end

    it "stops when a link in an app points outside it and leaves its target unchanged" do
      Dir.mktmpdir do |outside|
        sentinel = File.join(outside, "sentinel.mobileprovision")
        File.write(sentinel, "unchanged")
        Dir.mktmpdir do |dir|
          _, stderr, status = resign_ipa(dir, input: "app") do |app|
            File.symlink(sentinel, File.join(app, "embedded.mobileprovision"))
          end

          expect(status.success?).to be(false)
          expect(stderr).to include("'Payload/Test.app/embedded.mobileprovision' is a symbolic link to '#{sentinel}'")
          expect(File.read(sentinel)).to eq("unchanged")
        end
      end
    end

    it "keeps links that stay inside the app" do
      Dir.mktmpdir do |dir|
        _, stderr, status = resign_ipa(dir) do |app|
          FileUtils.mkdir_p(File.join(app, "Assets", "A"))
          File.write(File.join(app, "Assets", "A", "file"), "content")
          File.symlink("A", File.join(app, "Assets", "Current"))
        end

        expect(status.success?).to be(true), stderr
        listing, = Open3.capture2("zipinfo", File.join(dir, "resigned.ipa"), "Payload/Test.app/Assets/Current")
        expect(listing).to start_with("l")
      end
    end

    it "decodes the profiles without `security cms`, which imports certificates into the default keychain" do
      Dir.mktmpdir do |dir|
        # --use-app-entitlements also decodes the app's old embedded profile.
        stdout, stderr, status = resign_ipa(dir, args: ["--use-app-entitlements"]) do |app|
          File.binwrite(File.join(app, "embedded.mobileprovision"), signed_profile('<plist version="1.0"><dict><key>TeamIdentifier</key><array><string>OLDTEAM123</string></array></dict></plist>'))
        end

        expect(status.success?).to be(true), stderr
        # Printed further down the --use-app-entitlements branch, so the old embedded profile was decoded.
        expect(stdout + stderr).to include("WARNING: Changing team while resigning")
        security_calls = File.exist?(File.join(dir, "security.log")) ? File.read(File.join(dir, "security.log")) : ""
        expect(security_calls).not_to include("cms")
      end
    end
  end

  describe "--use-app-entitlements with App Groups" do
    before(:each) do
      skip("PlistBuddy and codesign required (macOS only)") unless RUBY_PLATFORM.include?("darwin")
    end

    def prepare_bundle(bundle, profile_path, groups)
      info = Plist.parse_xml(File.join(bundle, "Info.plist"))
      old_id = info.fetch("CFBundleIdentifier")
      new_id = old_id.sub("com.example.test", "com.example.new")
      team = "ABCDE12345"
      group_key = "com.apple.security.application-groups"
      profile = { "application-identifier" => "#{team}.#{new_id}", "com.apple.developer.team-identifier" => team }
      profile[group_key] = groups if groups
      File.binwrite(profile_path, signed_profile({ "Entitlements" => profile }.to_plist))
      File.binwrite(File.join(bundle, "embedded.mobileprovision"), signed_profile({ "TeamIdentifier" => [team] }.to_plist))

      original = { "application-identifier" => "#{team}.#{old_id}", group_key => ["group.legacy"], "keychain-access-groups" => ["#{team}.#{old_id}"] }
      path = "#{profile_path}.entitlements"
      File.write(path, original.to_plist)
      expect(system("codesign", "-f", "-s", "-", "--entitlements", path, File.join(bundle, info.fetch("CFBundleExecutable")))).to be(true)
    end

    def signed_entitlements(dir, bundle)
      signed, stderr, status = Open3.capture3("codesign", "-d", "--entitlements", "-", "--xml", File.join(dir, "out", "Payload", bundle))
      expect(status.success?).to be(true), stderr
      Plist.parse_xml(signed)
    end

    it "uses each new profile's exact groups when the app and extension stay on the same team" do
      Dir.mktmpdir do |dir|
        widget_profile = File.join(dir, "widget.mobileprovision")
        # A shared group can still match the old bundle ID after the bundle ID changes.
        app_groups = ["group.com.example.test", "group.shared"]
        widget_groups = ["group.shared", "group.widget"]
        _, stderr, status = resign_ipa(dir, args: ["--use-app-entitlements", "-p", "com.example.test.widget=#{widget_profile}"]) do |app|
          widget = File.join(app, "PlugIns", "Widget.appex")
          FileUtils.mkdir_p(widget)
          File.write(File.join(widget, "Info.plist"), { "CFBundleIdentifier" => "com.example.test.widget", "CFBundleExecutable" => "Widget" }.to_plist)
          FileUtils.cp("/usr/bin/true", File.join(widget, "Widget"))
          prepare_bundle(widget, widget_profile, widget_groups)
          prepare_bundle(app, File.join(dir, "new.mobileprovision"), app_groups)
        end
        expect(status.success?).to be(true), stderr
        expect(system("unzip", "-q", File.join(dir, "resigned.ipa"), "-d", File.join(dir, "out"))).to be(true)
        app = signed_entitlements(dir, "Test.app")
        widget = signed_entitlements(dir, "Test.app/PlugIns/Widget.appex")
        expect(app["com.apple.security.application-groups"]).to eq(app_groups)
        expect(widget["com.apple.security.application-groups"]).to eq(widget_groups)
        expect(app["keychain-access-groups"]).to eq(["ABCDE12345.com.example.new"])
      end
    end

    it "drops the app's groups when the new profile has no App Groups entitlement" do
      Dir.mktmpdir do |dir|
        _, stderr, status = resign_ipa(dir, args: ["--use-app-entitlements"]) do |app|
          prepare_bundle(app, File.join(dir, "new.mobileprovision"), nil)
        end
        expect(status.success?).to be(true), stderr
        expect(stderr).to include("WARNING: The app uses the App Group 'group.legacy', which is not in the new provisioning profile: the re-signed app will not have it")
        expect(system("unzip", "-q", File.join(dir, "resigned.ipa"), "-d", File.join(dir, "out"))).to be(true)
        expect(signed_entitlements(dir, "Test.app")).not_to have_key("com.apple.security.application-groups")
      end
    end
  end

  # ─── Group F: one entitlements file for the app and its extensions ────
  describe "-e with an app extension" do
    before(:each) do
      skip("PlistBuddy and codesign required (macOS only)") unless RUBY_PLATFORM.include?("darwin")
    end

    # Resigns an app with a widget extension, `-e entitlements` and a profile for each, and returns the application-identifier each was signed with
    def signed_application_identifiers(dir, entitlements, widget_prefix)
      widget_profile = File.join(dir, "widget.mobileprovision")
      File.binwrite(widget_profile, signed_profile("<plist version=\"1.0\"><dict><key>Entitlements</key><dict><key>application-identifier</key><string>#{widget_prefix}.com.example.test.widget</string><key>com.apple.developer.team-identifier</key><string>ABCDE12345</string></dict></dict></plist>"))

      _, stderr, status = resign_ipa(dir, args: ["-p", "com.example.test.widget=#{widget_profile}", "-e", entitlements]) do |app|
        widget = File.join(app, "PlugIns", "Widget.appex")
        FileUtils.mkdir_p(widget)
        File.write(File.join(widget, "Info.plist"), '<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.example.test.widget</string><key>CFBundleExecutable</key><string>Widget</string></dict></plist>')
        FileUtils.cp("/usr/bin/true", File.join(widget, "Widget"))
      end
      expect(status.success?).to be(true), stderr

      out = File.join(dir, "out")
      expect(system("unzip", "-q", File.join(dir, "resigned.ipa"), "-d", out)).to be(true)
      %w(Test.app Test.app/PlugIns/Widget.appex).to_h do |bundle|
        signed, = Open3.capture2("codesign", "-d", "--entitlements", "-", "--xml", File.join(out, "Payload", bundle))
        [bundle, signed[%r{<key>application-identifier</key>\s*<string>([^<]*)</string>}, 1]]
      end
    end

    let(:entitlements_plist) { '<plist version="1.0"><dict><key>application-identifier</key><string>ABCDE12345.com.example.test</string><key>com.apple.developer.team-identifier</key><string>ABCDE12345</string></dict></plist>' }

    it "signs the extension with its own application-identifier, not the app's, and leaves the file unchanged" do
      Dir.mktmpdir do |dir|
        entitlements = File.join(dir, "app.entitlements")
        File.write(entitlements, entitlements_plist)

        expect(signed_application_identifiers(dir, entitlements, "ABCDE12345")).to eq("Test.app" => "ABCDE12345.com.example.test", "Test.app/PlugIns/Widget.appex" => "ABCDE12345.com.example.test.widget")
        expect(File.read(entitlements)).to eq(entitlements_plist)
      end
    end

    it "takes the prefix from the profile's App ID, which can differ from the team for older App IDs" do
      Dir.mktmpdir do |dir|
        entitlements = File.join(dir, "app.entitlements")
        File.write(entitlements, entitlements_plist)

        expect(signed_application_identifiers(dir, entitlements, "PPPPPPPPPP")["Test.app/PlugIns/Widget.appex"]).to eq("PPPPPPPPPP.com.example.test.widget")
      end
    end

    it "leaves none of its temporary files in the ipa" do
      Dir.mktmpdir do |dir|
        entitlements = File.join(dir, "app.entitlements")
        File.write(entitlements, entitlements_plist)

        signed_application_identifiers(dir, entitlements, "ABCDE12345")
        entries, = Open3.capture2("zipinfo", "-1", File.join(dir, "resigned.ipa"))
        expect(entries.lines.map(&:chomp).reject { |entry| entry.start_with?("Payload/") }).to eq([])
      end
    end
  end

  # ─── Group G: what the ipa holds next to Payload/ ─────────────────────
  describe "entries next to Payload/" do
    before(:each) do
      skip("PlistBuddy and codesign required (macOS only)") unless RUBY_PLATFORM.include?("darwin")
    end

    # Two are named like files resign.sh works with
    let(:files) { { "profile.plist" => "input", "oldInfo.plist" => "input", "SwiftSupport/iphoneos/libswiftCore.dylib" => "input" } }

    def entries_next_to_payload(ipa)
      entries, = Open3.capture2("zipinfo", "-1", ipa)
      entries.lines.map(&:chomp).reject { |entry| entry.start_with?("Payload/") }.sort
    end

    { "the profile's entitlements" => [], "--use-app-entitlements" => ["--use-app-entitlements"], "-e" => ["-e"] }.each do |name, args|
      it "keeps the input's, unchanged, and adds none, with #{name}" do
        Dir.mktmpdir do |dir|
          entitlements = File.join(dir, "app.entitlements")
          File.write(entitlements, '<plist version="1.0"><dict><key>application-identifier</key><string>ABCDE12345.com.example.test</string><key>com.apple.developer.team-identifier</key><string>ABCDE12345</string></dict></plist>')
          _, stderr, status = resign_ipa(dir, args: args == ["-e"] ? ["-e", entitlements] : args) do |app|
            File.binwrite(File.join(app, "embedded.mobileprovision"), signed_profile('<plist version="1.0"><dict><key>TeamIdentifier</key><array><string>ABCDE12345</string></array></dict></plist>'))
            files.each do |path, content|
              path = File.join(app, "..", "..", path)
              FileUtils.mkdir_p(File.dirname(path))
              File.write(path, content)
            end
          end

          expect(status.success?).to be(true), stderr
          resigned = File.join(dir, "resigned.ipa")
          expect(entries_next_to_payload(resigned)).to eq(entries_next_to_payload(File.join(dir, "test.ipa")))
          expect(files.keys.to_h { |path| [path, Open3.capture2("unzip", "-p", resigned, path).first] }).to eq(files)
        end
      end
    end
  end
end

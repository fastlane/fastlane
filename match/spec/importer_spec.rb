describe Match do
  describe Match::Runner do
    let(:fake_storage) { +"fake_storage" }
    let(:keychain) { 'login.keychain' }
    let(:mock_cert) { double }
    let(:cert_path) { "./match/spec/fixtures/test.cer" }
    let(:p12_path) { "./match/spec/fixtures/test.p12" }
    let(:ios_profile_path) { "./match/spec/fixtures/test.mobileprovision" }
    let(:osx_profile_path) { "./match/spec/fixtures/test.provisionprofile" }
    let(:values) { test_values }
    let(:config) { FastlaneCore::Configuration.create(Match::Options.available_options, values) }

    def test_values
      {
        app_identifier: "tools.fastlane.app",
        type: "appstore",
        git_url: "https://github.com/fastlane/fastlane/tree/master/certificates",
        shallow_clone: true,
        username: "flapple@something.com"
      }
    end

    def developer_id_test_values
      {
        app_identifier: "tools.fastlane.app",
        type: "developer_id",
        git_url: "https://github.com/fastlane/fastlane/tree/master/certificates",
        shallow_clone: true,
        username: "flapple@something.com"
      }
    end

    before do
      allow(mock_cert).to receive(:id).and_return("123456789")
      allow(mock_cert).to receive(:certificate_content).and_return(Base64.strict_encode64(File.binread(cert_path)))

      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with('MATCH_KEYCHAIN_NAME').and_return(keychain)
      allow(ENV).to receive(:[]).with('MATCH_KEYCHAIN_PASSWORD').and_return(nil)

      allow(ENV).to receive(:[]).with('MATCH_PASSWORD').and_return("test")

      ENV.delete('FASTLANE_TEAM_ID')
      ENV.delete('FASTLANE_TEAM_NAME')
    end

    it "imports a .cert, .p12 and .mobileprovision (iOS provision) into the match repo" do
      repo_dir = Dir.mktmpdir
      setup_fake_storage(repo_dir, config)

      expect(Spaceship::ConnectAPI).to receive(:login)
      expect(Spaceship::ConnectAPI::Certificate).to receive(:all).with(
        filter: {
          certificateType: [
            Spaceship::ConnectAPI::Certificate::CertificateType::IOS_DISTRIBUTION,
            Spaceship::ConnectAPI::Certificate::CertificateType::MAC_APP_DISTRIBUTION,
            Spaceship::ConnectAPI::Certificate::CertificateType::DISTRIBUTION
          ].join(',')
        }
      ).and_return([mock_cert])
      expect(fake_storage).to receive(:save_changes!).with(
        files_to_commit: [
          File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.cer"),
          File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.p12"),
          File.join(repo_dir, "profiles", "appstore", "AppStore_tools.fastlane.app.mobileprovision")
        ]
      )

      expect(fake_storage).to receive(:clear_changes)

      Match::Importer.new.import_cert(config, cert_path: cert_path, p12_path: p12_path, profile_path: ios_profile_path)
    end

    it "imports a .cert, .p12 and .provisionprofile (osx provision) into the match repo" do
      repo_dir = Dir.mktmpdir
      setup_fake_storage(repo_dir, config)

      expect(Spaceship::ConnectAPI).to receive(:login)
      expect(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([mock_cert])
      expect(fake_storage).to receive(:save_changes!).with(
        files_to_commit: [
          File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.cer"),
          File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.p12"),
          File.join(repo_dir, "profiles", "appstore", "AppStore_tools.fastlane.app.provisionprofile")
        ]
      )

      expect(fake_storage).to receive(:clear_changes)

      Match::Importer.new.import_cert(config, cert_path: cert_path, p12_path: p12_path, profile_path: osx_profile_path)
    end

    it "imports a .cert and .p12 without profile into the match repo (backwards compatibility)" do
      repo_dir = Dir.mktmpdir
      setup_fake_storage(repo_dir, config)

      expect(UI).to receive(:input).and_return("")
      expect(Spaceship::ConnectAPI).to receive(:login)
      expect(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([mock_cert])
      expect(fake_storage).to receive(:save_changes!).with(
        files_to_commit: [
          File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.cer"),
          File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.p12")
        ]
      )

      expect(fake_storage).to receive(:clear_changes)

      Match::Importer.new.import_cert(config, cert_path: cert_path, p12_path: p12_path)
    end

    it "imports a .mobileprovision (iOS provision) into the match repo without a .cert and .p12" do
      repo_dir = Dir.mktmpdir
      setup_fake_storage(repo_dir, config)

      # UI will prompt 2x for cert/key which we are not providing
      expect(UI).to receive(:input).and_return("")
      expect(UI).to receive(:input).and_return("")

      # because no cert/key provided ConnectAPI operations will be skipped
      expect(Spaceship::ConnectAPI).not_to receive(:login)
      expect(Spaceship::ConnectAPI::Certificate).not_to receive(:all)
      expect(fake_storage).to receive(:save_changes!).with(
        files_to_commit: [
          File.join(repo_dir, "profiles", "appstore", "AppStore_tools.fastlane.app.mobileprovision")
        ]
      )

      expect(fake_storage).to receive(:clear_changes)

      Match::Importer.new.import_cert(config, cert_path: nil, p12_path: nil, profile_path: ios_profile_path)
    end

    it "imports a .provisionprofile (osx provision) into the match repo without a .cert and .p12" do
      repo_dir = Dir.mktmpdir
      setup_fake_storage(repo_dir, config)

      # UI will prompt 2x for cert/key which we are not providing
      expect(UI).to receive(:input).and_return("")
      expect(UI).to receive(:input).and_return("")

      # because no cert/key provided ConnectAPI operations will be skipped
      expect(Spaceship::ConnectAPI).not_to receive(:login)
      expect(Spaceship::ConnectAPI::Certificate).not_to receive(:all)
      expect(fake_storage).to receive(:save_changes!).with(
        files_to_commit: [
          File.join(repo_dir, "profiles", "appstore", "AppStore_tools.fastlane.app.provisionprofile")
        ]
      )

      expect(fake_storage).to receive(:clear_changes)

      Match::Importer.new.import_cert(config, cert_path: nil, p12_path: nil, profile_path: osx_profile_path)
    end

    context "with the paths given as options" do
      it "imports a .cert, .p12 and .mobileprovision without prompting" do
        config[:import_certificate_file_path] = cert_path
        config[:import_certificate_private_key_file_path] = p12_path
        config[:import_provisioning_profile_file_path] = ios_profile_path

        repo_dir = Dir.mktmpdir
        setup_fake_storage(repo_dir, config)

        expect(UI).not_to receive(:input)
        expect(Spaceship::ConnectAPI).to receive(:login)
        expect(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([mock_cert])
        expect(fake_storage).to receive(:save_changes!).with(
          files_to_commit: [
            File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.cer"),
            File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.p12"),
            File.join(repo_dir, "profiles", "appstore", "AppStore_tools.fastlane.app.mobileprovision")
          ]
        )
        expect(fake_storage).to receive(:clear_changes)

        Match::Importer.new.import_cert(config)
      end

      it "imports a .cert and .p12 without prompting for a profile" do
        config[:import_certificate_file_path] = cert_path
        config[:import_certificate_private_key_file_path] = p12_path

        repo_dir = Dir.mktmpdir
        setup_fake_storage(repo_dir, config)

        expect(UI).not_to receive(:input)
        expect(Spaceship::ConnectAPI).to receive(:login)
        expect(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([mock_cert])
        expect(fake_storage).to receive(:save_changes!).with(
          files_to_commit: [
            File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.cer"),
            File.join(repo_dir, "certs", "distribution", "#{mock_cert.id}.p12")
          ]
        )
        expect(fake_storage).to receive(:clear_changes)

        Match::Importer.new.import_cert(config)
      end

      it "imports a .provisionprofile alone without prompting or logging in" do
        config[:import_provisioning_profile_file_path] = osx_profile_path

        repo_dir = Dir.mktmpdir
        setup_fake_storage(repo_dir, config)

        expect(UI).not_to receive(:input)
        expect(Spaceship::ConnectAPI).not_to receive(:login)
        expect(Spaceship::ConnectAPI::Certificate).not_to receive(:all)
        expect(fake_storage).to receive(:save_changes!).with(
          files_to_commit: [
            File.join(repo_dir, "profiles", "appstore", "AppStore_tools.fastlane.app.provisionprofile")
          ]
        )
        expect(fake_storage).to receive(:clear_changes)

        Match::Importer.new.import_cert(config)
      end

      it "fails on a .cer and .p12 path that does not exist instead of importing the profile alone" do
        config[:import_certificate_file_path] = "./match/spec/fixtures/missing.cer"
        config[:import_certificate_private_key_file_path] = "./match/spec/fixtures/missing.p12"
        config[:import_provisioning_profile_file_path] = ios_profile_path

        expect(Match::Storage).not_to receive(:from_params)

        expect do
          Match::Importer.new.import_cert(config)
        end.to raise_error(FastlaneCore::Interface::FastlaneError, "Certificate does not exist at path: ./match/spec/fixtures/missing.cer")
      end

      it "fails on a profile path that does not exist" do
        config[:import_certificate_file_path] = cert_path
        config[:import_certificate_private_key_file_path] = p12_path
        config[:import_provisioning_profile_file_path] = "./match/spec/fixtures/missing.mobileprovision"

        expect(Match::Storage).not_to receive(:from_params)

        expect do
          Match::Importer.new.import_cert(config)
        end.to raise_error(FastlaneCore::Interface::FastlaneError, "Provisioning profile does not exist at path: ./match/spec/fixtures/missing.mobileprovision")
      end
    end

    it "imports a .cert and .p12 when the type is set to developer_id" do
      repo_dir = Dir.mktmpdir
      developer_id_config = FastlaneCore::Configuration.create(Match::Options.available_options, developer_id_test_values)

      setup_fake_storage(repo_dir, developer_id_config)

      expect(UI).to receive(:input).and_return("")
      expect(Spaceship::ConnectAPI).to receive(:login)
      expect(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([mock_cert])
      expect(fake_storage).to receive(:save_changes!).with(
        files_to_commit: [
          File.join(repo_dir, "certs", "developer_id_application", "#{mock_cert.id}.cer"),
          File.join(repo_dir, "certs", "developer_id_application", "#{mock_cert.id}.p12")
        ]
      )

      expect(fake_storage).to receive(:clear_changes)

      Match::Importer.new.import_cert(developer_id_config, cert_path: cert_path, p12_path: p12_path)
    end

    it "filters only IOS_DISTRIBUTION certificates when the type is set to enterprise" do
      config[:type] = "enterprise"

      Dir.mktmpdir do |repo_dir|
        setup_fake_storage(repo_dir, config)

        expect(UI).to receive(:input).and_return("")
        expect(Spaceship::ConnectAPI).to receive(:login)
        expect(Spaceship::ConnectAPI::Certificate).to receive(:all).with(
          filter: {
            certificateType: Spaceship::ConnectAPI::Certificate::CertificateType::IOS_DISTRIBUTION
          }
        ).and_return([mock_cert])
        expect(fake_storage).to receive(:save_changes!).with(
          files_to_commit: [
            File.join(repo_dir, "certs", "enterprise", "#{mock_cert.id}.cer"),
            File.join(repo_dir, "certs", "enterprise", "#{mock_cert.id}.p12")
          ]
        )
        expect(fake_storage).to receive(:clear_changes)

        Match::Importer.new.import_cert(config, cert_path: cert_path, p12_path: p12_path)
      end
    end

    def setup_fake_storage(repo_dir, config)
      expect(Match::Storage::GitStorage).to receive(:configure).with({
        git_url: config[:git_url],
        shallow_clone: true,
        skip_docs: false,
        git_branch: "master",
        git_full_name: nil,
        git_user_email: nil,
        git_private_key: nil,
        git_basic_authorization: nil,
        git_bearer_authorization: nil,
        clone_branch_directly: false,
        type: config[:type],
        platform: config[:platform]
      }).and_return(fake_storage)

      expect(fake_storage).to receive(:download).and_return(nil)
      allow(fake_storage).to receive(:working_directory).and_return(repo_dir)
      allow(fake_storage).to receive(:prefixed_working_directory).and_return(repo_dir)
    end
  end
end

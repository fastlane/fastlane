describe Match do
  describe Match::Nuke do
    def nuke_with_certificates(certificate_id: "1111111111")
      nuke = Match::Nuke.new
      nuke.params = {
        force: true,
        certificate_id: certificate_id
      }

      selected_cert = double("selected_cert", id: "1111111111")
      other_cert = double("other_cert", id: "2222222222")
      selected_profile = double("selected_profile", certificates: [selected_cert], profile_content: Base64.encode64("selected profile"))
      other_profile = double("other_profile", certificates: [other_cert], profile_content: Base64.encode64("other profile"))

      nuke.certs = [selected_cert, other_cert]
      nuke.profiles = [selected_profile, other_profile]
      nuke.files = [
        "/tmp/certs/distribution/1111111111.cer",
        "/tmp/certs/distribution/2222222222.cer",
        "/tmp/certs/distribution/1111111111.p12",
        "/tmp/certs/distribution/2222222222.p12",
        "/tmp/profiles/appstore/selected.mobileprovision",
        "/tmp/profiles/appstore/other.mobileprovision"
      ]

      allow(FastlaneCore::ProvisioningProfile).to receive(:uuid) do |path|
        case path
        when /selected\.mobileprovision$/
          "selected-profile-uuid"
        when /other\.mobileprovision$/
          "other-profile-uuid"
        else
          File.read(path) == "selected profile" ? "selected-profile-uuid" : "other-profile-uuid"
        end
      end

      nuke
    end

    before do
      allow(Spaceship::ConnectAPI).to receive(:login).and_return(nil)
      allow(Spaceship::ConnectAPI).to receive(:client).and_return(+"client")
      allow(Spaceship::ConnectAPI.client).to receive(:in_house?).and_return(false)
      allow(Spaceship::ConnectAPI.client).to receive(:portal_team_id).and_return(nil)

      stub_const('ENV', { "MATCH_PASSWORD" => '2"QAHg@v(Qp{=*n^' })
    end

    it "deletes decrypted files at the end", requires_security: true do
      git_url = "https://github.com/fastlane/fastlane/tree/master/certificates"
      values = {
        app_identifier: "tools.fastlane.app",
        type: "appstore",
        git_url: git_url,
        shallow_clone: true,
        username: "flapple@something.com"
      }

      config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
      repo_dir = Dir.mktmpdir

      fake_storage = +"fake_storage"
      expect(Match::Storage::GitStorage).to receive(:configure).with({
        git_url: git_url,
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

      allow(fake_storage).to receive(:download)
      allow(fake_storage).to receive(:working_directory).and_return(repo_dir)

      nuke = Match::Nuke.new

      allow(nuke).to receive(:prepare_list)
      allow(nuke).to receive(:filter_by_cert)
      allow(nuke).to receive(:print_tables)

      allow(nuke).to receive(:certs).and_return([])
      allow(nuke).to receive(:profiles).and_return([])
      allow(nuke).to receive(:files).and_return([])

      expect(fake_storage).to receive(:clear_changes)

      nuke.run(config, type: config[:type])
    end

    it "uses certificate_id to filter certificates, profiles, and files when force is enabled" do
      nuke = nuke_with_certificates

      nuke.filter_by_cert

      expected_files = [
        "/tmp/certs/distribution/1111111111.cer",
        "/tmp/certs/distribution/1111111111.p12",
        "/tmp/profiles/appstore/selected.mobileprovision"
      ]

      expect(nuke.certs.map(&:id)).to eq(["1111111111"])
      expect(nuke.profiles.map { |profile| profile.certificates.first.id }).to eq(["1111111111"])
      expect(nuke.files).to eq(expected_files)
    end

    it "raises an explicit error when certificate_id does not match a fetched certificate" do
      nuke = nuke_with_certificates(certificate_id: "3333333333")

      expect do
        nuke.filter_by_cert
      end.to raise_error(FastlaneCore::Interface::FastlaneError, "No certificate found for certificate_id '3333333333'")
    end

    describe "skip_confirmation" do
      it "honors skip_confirmation: true in filter_by_cert" do
        nuke = Match::Nuke.new
        nuke.params = {
          skip_confirmation: true
        }
        cert = double("cert", id: "123", name: "cert", expiration_date: "2026-05-09T09:41:00+00:00")
        allow(cert).to receive(:class).and_return(double("class", split: ["Spaceship", "Certificate"]))
        nuke.certs = [cert, cert] # Need at least 2 to trigger the selection logic

        expect(UI).not_to receive(:confirm)

        # We need to mock Terminal::Table because filter_by_cert uses it
        allow(Terminal::Table).to receive(:new).and_return("table")

        nuke.filter_by_cert
      end

      it "honors skip_confirmation: true in run method" do
        values = {
          app_identifier: "tools.fastlane.app",
          type: "appstore",
          git_url: "https://github.com/fastlane/fastlane",
          username: "flapple@something.com",
          skip_confirmation: true
        }
        config = FastlaneCore::Configuration.create(Match::Options.available_options, values)

        nuke = Match::Nuke.new

        allow(nuke).to receive(:spaceship_login)
        allow(Match::Storage).to receive(:from_params).and_return(double("storage", download: nil, working_directory: "/tmp", clear_changes: nil))
        allow(Match::Encryption).to receive(:for_storage_mode).and_return(nil)
        allow(nuke).to receive(:prepare_list)
        allow(nuke).to receive(:filter_by_cert)
        allow(nuke).to receive(:print_tables)
        allow(nuke).to receive(:nuke_it_now!)

        # Mock certs/profiles/files to be non-empty
        nuke.certs = [double("cert")]
        nuke.profiles = [double("profile")]
        nuke.files = [double("file")]

        expect(UI).not_to receive(:confirm).with("Do you really want to nuke everything listed above?")

        nuke.run(config, type: config[:type])
      end

      it "honors skip_confirmation: true in spaceship_login" do
        nuke = Match::Nuke.new
        nuke.params = {
          skip_confirmation: true,
          username: "user",
          team_id: "team"
        }
        nuke.type = "enterprise"

        client = double("client", in_house?: true)
        allow(Spaceship::ConnectAPI).to receive(:client).and_return(client)
        allow(Spaceship::ConnectAPI).to receive(:login)

        expect(UI).not_to receive(:confirm)

        nuke.spaceship_login
      end
    end

    describe "confirmation prompt" do
      before do
        allow(Match::Storage).to receive(:from_params).and_return(double("storage", download: nil, working_directory: "/tmp", clear_changes: nil))
        allow(Match::Encryption).to receive(:for_storage_mode).and_return(nil)
        allow(UI).to receive(:error)
        allow(UI).to receive(:confirm).and_return(false)
      end

      def run_until_declined(**values)
        params = FastlaneCore::Configuration.create(Match::Options.available_options, {
          type: "appstore",
          git_url: "https://github.com/fastlane/fastlane",
          username: "flapple@something.com"
        }.merge(values))
        nuke = Match::Nuke.new
        allow(nuke).to receive(:prepare_list) do
          nuke.certs = [double("cert")]
          nuke.profiles = [double("profile")]
          nuke.files = []
        end
        allow(nuke).to receive(:filter_by_cert)
        allow(nuke).to receive(:print_tables)
        expect(nuke).not_to receive(:nuke_it_now!)
        nuke.run(params, type: params[:type])
      end

      it "says the certificates are revoked and the profiles deleted on the Apple Developer Portal" do
        expect(UI).to receive(:error).with("The certificates listed above will be revoked and the provisioning profiles deleted on the Apple Developer Portal,")
        run_until_declined
      end

      it "says the profiles are still deleted on the Apple Developer Portal with safe_remove_certs" do
        expect(UI).to receive(:error).with("The provisioning profiles listed above will be deleted from the Apple Developer Portal and from match storage;")
        expect(UI).to receive(:error).with("the certificates will be removed from match storage without being revoked.")
        run_until_declined(safe_remove_certs: true)
      end
    end

    describe "on an Enterprise account" do
      let(:storage) { double("storage", download: nil, working_directory: "/tmp", clear_changes: nil) }

      before do
        allow(Spaceship::ConnectAPI::Token).to receive(:from).and_return(nil)
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
        allow(Spaceship::ConnectAPI.client).to receive(:in_house?).and_return(true)
        allow(Match::Storage).to receive(:from_params).and_return(storage)
        allow(Match::Encryption).to receive(:for_storage_mode).and_return(nil)
        allow(FastlaneCore::PrintTable).to receive(:print_values)
        allow(UI).to receive(:error)
      end

      def config(type, **values)
        FastlaneCore::Configuration.create(Match::Options.available_options, {
          type: type,
          git_url: "https://github.com/fastlane/fastlane",
          username: "flapple@something.com"
        }.merge(values))
      end

      def run_like_the_action(params)
        Match::Nuke.new.run(params, type: Match.cert_type_sym(params[:type]))
      end

      it "asks before nuking from the match_nuke action, and stops when declined" do
        expect(UI).to receive(:error).with("By nuking your account's enterprise, all your in-house apps will stop working!")
        expect(UI).to receive(:confirm).with("Do you really want to nuke your Enterprise account?").and_return(false)
        expect(Match::Storage).not_to receive(:from_params)

        expect do
          run_like_the_action(config("enterprise"))
        end.to raise_error(FastlaneCore::Interface::FastlaneError, "Enterprise account nuke cancelled")
      end

      it "warns that nuking distribution from the match_nuke action also deletes Ad Hoc profiles" do
        nuke = Match::Nuke.new
        allow(nuke).to receive(:prepare_list) do
          nuke.certs = [double("cert")]
          nuke.profiles = []
          nuke.files = []
        end
        allow(nuke).to receive(:filter_by_cert)
        allow(nuke).to receive(:print_tables)
        allow(UI).to receive(:confirm).and_return(true, false)

        expect(UI).to receive(:error).with("By nuking your account's distribution, all your apps deployed via ad-hoc will stop working!")
        expect(UI).to receive(:error).with("Warning: By nuking distribution, both App Store and Ad Hoc profiles will be deleted")
        expect(nuke).not_to receive(:nuke_it_now!)

        params = config("adhoc")
        nuke.run(params, type: Match.cert_type_sym(params[:type]))
      end

      it "doesn't say the apps will stop working when certificates are only removed from storage" do
        expect(UI).not_to receive(:error).with("By nuking your account's enterprise, all your in-house apps will stop working!")
        expect(UI).to receive(:confirm).with("Do you really want to nuke your Enterprise account?").and_return(false)

        expect do
          run_like_the_action(config("enterprise", safe_remove_certs: true))
        end.to raise_error(FastlaneCore::Interface::FastlaneError, "Enterprise account nuke cancelled")
      end
    end

    describe "certificate files that match none of the listed certificates" do
      let(:orphan_files) { ["/tmp/certs/distribution/9999999999.cer", "/tmp/certs/distribution/9999999999.p12"] }

      it "are kept out of the files to delete" do
        nuke = nuke_with_certificates
        nuke.params = { force: true }
        nuke.certs = [nuke.certs.first]
        nuke.files += orphan_files

        nuke.filter_by_cert

        expect(nuke.unmatched_files).to eq(["/tmp/certs/distribution/2222222222.cer", "/tmp/certs/distribution/2222222222.p12"] + orphan_files)
        expected_files = [
          "/tmp/certs/distribution/1111111111.cer",
          "/tmp/certs/distribution/1111111111.p12",
          "/tmp/profiles/appstore/selected.mobileprovision",
          "/tmp/profiles/appstore/other.mobileprovision"
        ]
        expect(nuke.files).to eq(expected_files)
      end

      describe "when running nuke" do
        let(:params) do
          lambda do |**values|
            FastlaneCore::Configuration.create(Match::Options.available_options, {
              type: "appstore",
              git_url: "https://github.com/fastlane/fastlane",
              username: "flapple@something.com",
              force: true
            }.merge(values))
          end
        end

        let(:nuke) do
          Match::Nuke.new.tap do |nuke|
            allow(Match::Storage).to receive(:from_params).and_return(double("storage", download: nil, working_directory: "/tmp", clear_changes: nil))
            allow(Match::Encryption).to receive(:for_storage_mode).and_return(nil)
            allow(nuke).to receive(:spaceship_login)
            allow(nuke).to receive(:print_tables)
            allow(nuke).to receive(:prepare_list) do
              nuke.certs = [double("cert", id: "1111111111")]
              nuke.profiles = []
              nuke.files = ["/tmp/certs/distribution/1111111111.cer"] + orphan_files
            end
          end
        end

        def files_passed_to_nuke_it_now(nuke, config)
          deleted = nil
          allow(nuke).to receive(:nuke_it_now!) { deleted = nuke.files.dup }
          nuke.run(config, type: "distribution")
          deleted
        end

        it "keeps them without asking when skip_confirmation is set" do
          expect(UI).not_to receive(:confirm)

          deleted = files_passed_to_nuke_it_now(nuke, params.call(skip_confirmation: true))

          expect(deleted).to eq(["/tmp/certs/distribution/1111111111.cer"])
        end

        it "deletes them when the user agrees" do
          allow(UI).to receive(:error)
          expect(UI).to receive(:confirm).with("Do you really want to nuke everything listed above?").and_return(true)
          expect(UI).to receive(:confirm).with(/certificate file\(s\) that match none of the certificates above/).and_return(true)

          deleted = files_passed_to_nuke_it_now(nuke, params.call)

          expect(deleted).to eq(["/tmp/certs/distribution/1111111111.cer"] + orphan_files)
        end

        it "keeps them when the user only agrees to the nuke" do
          allow(UI).to receive(:error)
          expect(UI).to receive(:confirm).with("Do you really want to nuke everything listed above?").and_return(true)
          expect(UI).to receive(:confirm).with(/certificate file\(s\) that match none of the certificates above/).and_return(false)

          deleted = files_passed_to_nuke_it_now(nuke, params.call)

          expect(deleted).to eq(["/tmp/certs/distribution/1111111111.cer"])
        end
      end
    end

    describe "prepare_list with additional_cert_types developer_id_installer" do
      let(:nuke) { Match::Nuke.new }

      before do
        nuke.type = "distribution"
        nuke.params = { additional_cert_types: ["developer_id_installer"] }
        nuke.storage = double("storage")
        allow(nuke.storage).to receive(:list_files).and_return([])
        allow(Spaceship::ConnectAPI::Profile).to receive(:all).and_return([])
        allow(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([])
      end

      it "lists the Developer ID Installer certificates and their files" do
        installer_cert = double("installer_cert")
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
        allow(Spaceship::ConnectAPI::Certificate).to receive(:all).with(filter: { certificateType: "DEVELOPER_ID_INSTALLER" }).and_return([installer_cert])
        allow(nuke.storage).to receive(:list_files).with(file_name: "developer_id_installer", file_ext: "cer").and_return(["/tmp/certs/developer_id_installer/3333333333.cer"])

        nuke.prepare_list

        expect(nuke.certs).to eq([installer_cert])
        expect(nuke.files).to eq(["/tmp/certs/developer_id_installer/3333333333.cer"])
      end

      it "stops before deleting anything when logged in with an API key" do
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(double("token"))

        expect do
          nuke.prepare_list
        end.to raise_error(FastlaneCore::Interface::FastlaneError, /does not allow accessing DEVELOPER_ID_INSTALLER with the API Key/)
      end
    end

    describe "prepare_list with type developer_id, as the match_nuke action passes it" do
      let(:nuke) { Match::Nuke.new }
      let(:cert_type) { Spaceship::ConnectAPI::Certificate::CertificateType }

      def portal_cert(id, type)
        Spaceship::ConnectAPI::Certificate.new(id, { "certificateType" => type })
      end

      before do
        nuke.type = Match.cert_type_sym("developer_id")
        nuke.params = {}
        nuke.storage = double("storage")
        allow(nuke.storage).to receive(:list_files).and_return([])
        portal = [portal_cert("1", cert_type::DEVELOPER_ID_APPLICATION), portal_cert("2", cert_type::DEVELOPER_ID_APPLICATION_G2), portal_cert("3", cert_type::DISTRIBUTION)]
        allow(Spaceship::ConnectAPI).to receive(:get_certificates) do |filter:, **|
          wanted = filter[:certificateType]
          double("response", all_pages: [double("page", to_models: wanted ? portal.select { |c| c.certificate_type == wanted } : portal)])
        end
        @profile_types = []
        allow(Spaceship::ConnectAPI::Profile).to receive(:all) do |filter:, **|
          @profile_types << filter[:profileType]
          []
        end
      end

      it "lists each Developer ID Application certificate once, G2 included" do
        nuke.prepare_list

        expect(nuke.certs.map(&:id)).to contain_exactly("1", "2")
      end

      it "lists the Developer ID profiles" do
        nuke.prepare_list

        expect(@profile_types.join(",").split(",")).to contain_exactly("MAC_APP_DIRECT", "MAC_CATALYST_APP_DIRECT")
      end
    end
  end
end

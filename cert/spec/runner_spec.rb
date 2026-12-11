require 'tmpdir'

describe Cert do
  describe Cert::Runner do
    before do
      ENV["DELIVER_USER"] = "test@fastlane.tools"
      ENV["DELIVER_PASSWORD"] = "123"
    end

    xcode_versions = {
      "16" => Spaceship.certificate.apple_distribution
    }

    # Iterates over different Xcode versions to test different cert types
    # Xcode 11 and later - Spaceship.certificate.apple_distribution
    describe "#create_certificate" do
      let(:temp) { Dir.mktmpdir('fl_spec_cert') }
      let(:private_key_path) { File.join(temp, "cert_id.p12") }

      around do |example|
        old_umask = File.umask(0o022)
        begin
          example.run
        ensure
          File.umask(old_umask)
          FileUtils.rm_rf(temp)
          ENV.delete("CER_CERTIFICATE_ID")
          ENV.delete("CER_FILE_PATH")
        end
      end

      before do
        allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)
        csr = double("csr", to_pem: "csr")
        allow(Spaceship::ConnectAPI::Certificate).to receive(:create_certificate_signing_request).and_return([csr, double("pkey", to_pem: "pkey")])
        allow(Spaceship::ConnectAPI::Certificate).to receive(:create).and_return(stub_certificate)
        Cert.config = FastlaneCore::Configuration.create(Cert::Options.available_options, output_path: temp)
      end

      def create_certificate
        runner = Cert::Runner.new
        allow(runner).to receive(:certificate_type).and_return(Spaceship::ConnectAPI::Certificate::CertificateType::IOS_DISTRIBUTION)
        runner.create_certificate
      end

      it "creates the private key readable only by its owner" do
        create_certificate
        expect(File.stat(private_key_path).mode & 0o777).to eq(0o600) unless FastlaneCore::Helper.windows?
      end

      it "makes an existing private key file readable only by its owner" do
        File.write(private_key_path, "old")
        File.chmod(0o644, private_key_path)
        create_certificate
        expect(File.read(private_key_path)).to eq("pkey")
        expect(File.stat(private_key_path).mode & 0o777).to eq(0o600) unless FastlaneCore::Helper.windows?
      end

      it "writes an EC private key as PEM" do
        key = OpenSSL::PKey::EC.generate("prime256v1")
        allow(Spaceship::ConnectAPI::Certificate).to receive(:create_certificate_signing_request).and_return([double("csr", to_pem: "csr"), key])
        create_certificate
        expect(OpenSSL::PKey.read(File.read(private_key_path)).to_der).to eq(key.to_der)
      end
    end

    describe "Developer ID Installer certificates" do
      let(:runner) { Cert::Runner.new }

      before { Cert.config = FastlaneCore::Configuration.create(Cert::Options.available_options, type: "developer_id_installer") }

      it "lists both types and creates the G2 one" do
        allow(Spaceship::ConnectAPI).to receive(:token).and_return(nil)
        expect(Spaceship::ConnectAPI::Certificate).to receive(:all).with(filter: { certificateType: "DEVELOPER_ID_INSTALLER_G2,DEVELOPER_ID_INSTALLER" }).and_return([])

        expect(runner.certificates).to eq([])
        expect(runner.certificate_type).to eq("DEVELOPER_ID_INSTALLER_G2")
      end
    end

    describe "certificates bound to an identifier" do
      let(:temp) { Dir.mktmpdir('fl_spec_cert') }
      let(:pass_type_id) { double("pass type ID", id: "PASSID") }
      let(:merchant_id) { double("merchant ID", id: "MERCHANTID") }

      before do
        allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)
        allow(Spaceship::ConnectAPI).to receive(:login).and_return(nil)
        allow(Spaceship::ConnectAPI::PassTypeId).to receive(:find).with("pass.com.example.mypass").and_return(pass_type_id)
        allow(Spaceship::ConnectAPI::MerchantId).to receive(:find).with("merchant.com.example").and_return(merchant_id)
      end

      after do
        FileUtils.rm_rf(temp)
        ENV.delete("CER_CERTIFICATE_ID")
        ENV.delete("CER_FILE_PATH")
      end

      def configure(options)
        Cert.config = FastlaneCore::Configuration.create(Cert::Options.available_options, { output_path: temp }.merge(options))
      end

      it "lists the certificates of the pass type ID" do
        configure(type: "pass_type_id", identifier: "pass.com.example.mypass")
        certificate = stub_certificate
        expect(pass_type_id).to receive(:fetch_all_certificates).with(filter: { certificateType: "PASS_TYPE_ID" }).and_return([certificate])
        expect(Spaceship::ConnectAPI::Certificate).not_to receive(:all)

        expect(Cert::Runner.new.certificates).to eq([certificate])
      end

      it "lists the certificates of the merchant ID" do
        configure(type: "apple_pay", identifier: "merchant.com.example")
        expect(merchant_id).to receive(:fetch_all_certificates).with(filter: { certificateType: "APPLE_PAY" }).and_return([])

        expect(Cert::Runner.new.certificates).to eq([])
      end

      it "creates a pass certificate linked to the pass type ID" do
        configure(type: "pass_type_id", identifier: "pass.com.example.mypass")
        expect(Spaceship::ConnectAPI::Certificate).to receive(:create_certificate_signing_request).with(certificate_type: "PASS_TYPE_ID").and_call_original
        expect(Spaceship::ConnectAPI::Certificate).to receive(:create).with(hash_including(certificate_type: "PASS_TYPE_ID", pass_type_id: "PASSID")).and_return(stub_certificate)

        Cert::Runner.new.create_certificate
      end

      it "creates an Apple Pay certificate linked to the merchant ID" do
        configure(type: "apple_pay", identifier: "merchant.com.example")
        expect(Spaceship::ConnectAPI::Certificate).to receive(:create_certificate_signing_request).with(certificate_type: "APPLE_PAY").and_call_original
        expect(Spaceship::ConnectAPI::Certificate).to receive(:create).with(hash_including(certificate_type: "APPLE_PAY", merchant_id: "MERCHANTID")).and_return(stub_certificate)

        Cert::Runner.new.create_certificate
      end

      it "checks an Apple Pay certificate is installed as an identity, not a code signing one" do
        configure(type: "apple_pay", identifier: "merchant.com.example")
        allow(FastlaneCore::Helper).to receive(:mac?).and_return(true)
        ENV["CER_FILE_PATH"] = "cert.cer"
        ENV["CER_KEYCHAIN_PATH"] = "test.keychain"
        runner = Cert::Runner.new
        allow(runner).to receive(:run)
        expect(FastlaneCore::CertChecker).to receive(:installed_identity?).with("cert.cer", in_keychain: "test.keychain").and_return(true)
        expect(FastlaneCore::CertChecker).not_to receive(:installed?)

        expect(runner.launch).to eq("cert.cer")
      ensure
        ENV.delete("CER_KEYCHAIN_PATH")
      end

      it "needs an identifier" do
        configure(type: "pass_type_id")

        expect { Cert::Runner.new.run }.to raise_error("Type 'pass_type_id' needs the pass type ID in `identifier`")
      end

      it "fails when the identifier is not registered" do
        configure(type: "apple_pay", identifier: "merchant.com.missing")
        allow(Spaceship::ConnectAPI::MerchantId).to receive(:find).with("merchant.com.missing").and_return(nil)

        expect { Cert::Runner.new.certificates }.to raise_error("Couldn't find the merchant ID 'merchant.com.missing', register it on the Developer Portal first")
      end
    end

    xcode_versions.each do |xcode_version, dist_cert_type|
      context "Xcode #{xcode_version}" do
        before do
          allow(FastlaneCore::Helper).to receive(:mac?).and_return(true)
          allow(FastlaneCore::Helper).to receive(:xcode_version).and_return(xcode_version)
        end

        it "Successful run" do
          certificate = stub_certificate

          allow(Spaceship::ConnectAPI).to receive(:login).and_return(nil)
          allow(Spaceship::ConnectAPI).to receive(:client).and_return(+"client")
          allow(Spaceship::ConnectAPI.client).to receive(:in_house?).and_return(false)

          allow(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([certificate])

          certificate_path = "#{Dir.pwd}/cert_id.cer"
          keychain_path = Dir.pwd.to_s
          expect(FastlaneCore::CertChecker).to receive(:installed?)
            .with(certificate_path, in_keychain: keychain_path)
            .twice
            .and_return(true)

          options = { keychain_path: "." }
          Cert.config = FastlaneCore::Configuration.create(Cert::Options.available_options, options)

          Cert::Runner.new.launch
          expect(ENV["CER_CERTIFICATE_ID"]).to eq("cert_id")
          expect(ENV["CER_FILE_PATH"]).to eq(certificate_path)
          expect(ENV["CER_KEYCHAIN_PATH"]).to eq(keychain_path)
          File.delete(ENV["CER_FILE_PATH"])
        end

        it "correctly selects expired certificates" do
          # Cert.config is module level and the example above assigns it from
          # its own body, so this one passed only when that had run first. See
          # fastlane#30184.
          Cert.config = FastlaneCore::Configuration.create(Cert::Options.available_options, keychain_path: ".")

          expired_cert = stub_certificate("expired_cert", false)
          good_cert = stub_certificate

          allow(Spaceship::ConnectAPI).to receive(:login).and_return(nil)
          allow(Spaceship::ConnectAPI).to receive(:client).and_return(+"client")
          allow(Spaceship::ConnectAPI.client).to receive(:in_house?).and_return(false)

          allow(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([expired_cert, good_cert])

          expect(Cert::Runner.new.expired_certs).to eq([expired_cert])
        end

        it "revokes expired certificates via revoke_expired sub-command" do
          expired_cert = stub_certificate("expired_cert", false)
          good_cert = stub_certificate

          allow(Spaceship::ConnectAPI).to receive(:login).and_return(nil)
          allow(Spaceship::ConnectAPI).to receive(:client).and_return(+"client")
          allow(Spaceship::ConnectAPI.client).to receive(:in_house?).and_return(false)
          allow(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([expired_cert, good_cert])

          allow(FastlaneCore::CertChecker).to receive(:installed?).and_return(true)

          expect(expired_cert).to receive(:delete!)
          expect(good_cert).to_not(receive(:delete!))

          Cert.config = FastlaneCore::Configuration.create(Cert::Options.available_options, keychain_path: ".")
          Cert::Runner.new.revoke_expired_certs!
        end

        it "tries to revoke all expired certificates even if one has an error" do
          expired_cert_1 = stub_certificate("expired_cert_1", false)
          expired_cert_2 = stub_certificate("expired_cert_2", false)

          allow(Spaceship::ConnectAPI).to receive(:login).and_return(nil)
          allow(Spaceship::ConnectAPI).to receive(:client).and_return(+"client")
          allow(Spaceship::ConnectAPI.client).to receive(:in_house?).and_return(false)
          allow(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([expired_cert_1, expired_cert_2])

          allow(FastlaneCore::CertChecker).to receive(:installed?).and_return(true)

          expect(expired_cert_1).to receive(:delete!).and_raise("Boom!")
          expect(expired_cert_2).to receive(:delete!)

          Cert.config = FastlaneCore::Configuration.create(Cert::Options.available_options, keychain_path: ".")
          Cert::Runner.new.revoke_expired_certs!
        end

        describe ":filename option handling" do
          filename = ""
          # A directory of its own: Dir.tmpdir is the shared temp root, so parallel test processes would collide. See fastlane#30184.
          let(:temp) { Dir.mktmpdir('fl_spec_cert') }
          let(:certificate) { stub_certificate }
          let(:filepath) do
            filename_ext = File.extname(filename) == ".cer" ? filename : "#{filename}.cer"
            File.extname(filename) == ".cer" ? "#{temp}/#{filename}" : "#{temp}/#{filename}.cer"
          end

          before do
            allow(Spaceship::ConnectAPI).to receive(:login).and_return(nil)
            allow(Spaceship::ConnectAPI).to receive(:client).and_return(+"client")
            allow(Spaceship::ConnectAPI.client).to receive(:in_house?).and_return(false)
            allow(Spaceship::ConnectAPI::Certificate).to receive(:all).and_return([certificate])

            allow(FastlaneCore::CertChecker).to receive(:installed?).and_return(true)
          end

          let(:generate) do
            options = { output_path: temp, filename: filename, keychain_path: "." }
            Cert.config = FastlaneCore::Configuration.create(Cert::Options.available_options, options)
            Cert::Runner.new.launch
          end

          context 'with filename flag' do
            it "can forget the file extension" do
              filename = "cert_name"
              expect(File.exist?(filepath)).to be false
              generate
              expect(File.exist?(filepath)).to be true
              File.delete(filepath)
            end

            it "can use the file extension" do
              filename = "cert_name.cer"
              expect(File.exist?(filepath)).to be false
              generate
              expect(File.exist?(filepath)).to be true
              File.delete(filepath)
            end
          end

          context 'without filename flag' do
            it "can generate certificate" do
              filename = "cert_name.cer"
              expect(File.exist?(filepath)).to be false
              generate
              expect(File.exist?(filepath)).to be true
              File.delete(filepath)
            end
          end
        end
      end
    end
  end
end

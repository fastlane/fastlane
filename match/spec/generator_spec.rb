describe Match::Generator do
  describe 'calling through' do
    describe 'cert' do
      require 'cert'
      let(:fake_runner) { double }
      let(:common_config_hash) {
        {
          development: true,
          output_path: 'workspace/certs/development',
          force: true,
          username: 'username',
          team_id: 'team_id',
          platform: "ios",
          filename: nil,
          team_name: nil
        }
      }
      let(:params) {
        {
          type: 'development',
          workspace: 'workspace',
          username: 'username',
          team_id: 'team_id',
          keychain_name: 'login.keychain',
          keychain_password: 'password'
        }
      }
      let(:config) {
        FastlaneCore::Configuration.create(
          Cert::Options.available_options,
          common_config_hash.merge(keychain_config_hash)
        )
      }

      before do
        allow(FastlaneCore::Helper).to receive(:mac?).and_return(is_mac)
        allow(Cert::Runner).to receive(:new).and_return(fake_runner)
        allow(fake_runner).to receive(:launch).and_return("fake_path")
        allow(File).to receive(:exist?).and_call_original
      end

      context 'on macOS' do
        let(:is_mac) { true }
        let(:keychain_config_hash) {
          {
            keychain_path: FastlaneCore::Helper.keychain_path("login.keychain"),
            keychain_password: 'password'
          }
        }

        it 'configures correctly' do
          expect(FastlaneCore::Helper).to receive(:keychain_path).with("login.keychain").exactly(2).times.and_return("fake_keychain_name")
          expect(File).to receive(:expand_path).with("fake_keychain_name").exactly(2).times.and_return("fake_keychain_path")
          expect(File).to receive(:exist?).with("fake_keychain_path").exactly(2).times.and_return(true)
          expect(Cert).to receive(:config=).with(a_configuration_matching(config))
          Match::Generator.generate_certificate(params, 'development', "workspace")
        end

        it 'receives keychain_path' do
          expect(FastlaneCore::Helper).to receive(:keychain_path).with("login.keychain").and_return("fake_keychain_name")
          expect(File).to receive(:expand_path).with("fake_keychain_name").and_return("fake_keychain_path")
          expect(File).to receive(:exist?).with("fake_keychain_path").and_return(true)
          Match::Generator.generate_certificate(params, 'development', "workspace")
        end
      end

      context 'on non-macOS' do
        let(:is_mac) { false }
        let(:keychain_config_hash) {
          {
            keychain_path: nil,
            keychain_password: nil
          }
        }

        context 'with keychain_path' do
          let(:keychain_config_hash) {
            { keychain_path: "fake_keychain_path", keychain_password: "password" }
          }
          it 'raises an error' do
            expect {
              config
            }.to raise_error(FastlaneCore::Interface::FastlaneError, "Keychain is not supported on platforms other than macOS")
          end
        end

        context 'without keychain_path' do
          it 'configures correctly' do
            expect(FastlaneCore::Helper).not_to receive(:keychain_path)
            expect(File).not_to receive(:expand_path)
            expect(Cert).to receive(:config=).with(a_configuration_matching(config))
            Match::Generator.generate_certificate(params, 'development', "workspace")
          end

          it 'does not receive keychain_path' do
            expect(FastlaneCore::Helper).not_to receive(:keychain_path)
            expect(File).not_to receive(:expand_path)
            Match::Generator.generate_certificate(params, 'development', "workspace")
          end

          it 'passes the pass type ID to cert' do
            expect(Cert).to receive(:config=) do |cert_config|
              expect(cert_config[:type]).to eq("pass_type_id")
              expect(cert_config[:identifier]).to eq("pass.com.example.mypass")
            end
            Match::Generator.generate_certificate(params.merge(type: "pass_type_id"), :pass_type_id, "workspace", pass_type_identifier: "pass.com.example.mypass")
          end
        end
      end
    end

    describe 'sigh' do
      let(:config) {
        FastlaneCore::Configuration.create(Sigh::Options.available_options, {
          app_identifier: 'app_identifier',
          development: true,
          output_path: 'workspace/profiles/development',
          username: 'username',
          force: false,
          cert_id: 'fake_cert_id',
          provisioning_name: 'match Development app_identifier',
          ignore_profiles_with_different_name: true,
          team_id: 'team_id',
          platform: :ios,
          template_name: 'template_name',
          fail_on_name_taken: false,
          include_all_certificates: true,
        })
      }

      require 'sigh'
      it 'configures correctly for nested execution' do
        # This is the important part. We need to see the right configuration come through
        # for sigh
        expect(Sigh).to receive(:config=).with(a_configuration_matching(config))

        # This just mocks out the usual behavior of running sigh, since that's not what
        # we're testing
        allow(Sigh::Manager).to receive(:start).and_return("fake_path")

        params = {
          app_identifier: 'app_identifier',
          type: :development,
          workspace: 'workspace',
          username: 'username',
          team_id: 'team_id',
          platform: :ios,
          template_name: 'template_name',
          include_all_certificates: true,
        }
        Match::Generator.generate_provisioning_profile(params: params, prov_type: :development, certificate_id: 'fake_cert_id', app_identifier: params[:app_identifier], force: false, working_directory: "workspace")
      end

      context 'deprecated template_name' do
        let(:params) {
          {
            app_identifier: 'app_identifier',
            type: :development,
            username: 'username',
            team_id: 'team_id',
            platform: :ios,
          }
        }

        before do
          allow(Sigh::Manager).to receive(:start).and_return("fake_path")
        end

        def generate(params)
          Match::Generator.generate_provisioning_profile(params: params, prov_type: :development, certificate_id: 'fake_cert_id', app_identifier: params[:app_identifier], force: false, working_directory: "workspace")
        end

        it 'does not warn when template_name is not set' do
          expect(UI).not_to receive(:deprecated)
          generate(params)
        end

        it 'warns when template_name is set' do
          expect(UI).to receive(:deprecated).with(/--template_name/)
          generate(params.merge(template_name: 'template_name'))
          expect(Sigh.config[:template_name]).to eq('template_name')
        end
      end

      context 'keychain_path passthrough' do
        let(:params) {
          {
            app_identifier: 'app_identifier',
            type: :development,
            workspace: 'workspace',
            username: 'username',
            team_id: 'team_id',
            platform: :ios,
            template_name: 'template_name',
            include_all_certificates: true,
            keychain_name: 'login.keychain',
          }
        }

        before do
          allow(Sigh).to receive(:config=)
        end

        context 'on macOS' do
          before do
            allow(FastlaneCore::Helper).to receive(:mac?).and_return(true)
          end

          it 'passes keychain_path to Sigh::Manager.start' do
            expect(FastlaneCore::Helper).to receive(:keychain_path).with("login.keychain").and_return("fake_keychain_path")
            expect(Sigh::Manager).to receive(:start).with(keychain_path: "fake_keychain_path").and_return("fake_path")
            Match::Generator.generate_provisioning_profile(params: params, prov_type: :development, certificate_id: 'fake_cert_id', app_identifier: params[:app_identifier], force: false, working_directory: "workspace")
          end

          it 'passes nil when keychain_name is not set' do
            params_without_keychain = params.except(:keychain_name)
            expect(FastlaneCore::Helper).not_to receive(:keychain_path)
            expect(Sigh::Manager).to receive(:start).with(keychain_path: nil).and_return("fake_path")
            Match::Generator.generate_provisioning_profile(params: params_without_keychain, prov_type: :development, certificate_id: 'fake_cert_id', app_identifier: params_without_keychain[:app_identifier], force: false, working_directory: "workspace")
          end
        end

        context 'on non-macOS' do
          before do
            allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)
          end

          it 'does not resolve keychain_path' do
            expect(FastlaneCore::Helper).not_to receive(:keychain_path)
            expect(Sigh::Manager).to receive(:start).with(keychain_path: nil).and_return("fake_path")
            Match::Generator.generate_provisioning_profile(params: params, prov_type: :development, certificate_id: 'fake_cert_id', app_identifier: params[:app_identifier], force: false, working_directory: "workspace")
          end
        end
      end
    end
  end
end

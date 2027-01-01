require_relative 'spec_helper'

describe Match do
  describe Match::Runner do
    let(:keychain) { 'login.keychain' }

    before do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with('MATCH_KEYCHAIN_NAME').and_return(keychain)
      allow(ENV).to receive(:[]).with('MATCH_KEYCHAIN_PASSWORD').and_return(nil)

      # There is another test
      ENV.delete('FASTLANE_TEAM_ID')
      ENV.delete('FASTLANE_TEAM_NAME')
    end

    ["16"].each do |xcode_version|
      context "Xcode #{xcode_version}" do
        let(:home) { Dir.mktmpdir("match-runner-spec-home") }
        after { FileUtils.remove_entry(home) }
        before do
          allow(FastlaneCore::Helper).to receive(:mac?).and_return(true)
          allow(FastlaneCore::Helper).to receive(:xcode_version).and_return(xcode_version)

          # Profiles are installed under the home directory. ENV is stubbed below, so HOME cannot be redirected.
          allow(File).to receive(:expand_path).and_call_original
          allow(File).to receive(:expand_path).with("~").and_return(home)

          stub_const('ENV', { "MATCH_PASSWORD" => '2"QAHg@v(Qp{=*n^' })
        end

        it "creates a new profile and certificate if it doesn't exist yet", requires_security: true do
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
          cert_path = File.join(repo_dir, "something.cer")
          profile_path = "./match/spec/fixtures/test.mobileprovision"
          keychain_path = FastlaneCore::Helper.keychain_path("login.keychain") # can be .keychain or .keychain-db
          destination = File.join(provisioning_path_for_xcode_version(xcode_version), "98264c6b-5151-4349-8d0f-66691e48ae35.mobileprovision")

          fake_cache = create_fake_cache

          fake_storage = +"fake_storage"
          expect(Match::Storage::GitStorage).to receive(:configure).with({
            git_url: git_url,
            shallow_clone: true,
            skip_docs: false,
            git_branch: "master",
            git_full_name: nil,
            git_user_email: nil,
            clone_branch_directly: false,
            git_basic_authorization: nil,
            git_bearer_authorization: nil,
            git_private_key: nil,
            type: config[:type],
            platform: config[:platform]
          }).and_return(fake_storage)

          expect(fake_storage).to receive(:download).and_return(nil)
          expect(fake_storage).to receive(:clear_changes).and_return(nil)
          allow(fake_storage).to receive(:working_directory).and_return(repo_dir)
          allow(fake_storage).to receive(:prefixed_working_directory).and_return(repo_dir)
          expect(Match::Generator).to receive(:generate_certificate).with(config, :distribution, fake_storage.working_directory, specific_cert_type: nil, pass_type_identifier: nil).and_return(cert_path)
          expect(Match::Generator).to receive(:generate_provisioning_profile).with(params: config,
                                                                                prov_type: :appstore,
                                                                           certificate_id: "something",
                                                                           app_identifier: values[:app_identifier],
                                                                                    force: false,
                                                                                    cache: fake_cache,
                                                                       working_directory: fake_storage.working_directory).and_return(profile_path)
          expect(FastlaneCore::ProvisioningProfile).to receive(:install).with(profile_path, keychain_path).and_return(destination)
          # The new certificate is uploaded to storage right after being created,
          # before any provisioning profile work
          expect(fake_storage).to receive(:save_changes!).with(
            files_to_commit: [
              File.join(repo_dir, "something.cer"),
              File.join(repo_dir, "something.p12") # this is important, as a cert consists out of 2 files
            ],
            files_to_delete: [],
            clear_working_directory: false
          )
          expect(fake_storage).to receive(:save_changes!).with(
            files_to_commit: [
              "./match/spec/fixtures/test.mobileprovision"
            ],
            files_to_delete: []
          )

          spaceship = +"spaceship"
          allow(spaceship).to receive(:team_id).and_return("")
          expect(Match::SpaceshipEnsure).to receive(:new).and_return(spaceship)
          expect(spaceship).to receive(:certificates_exists).and_return(true)
          expect(spaceship).not_to receive(:profile_exists)
          expect(spaceship).to receive(:bundle_identifier_exists).and_return(true)
          expect(Match::Utils).to receive(:get_cert_info).and_return([["Common Name", "fastlane certificate name"]])

          Match::Runner.new.run(config)

          expect(ENV[Match::Utils.environment_variable_name(app_identifier: "tools.fastlane.app",
                                                            type: "appstore")]).to eql('98264c6b-5151-4349-8d0f-66691e48ae35')
          expect(ENV[Match::Utils.environment_variable_name_team_id(app_identifier: "tools.fastlane.app",
                                                                    type: "appstore")]).to eql('439BBM9367')
          expect(ENV[Match::Utils.environment_variable_name_profile_name(app_identifier: "tools.fastlane.app",
                                                                         type: "appstore")]).to eql('tools.fastlane.app AppStore')
          profile_path = File.join(provisioning_path_for_xcode_version(xcode_version), '98264c6b-5151-4349-8d0f-66691e48ae35.mobileprovision')
          expect(ENV[Match::Utils.environment_variable_name_profile_path(app_identifier: "tools.fastlane.app",
                                                                         type: "appstore")]).to eql(profile_path)
          expect(ENV[Match::Utils.environment_variable_name_certificate_name(app_identifier: "tools.fastlane.app",
                                                                             type: "appstore")]).to eql("fastlane certificate name")
        end

        it "keeps a new certificate in storage even when profile creation fails afterwards", requires_security: true do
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
          cert_path = File.join(repo_dir, "something.cer")

          create_fake_cache

          fake_storage = +"fake_storage"
          expect(Match::Storage::GitStorage).to receive(:configure).and_return(fake_storage)
          expect(fake_storage).to receive(:download).and_return(nil)
          expect(fake_storage).to receive(:clear_changes).and_return(nil)
          allow(fake_storage).to receive(:working_directory).and_return(repo_dir)
          allow(fake_storage).to receive(:prefixed_working_directory).and_return(repo_dir)

          expect(Match::Generator).to receive(:generate_certificate).with(config, :distribution, fake_storage.working_directory, specific_cert_type: nil, pass_type_identifier: nil).and_return(cert_path)

          # The new certificate is uploaded to storage right after being created,
          # before any provisioning profile work (https://github.com/fastlane/fastlane/issues/30140)
          expect(fake_storage).to receive(:save_changes!).with(
            files_to_commit: [
              File.join(repo_dir, "something.cer"),
              File.join(repo_dir, "something.p12")
            ],
            files_to_delete: [],
            clear_working_directory: false
          )

          # Profile creation fails after the new certificate was created
          expect(Match::Generator).to receive(:generate_provisioning_profile).and_raise("Beta profile could not be created")

          spaceship = +"spaceship"
          allow(spaceship).to receive(:team_id).and_return("")
          expect(Match::SpaceshipEnsure).to receive(:new).and_return(spaceship)
          expect(spaceship).to receive(:certificates_exists).and_return(true)
          expect(spaceship).to receive(:bundle_identifier_exists).and_return(true)

          expect do
            Match::Runner.new.run(config)
          end.to raise_error("Beta profile could not be created")
        end

        it "uses existing certificates and profiles if they exist", requires_security: true do
          git_url = "https://github.com/fastlane/fastlane/tree/master/certificates"
          values = {
            app_identifier: "tools.fastlane.app",
            type: "appstore",
            git_url: git_url,
            username: "flapple@something.com"
          }

          create_fake_cache

          config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
          repo_dir = "./match/spec/fixtures/existing"
          cert_path = "./match/spec/fixtures/existing/certs/distribution/E7P4EE896K.cer"
          key_path = "./match/spec/fixtures/existing/certs/distribution/E7P4EE896K.p12"

          fake_storage = +"fake_storage"
          expect(Match::Storage::GitStorage).to receive(:configure).with({
            git_url: git_url,
            shallow_clone: false,
            skip_docs: false,
            git_branch: "master",
            git_full_name: nil,
            git_user_email: nil,
            clone_branch_directly: false,
            git_basic_authorization: nil,
            git_bearer_authorization: nil,
            git_private_key: nil,
            type: config[:type],
            platform: config[:platform]
          }).and_return(fake_storage)

          expect(fake_storage).to receive(:download).and_return(nil)
          expect(fake_storage).to receive(:clear_changes).and_return(nil)
          allow(fake_storage).to receive(:git_url).and_return(git_url)
          allow(fake_storage).to receive(:working_directory).and_return(repo_dir)
          allow(fake_storage).to receive(:prefixed_working_directory).and_return(repo_dir)

          fake_encryption = +"fake_encryption"
          expect(Match::Encryption::OpenSSL).to receive(:new).with(keychain_name: fake_storage.git_url, working_directory: fake_storage.working_directory, force_legacy_encryption: false).and_return(fake_encryption)
          expect(fake_encryption).to receive(:decrypt_files).and_return(nil)

          expect(Match::Utils).to receive(:import).with(key_path, keychain, password: nil, skip_set_partition_list: false).and_return(nil)
          expect(fake_storage).to_not(receive(:save_changes!))

          # To also install the certificate, fake that
          expect(FastlaneCore::CertChecker).to receive(:installed?).with(cert_path, in_keychain: nil).and_return(false)
          expect(Match::Utils).to receive(:import).with(cert_path, keychain, password: nil, skip_set_partition_list: false).and_return(nil)

          spaceship = +"spaceship"
          allow(spaceship).to receive(:team_id).and_return("")
          expect(Match::SpaceshipEnsure).to receive(:new).and_return(spaceship)
          expect(spaceship).to receive(:certificates_exists).and_return(true)
          expect(spaceship).to receive(:profile_exists).and_return(true)
          expect(spaceship).to receive(:bundle_identifier_exists).and_return(true)
          expect(Match::Utils).to receive(:get_cert_info)
          expect(Match::Utils).to receive(:get_cert_info).and_return([["Common Name", "fastlane certificate name"]])

          allow(Match::Utils).to receive(:is_cert_valid?).and_return(true)

          Match::Runner.new.run(config)

          expect(ENV[Match::Utils.environment_variable_name(app_identifier: "tools.fastlane.app",
                                                            type: "appstore")]).to eql('736590c3-dfe8-4c25-b2eb-2404b8e65fb8')
          expect(ENV[Match::Utils.environment_variable_name_team_id(app_identifier: "tools.fastlane.app",
                                                                    type: "appstore")]).to eql('439BBM9367')
          expect(ENV[Match::Utils.environment_variable_name_profile_name(app_identifier: "tools.fastlane.app",
                                                                         type: "appstore")]).to eql('match AppStore tools.fastlane.app 1449198835')
          profile_path = File.join(provisioning_path_for_xcode_version(xcode_version), '736590c3-dfe8-4c25-b2eb-2404b8e65fb8.mobileprovision')
          expect(ENV[Match::Utils.environment_variable_name_profile_path(app_identifier: "tools.fastlane.app",
                                                                         type: "appstore")]).to eql(profile_path)
          expect(ENV[Match::Utils.environment_variable_name_certificate_name(app_identifier: "tools.fastlane.app",
                                                                             type: "appstore")]).to eql("fastlane certificate name")
        end

        it "fails because of an outdated certificate in readonly mode", requires_security: true do
          git_url = "https://github.com/fastlane/fastlane/tree/master/certificates"
          values = {
            app_identifier: "tools.fastlane.app",
            type: "appstore",
            git_url: git_url,
            username: "flapple@something.com",
            renew_expired_certs: false,
            readonly: true
          }

          config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
          repo_dir = "./match/spec/fixtures/existing"
          cert_path = "./match/spec/fixtures/existing/certs/distribution/E7P4EE896K.cer"
          key_path = "./match/spec/fixtures/existing/certs/distribution/E7P4EE896K.p12"

          create_fake_cache

          fake_storage = create_fake_storage(match_config: config, repo_dir: repo_dir)

          fake_encryption = +"fake_encryption"
          expect(Match::Encryption::OpenSSL).to receive(:new).with(keychain_name: fake_storage.git_url, working_directory: fake_storage.working_directory, force_legacy_encryption: false).and_return(fake_encryption)
          expect(fake_encryption).to receive(:decrypt_files).and_return(nil)

          spaceship = +"spaceship"
          allow(spaceship).to receive(:team_id).and_return("")
          expect(Match::SpaceshipEnsure).not_to receive(:new)

          expect(Match::Utils).to receive(:is_cert_valid?).and_return(false)

          expect do
            Match::Runner.new.run(config)
          end.to raise_error("Your certificate 'E7P4EE896K.cer' is not valid, please check end date and renew it if necessary")
        end

        it "does not renew an outdated certificate in readonly mode even when renew_expired_certs is true", requires_security: true do
          git_url = "https://github.com/fastlane/fastlane/tree/master/certificates"
          values = {
            app_identifier: "tools.fastlane.app",
            type: "appstore",
            git_url: git_url,
            username: "flapple@something.com",
            renew_expired_certs: true,
            readonly: true
          }

          config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
          repo_dir = "./match/spec/fixtures/existing"

          create_fake_cache

          fake_storage = create_fake_storage(match_config: config, repo_dir: repo_dir)
          # Ensure no changes are written back to storage in readonly mode.
          expect(fake_storage).not_to receive(:save_changes!)

          fake_encryption = +"fake_encryption"
          expect(Match::Encryption::OpenSSL).to receive(:new).with(keychain_name: fake_storage.git_url, working_directory: fake_storage.working_directory, force_legacy_encryption: false).and_return(fake_encryption)
          expect(fake_encryption).to receive(:decrypt_files).and_return(nil)

          spaceship = +"spaceship"
          allow(spaceship).to receive(:team_id).and_return("")
          expect(Match::SpaceshipEnsure).not_to receive(:new)

          # Stored certificate is invalid, but in readonly mode we must not touch it.
          expect(Match::Utils).to receive(:is_cert_valid?).and_return(false)
          expect(File).not_to receive(:delete)
          expect(Match::Generator).not_to receive(:generate_certificate)

          expect do
            Match::Runner.new.run(config)
          end.to raise_error("Your certificate 'E7P4EE896K.cer' is not valid, please check end date and renew it if necessary")
        end

        it "installs profiles in read-only mode", requires_security: true do
          # GIVEN

          # Downloaded and decrypted storage location.
          repo_dir = "./match/spec/fixtures/existing"
          #   Valid cert and key
          stored_valid_cert_path = "#{repo_dir}/certs/distribution/E7P4EE896K.cer"
          stored_valid_profile_path = "#{repo_dir}/profiles/appstore/AppStore_tools.fastlane.app.mobileprovision"

          # match options
          match_test_options = {
            output_path: "tmp/match_certs", # to test the expectation that we do a file copy when this option is provided
            readonly: true # Current test suite.
          }
          match_config = create_match_config_with_git_storage(extra_values: match_test_options)

          # EXPECTATIONS

          # Ensure cache is not used.
          create_fake_cache(allow_usage: false)

          # Storage
          fake_storage = create_fake_storage(match_config: match_config, repo_dir: repo_dir)
          # Ensure no changes in storage are made.
          expect(fake_storage).not_to receive(:save_changes!)

          # Encryption
          fake_encryption = create_fake_encryption(storage: fake_storage)
          # Ensure there are no new files to encrypt.
          expect(fake_encryption).not_to receive(:encrypt_files)

          # Utils
          # Ensure match validates stored certificate.
          expect(Match::Utils).to receive(:is_cert_valid?).with(stored_valid_cert_path).and_return(true)

          # Certificates
          # Ensure a new certificate is not generated.
          expect(Match::Generator).not_to receive(:generate_certificate).with(match_config, :distribution, fake_storage.working_directory, specific_cert_type: nil, pass_type_identifier: nil)
          # Installed, without depending on or changing the real keychain.
          allow(FastlaneCore::CertChecker).to receive(:installed?).and_return(false)
          expect(Match::Utils).to receive(:import).with("#{repo_dir}/certs/distribution/E7P4EE896K.p12", "login.keychain", password: nil, skip_set_partition_list: false)
          expect(Match::Utils).to receive(:import).with(stored_valid_cert_path, "login.keychain", password: nil, skip_set_partition_list: false)

          # Profiles
          begin # Ensure profiles are installed, but not validated.
            keychain_path = FastlaneCore::Helper.keychain_path("login.keychain")
            expect(FastlaneCore::ProvisioningProfile).to receive(:install).with(stored_valid_profile_path, keychain_path)
            expect(Match::Generator).not_to receive(:generate_provisioning_profile)
          end

          # output_path
          expect(FileUtils).to receive(:mkdir_p).with(match_test_options[:output_path])
          expect(FileUtils).to receive(:cp).with(stored_valid_cert_path, match_test_options[:output_path])
          expect(FastlaneCore::Helper).to receive(:open_owner_only).with("#{match_test_options[:output_path]}/E7P4EE896K.p12", "wb")
          expect(FileUtils).to receive(:cp).with(stored_valid_profile_path, match_test_options[:output_path])

          # WHEN
          Match::Runner.new.run(match_config)

          # THEN
          # Rely on expectations defined above.
        end

        it "renews an outdated certificate", requires_security: true do
          # GIVEN

          # Downloaded and decrypted storage location.
          repo_dir = "./match/spec/fixtures/invalid"
          #   Invalid cert and key
          stored_invalid_cert_path = "#{repo_dir}/certs/distribution/F7P4EE896K.cer"
          stored_invalid_key_path = "#{repo_dir}/certs/distribution/F7P4EE896K.p12"

          #   Valid cert and key
          new_stored_valid_cert_path = "./match/spec/fixtures/valid/certs/distribution/E7P4EE896K.cer"
          new_stored_valid_key_path = "./match/spec/fixtures/valid/certs/distribution/E7P4EE896K.p12"

          # match options
          match_test_options = {
            renew_expired_certs: true, # Current test suite.
            skip_provisioning_profiles: true # We test certificate renewal, not profile.
          }
          match_config = create_match_config_with_git_storage(extra_values: match_test_options)

          fake_cache = create_fake_cache

          # EXPECTATIONS

          # Storage
          fake_storage = create_fake_storage(match_config: match_config, repo_dir: repo_dir)
          begin # Ensure old certificates are removed from the storage and new are added.
            # This happens right after the new certificate is created, keeping
            # the working directory around for the rest of the run
            expect(fake_storage).to receive(:save_changes!).with(
              files_to_commit: [
                new_stored_valid_cert_path,
                new_stored_valid_key_path # this is important, as a cert consists out of 2 files
              ],
              files_to_delete: [
                stored_invalid_cert_path,
                stored_invalid_key_path
              ],
              clear_working_directory: false
            )
          end

          # Encryption
          # Files are decrypted again after the new certificate was uploaded to storage.
          fake_encryption = create_fake_encryption(storage: fake_storage, expected_decrypt_count: 2)
          # Ensure new files are encrypted.
          expect(fake_encryption).to receive(:encrypt_files).and_return(nil)

          # Certificate generator
          # Ensure a new certificate is generated.
          expect(Match::Generator).to receive(:generate_certificate).with(match_config, :distribution, fake_storage.working_directory, specific_cert_type: nil, pass_type_identifier: nil).and_return(new_stored_valid_cert_path)

          # Spaceship ensure helper
          spaceship_ensure = create_fake_spaceship_ensure
          begin # Ensure match checks validity of the new certificate.
            profile_type = Sigh.profile_type_for_distribution_type(
              platform: match_config[:platform],
              distribution_type: match_config[:type]
            )

            certificates_exists_params = {
              username: match_config[:username],
              certificate_ids: ['E7P4EE896K'],
              cached_certificates: fake_cache.certificates,
              platform: match_config[:platform],
              profile_type: profile_type
            }
            expect(spaceship_ensure).to receive(:certificates_exists).with(certificates_exists_params).and_return(true)
          end

          # Utils
          # Ensure match validates stored certificate and make it invalid for the current test suite.
          expect(Match::Utils).to receive(:is_cert_valid?).with(stored_invalid_cert_path).and_return(false)

          # File system
          begin # Ensure old certificates are removed from the file system.
            expect(File).to receive(:delete).with(stored_invalid_cert_path).and_return(nil)
            expect(File).to receive(:delete).with(stored_invalid_key_path).and_return(nil)
          end

          # Extra
          begin # Ensure profiles are not created, not installed, and not validated.
            expect(Match::Generator).not_to receive(:generate_provisioning_profile)
            expect(FastlaneCore::ProvisioningProfile).not_to receive(:install)
            expect(spaceship_ensure).not_to receive(:profile_exists)
          end

          # WHEN
          Match::Runner.new.run(match_config)

          # THEN
          # Rely on expectations defined above.
        end

        it "renews a certificate that expires within renew_certs_days_before_expiry days", requires_security: true do
          # GIVEN

          # Downloaded and decrypted storage location.
          repo_dir = "./match/spec/fixtures/invalid"
          #   Invalid cert and key
          stored_invalid_cert_path = "#{repo_dir}/certs/distribution/F7P4EE896K.cer"
          stored_invalid_key_path = "#{repo_dir}/certs/distribution/F7P4EE896K.p12"

          #   Valid cert and key
          new_stored_valid_cert_path = "./match/spec/fixtures/valid/certs/distribution/E7P4EE896K.cer"
          new_stored_valid_key_path = "./match/spec/fixtures/valid/certs/distribution/E7P4EE896K.p12"

          # match options
          match_test_options = {
            renew_expired_certs: true,
            renew_certs_days_before_expiry: 30, # Current test suite.
            skip_provisioning_profiles: true # We test certificate renewal, not profile.
          }
          match_config = create_match_config_with_git_storage(extra_values: match_test_options)

          fake_cache = create_fake_cache

          # EXPECTATIONS

          # Storage
          fake_storage = create_fake_storage(match_config: match_config, repo_dir: repo_dir)
          begin # Ensure old certificates are removed from the storage and new are added.
            # This happens right after the new certificate is created, keeping
            # the working directory around for the rest of the run
            expect(fake_storage).to receive(:save_changes!).with(
              files_to_commit: [
                new_stored_valid_cert_path,
                new_stored_valid_key_path # this is important, as a cert consists out of 2 files
              ],
              files_to_delete: [
                stored_invalid_cert_path,
                stored_invalid_key_path
              ],
              clear_working_directory: false
            )
          end

          # Encryption
          # Files are decrypted again after the new certificate was uploaded to storage.
          fake_encryption = create_fake_encryption(storage: fake_storage, expected_decrypt_count: 2)
          # Ensure new files are encrypted.
          expect(fake_encryption).to receive(:encrypt_files).and_return(nil)

          # Certificate generator
          # Ensure a new certificate is generated.
          expect(Match::Generator).to receive(:generate_certificate).with(match_config, :distribution, fake_storage.working_directory, specific_cert_type: nil, pass_type_identifier: nil).and_return(new_stored_valid_cert_path)

          # Spaceship ensure helper
          spaceship_ensure = create_fake_spaceship_ensure
          begin # Ensure match checks validity of the new certificate.
            profile_type = Sigh.profile_type_for_distribution_type(
              platform: match_config[:platform],
              distribution_type: match_config[:type]
            )

            certificates_exists_params = {
              username: match_config[:username],
              certificate_ids: ['E7P4EE896K'],
              cached_certificates: fake_cache.certificates,
              platform: match_config[:platform],
              profile_type: profile_type
            }
            expect(spaceship_ensure).to receive(:certificates_exists).with(certificates_exists_params).and_return(true)
          end

          # Utils
          # The stored certificate is still valid, but expires within the 30 days.
          allow(Match::Utils).to receive(:is_cert_valid?).with(stored_invalid_cert_path).and_return(true)
          expect(Match::Utils).to receive(:cert_expires_within_days?).with(stored_invalid_cert_path, 30).and_return(true)

          # File system
          begin # Ensure old certificates are removed from the file system.
            expect(File).to receive(:delete).with(stored_invalid_cert_path).and_return(nil)
            expect(File).to receive(:delete).with(stored_invalid_key_path).and_return(nil)
          end

          # Extra
          begin # Ensure profiles are not created, not installed, and not validated.
            expect(Match::Generator).not_to receive(:generate_provisioning_profile)
            expect(FastlaneCore::ProvisioningProfile).not_to receive(:install)
            expect(spaceship_ensure).not_to receive(:profile_exists)
          end

          # WHEN
          Match::Runner.new.run(match_config)

          # THEN
          # Rely on expectations defined above.
        end

        it "decrypts the working directory again when saving a renewed certificate fails", requires_security: true do
          # GIVEN

          # Downloaded and decrypted storage location.
          repo_dir = "./match/spec/fixtures/invalid"
          #   Invalid cert and key
          stored_invalid_cert_path = "#{repo_dir}/certs/distribution/F7P4EE896K.cer"
          stored_invalid_key_path = "#{repo_dir}/certs/distribution/F7P4EE896K.p12"

          #   Valid cert
          new_stored_valid_cert_path = "./match/spec/fixtures/valid/certs/distribution/E7P4EE896K.cer"

          # match options
          match_test_options = {
            renew_expired_certs: true, # Current test suite.
            skip_provisioning_profiles: true # We test certificate renewal, not profile.
          }
          match_config = create_match_config_with_git_storage(extra_values: match_test_options)

          create_fake_cache

          # EXPECTATIONS

          # Storage
          fake_storage = create_fake_storage(match_config: match_config, repo_dir: repo_dir)
          # Ensure the immediate upload of the renewed certificate fails.
          expect(fake_storage).to receive(:save_changes!).and_raise("Couldn't push changes back to git")

          # Encryption
          # Ensure files are decrypted again even though saving them failed, so the
          # working directory is never left behind encrypted.
          fake_encryption = create_fake_encryption(storage: fake_storage, expected_decrypt_count: 2)
          expect(fake_encryption).to receive(:encrypt_files).and_return(nil)

          # Certificate generator
          # Ensure a new certificate is generated.
          expect(Match::Generator).to receive(:generate_certificate).with(match_config, :distribution, fake_storage.working_directory, specific_cert_type: nil, pass_type_identifier: nil).and_return(new_stored_valid_cert_path)

          create_fake_spaceship_ensure

          # Utils
          # Ensure match validates stored certificate and make it invalid for the current test suite.
          expect(Match::Utils).to receive(:is_cert_valid?).with(stored_invalid_cert_path).and_return(false)

          # File system
          begin # Ensure old certificates are removed from the file system.
            expect(File).to receive(:delete).with(stored_invalid_cert_path).and_return(nil)
            expect(File).to receive(:delete).with(stored_invalid_key_path).and_return(nil)
          end

          # WHEN / THEN
          expect do
            Match::Runner.new.run(match_config)
          end.to raise_error("Couldn't push changes back to git")
        end

        it "does not renew an outdated developer_id certificate when authenticated with an App Store Connect API token", requires_security: true do
          # GIVEN
          # `developer_id` certificates can't be renewed with a Connect API token
          # (account holder login is required), so match must not delete/regenerate
          # them even when `renew_expired_certs` is enabled.

          # Downloaded and decrypted storage location.
          repo_dir = "./match/spec/fixtures/invalid"
          stored_invalid_cert_path = "#{repo_dir}/certs/developer_id_application/F7P4EE896K.cer"

          # match options
          match_test_options = {
            type: "developer_id",
            renew_expired_certs: true,
            skip_provisioning_profiles: true # We test certificate renewal, not profile.
          }
          match_config = create_match_config_with_git_storage(extra_values: match_test_options)

          create_fake_cache

          # EXPECTATIONS

          # Authenticated with a Connect API token rather than account holder login.
          allow(Spaceship::ConnectAPI).to receive(:token).and_return("fake_api_token")

          # Storage
          fake_storage = create_fake_storage(match_config: match_config, repo_dir: repo_dir)
          # Ensure nothing is written back to storage.
          expect(fake_storage).not_to receive(:save_changes!)

          # Encryption
          create_fake_encryption(storage: fake_storage)

          # Spaceship ensure helper
          create_fake_spaceship_ensure

          # Utils
          # Stored certificate is invalid, but it must not be renewed via API.
          expect(Match::Utils).to receive(:is_cert_valid?).with(stored_invalid_cert_path).and_return(false)

          # Ensure the certificate is neither removed nor regenerated.
          expect(File).not_to receive(:delete)
          expect(Match::Generator).not_to receive(:generate_certificate)

          # WHEN / THEN
          expect do
            Match::Runner.new.run(match_config)
          end.to raise_error("Your certificate 'F7P4EE896K.cer' is not valid, please check end date and renew it if necessary")
        end

        it "skips provisioning profiles when skip_provisioning_profiles set to true", requires_security: true do
          git_url = "https://github.com/fastlane/fastlane/tree/master/certificates"
          values = {
            app_identifier: "tools.fastlane.app",
            type: "appstore",
            git_url: git_url,
            shallow_clone: true,
            username: "flapple@something.com",
            skip_provisioning_profiles: true
          }

          config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
          repo_dir = Dir.mktmpdir
          cert_path = File.join(repo_dir, "something.cer")

          create_fake_cache

          fake_storage = +"fake_storage"
          expect(Match::Storage::GitStorage).to receive(:configure).with({
            git_url: git_url,
            shallow_clone: true,
            skip_docs: false,
            git_branch: "master",
            git_full_name: nil,
            git_user_email: nil,
            clone_branch_directly: false,
            git_basic_authorization: nil,
            git_bearer_authorization: nil,
            git_private_key: nil,
            type: config[:type],
            platform: config[:platform]
          }).and_return(fake_storage)

          expect(fake_storage).to receive(:download).and_return(nil)
          expect(fake_storage).to receive(:clear_changes).and_return(nil)
          allow(fake_storage).to receive(:working_directory).and_return(repo_dir)
          allow(fake_storage).to receive(:prefixed_working_directory).and_return(repo_dir)
          expect(Match::Generator).to receive(:generate_certificate).with(config, :distribution, fake_storage.working_directory, specific_cert_type: nil, pass_type_identifier: nil).and_return(cert_path)
          expect(Match::Generator).to_not(receive(:generate_provisioning_profile))
          expect(FastlaneCore::ProvisioningProfile).to_not(receive(:install))
          # The new certificate is uploaded to storage right after being created,
          # so there is nothing left to save at the end of the run
          expect(fake_storage).to receive(:save_changes!).with(
            files_to_commit: [
              File.join(repo_dir, "something.cer"),
              File.join(repo_dir, "something.p12") # this is important, as a cert consists out of 2 files
            ],
            files_to_delete: [],
            clear_working_directory: false
          )

          spaceship = +"spaceship"
          allow(spaceship).to receive(:team_id).and_return("")
          expect(Match::SpaceshipEnsure).to receive(:new).and_return(spaceship)
          expect(spaceship).to receive(:certificates_exists).and_return(true)
          expect(spaceship).to_not(receive(:profile_exists))
          expect(spaceship).to receive(:bundle_identifier_exists).and_return(true)

          Match::Runner.new.run(config)
          # Nothing to check after the run
        end

        it "fails because enterprise type requested without in_house credentials", requires_security: true do
          git_url = "https://github.com/fastlane/fastlane/tree/master/certificates"
          values = {
            app_identifier: "tools.fastlane.app",
            type: "enterprise",
            git_url: git_url,
            username: "flapple@something.com",
            readonly: false
          }

          config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
          repo_dir = "./match/spec/fixtures/existing"
          cert_path = "./match/spec/fixtures/existing/certs/distribution/E7P4EE896K.cer"
          key_path = "./match/spec/fixtures/existing/certs/distribution/E7P4EE896K.p12"

          create_fake_cache

          fake_storage = create_fake_storage(match_config: config, repo_dir: repo_dir)

          fake_encryption = +"fake_encryption"
          expect(Match::Encryption::OpenSSL).to receive(:new).with(keychain_name: fake_storage.git_url, working_directory: fake_storage.working_directory, force_legacy_encryption: false).and_return(fake_encryption)
          expect(fake_encryption).to receive(:decrypt_files).and_return(nil)

          client = +"client"
          expect(Match::SpaceshipEnsure).to receive(:new)
          expect(Spaceship::ConnectAPI).to receive(:client).and_return(client)
          allow(client).to receive(:in_house?).and_return(false)

          expect do
            Match::Runner.new.run(config)
          end.to raise_error("You defined the profile type 'enterprise', but your Apple account doesn't support In-House profiles")
        end
      end
    end

    describe "pass_type_id type" do
      before do
        allow(FastlaneCore::Helper).to receive(:mac?).and_return(true)
        allow(FastlaneCore::Helper).to receive(:xcode_at_least?).and_return(true)
        stub_const('ENV', { "MATCH_PASSWORD" => '2"QAHg@v(Qp{=*n^' })
      end

      # A certificate and key in storage, with the Pass Type ID in the subject as Apple writes it
      def store_pass_certificate(path, pass_type_identifier)
        key = OpenSSL::PKey::RSA.new(2048)
        cert = OpenSSL::X509::Certificate.new
        cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/UID=#{pass_type_identifier}/CN=Pass Type ID: #{pass_type_identifier}/OU=ABCDE12345/C=US")
        cert.public_key = key.public_key
        cert.not_before = Time.now
        cert.not_after = Time.now + 3600
        cert.sign(key, OpenSSL::Digest.new("SHA256"))
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, cert.to_der)
        File.write(path.sub(".cer", ".p12"), "key")
        path
      end

      it "creates a pass type id certificate and skips provisioning profiles", requires_security: true do
        git_url = "https://github.com/fastlane/fastlane/tree/master/certificates"
        values = {
          app_identifier: "pass.com.example.mypass",
          type: "pass_type_id",
          git_url: git_url,
          username: "flapple@something.com"
        }

        config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
        repo_dir = Dir.mktmpdir
        cert_path = File.join(repo_dir, "something.cer")

        create_fake_cache
        fake_storage = create_fake_storage(match_config: config, repo_dir: repo_dir)

        expect(Match::Generator).to receive(:generate_certificate).with(config, :pass_type_id, repo_dir, specific_cert_type: nil, pass_type_identifier: "pass.com.example.mypass").and_return(cert_path)
        expect(Match::Generator).not_to receive(:generate_provisioning_profile)

        expect(fake_storage).to receive(:save_changes!).with(
          files_to_commit: [
            cert_path,
            File.join(repo_dir, "something.p12")
          ],
          files_to_delete: [],
          clear_working_directory: false
        )

        spaceship = +"spaceship"
        allow(spaceship).to receive(:team_id).and_return("")
        expect(Match::SpaceshipEnsure).to receive(:new).and_return(spaceship)
        expect(spaceship).to receive(:pass_type_id_exists).with(username: "flapple@something.com", pass_type_identifier: "pass.com.example.mypass").and_return(true)
        expect(spaceship).not_to receive(:bundle_identifier_exists)
        expect(spaceship).to receive(:certificates_exists).and_return(true)

        Match::Runner.new.run(config)
      end

      it "renews an expired pass type id certificate when authenticated with an App Store Connect API token", requires_security: true do
        values = {
          app_identifier: "pass.com.example.mypass",
          type: "pass_type_id",
          git_url: "https://github.com/fastlane/fastlane/tree/master/certificates",
          username: "flapple@something.com",
          renew_expired_certs: true
        }
        config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
        repo_dir = Dir.mktmpdir
        expired_cert_path = store_pass_certificate(File.join(repo_dir, "certs", "pass_type_id", "EXPIRED.cer"), "pass.com.example.mypass")
        expired_key_path = File.join(repo_dir, "certs", "pass_type_id", "EXPIRED.p12")
        new_cert_path = File.join(repo_dir, "certs", "pass_type_id", "NEW.cer")

        allow(Spaceship::ConnectAPI).to receive(:token).and_return("fake_api_token")
        create_fake_cache
        fake_storage = create_fake_storage(match_config: config, repo_dir: repo_dir)
        fake_encryption = create_fake_encryption(storage: fake_storage, expected_decrypt_count: 2)
        expect(fake_encryption).to receive(:encrypt_files).and_return(nil)

        expect(Match::Utils).to receive(:is_cert_valid?).with(expired_cert_path).and_return(false)
        expect(Match::Generator).to receive(:generate_certificate).with(config, :pass_type_id, repo_dir, specific_cert_type: nil, pass_type_identifier: "pass.com.example.mypass").and_return(new_cert_path)
        expect(fake_storage).to receive(:save_changes!).with(
          files_to_commit: [new_cert_path, new_cert_path.sub(".cer", ".p12")],
          files_to_delete: [expired_cert_path, expired_key_path],
          clear_working_directory: false
        )

        spaceship = +"spaceship"
        allow(spaceship).to receive(:team_id).and_return("")
        expect(Match::SpaceshipEnsure).to receive(:new).and_return(spaceship)
        allow(spaceship).to receive(:pass_type_id_exists).and_return(true)
        allow(spaceship).to receive(:certificates_exists).and_return(true)

        Match::Runner.new.run(config)
      end

      it "checks a stored pass type id certificate is installed as an identity, not a code signing one", requires_security: true do
        values = {
          app_identifier: "pass.com.example.mypass",
          type: "pass_type_id",
          git_url: "https://github.com/fastlane/fastlane/tree/master/certificates",
          username: "flapple@something.com"
        }
        config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
        repo_dir = Dir.mktmpdir
        cert_path = store_pass_certificate(File.join(repo_dir, "certs", "pass_type_id", "VALID.cer"), "pass.com.example.mypass")

        create_fake_cache
        fake_storage = create_fake_storage(match_config: config, repo_dir: repo_dir)
        create_fake_encryption(storage: fake_storage)
        expect(fake_storage).not_to receive(:save_changes!)

        allow(Match::Utils).to receive(:is_cert_valid?).with(cert_path).and_return(true)
        expect(FastlaneCore::CertChecker).to receive(:installed_identity?).with(cert_path, in_keychain: nil).and_return(true)
        expect(FastlaneCore::CertChecker).not_to receive(:installed?)
        expect(Match::Utils).not_to receive(:import)
        allow(Match::Utils).to receive(:get_cert_info).and_return([])
        allow(Match::TablePrinter).to receive(:print_certificate_info)

        spaceship = +"spaceship"
        allow(spaceship).to receive(:team_id).and_return("")
        expect(Match::SpaceshipEnsure).to receive(:new).and_return(spaceship)
        allow(spaceship).to receive(:pass_type_id_exists).and_return(true)
        allow(spaceship).to receive(:certificates_exists).and_return(true)

        Match::Runner.new.run(config)
      end

      it "syncs a certificate for each pass type identifier, picked by the identifier in its subject", requires_security: true do
        values = {
          app_identifier: ["pass.com.example.a", "pass.com.example.b"],
          type: "pass_type_id",
          git_url: "https://github.com/fastlane/fastlane/tree/master/certificates",
          username: "flapple@something.com"
        }
        config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
        repo_dir = Dir.mktmpdir
        cert_a = store_pass_certificate(File.join(repo_dir, "certs", "pass_type_id", "CERTA.cer"), "pass.com.example.a")
        store_pass_certificate(File.join(repo_dir, "certs", "pass_type_id", "OTHER.cer"), "pass.com.example.other")
        cert_b = File.join(repo_dir, "certs", "pass_type_id", "CERTB.cer")

        create_fake_cache
        fake_storage = create_fake_storage(match_config: config, repo_dir: repo_dir)
        fake_encryption = create_fake_encryption(storage: fake_storage, expected_decrypt_count: 2)
        expect(fake_encryption).to receive(:encrypt_files).and_return(nil)

        # pass.com.example.b has no certificate: one is created for it, not taken from the other passes
        expect(Match::Generator).to receive(:generate_certificate).with(config, :pass_type_id, repo_dir, specific_cert_type: nil, pass_type_identifier: "pass.com.example.b").and_return(cert_b)
        expect(Match::Generator).not_to receive(:generate_certificate).with(anything, anything, anything, hash_including(pass_type_identifier: "pass.com.example.a"))
        expect(fake_storage).to receive(:save_changes!).with(files_to_commit: [cert_b, cert_b.sub(".cer", ".p12")], files_to_delete: [], clear_working_directory: false)

        allow(Match::Utils).to receive(:is_cert_valid?).and_return(true)
        expect(FastlaneCore::CertChecker).to receive(:installed_identity?).with(cert_a, in_keychain: nil).and_return(true)
        allow(Match::Utils).to receive(:get_cert_info).and_return([])
        allow(Match::TablePrinter).to receive(:print_certificate_info)

        spaceship = +"spaceship"
        allow(spaceship).to receive(:team_id).and_return("")
        expect(Match::SpaceshipEnsure).to receive(:new).and_return(spaceship)
        expect(spaceship).to receive(:pass_type_id_exists).with(username: "flapple@something.com", pass_type_identifier: "pass.com.example.a").and_return(true)
        expect(spaceship).to receive(:pass_type_id_exists).with(username: "flapple@something.com", pass_type_identifier: "pass.com.example.b").and_return(true)
        expect(spaceship).to receive(:certificates_exists).with(hash_including(certificate_ids: ["CERTA", "CERTB"])).and_return(true)

        Match::Runner.new.run(config)
      end
    end

    describe '#select_cert_or_key' do
      let(:runner) { Match::Runner.new }
      let(:cert_paths) do
        [
          "/fake/certs/distribution/AAAA111111.cer",
          "/fake/certs/distribution/BBBB222222.cer",
          "/fake/certs/distribution/CCCC333333.cer"
        ]
      end
      let(:key_paths) do
        [
          "/fake/certs/distribution/AAAA111111.p12",
          "/fake/certs/distribution/BBBB222222.p12"
        ]
      end

      it "returns the last path when no certificate_id is provided" do
        result = runner.send(:select_cert_or_key, paths: cert_paths)
        expect(result).to eq("/fake/certs/distribution/CCCC333333.cer")
      end

      it "returns the last path when certificate_id is nil" do
        result = runner.send(:select_cert_or_key, paths: cert_paths, certificate_id: nil)
        expect(result).to eq("/fake/certs/distribution/CCCC333333.cer")
      end

      it "returns the last path when certificate_id is an empty string" do
        result = runner.send(:select_cert_or_key, paths: cert_paths, certificate_id: "")
        expect(result).to eq("/fake/certs/distribution/CCCC333333.cer")
      end

      it "returns the last path when certificate_id is whitespace-only" do
        result = runner.send(:select_cert_or_key, paths: cert_paths, certificate_id: "  ")
        expect(result).to eq("/fake/certs/distribution/CCCC333333.cer")
      end

      it "selects the matching path when certificate_id matches exactly" do
        result = runner.send(:select_cert_or_key, paths: cert_paths, certificate_id: "BBBB222222")
        expect(result).to eq("/fake/certs/distribution/BBBB222222.cer")
      end

      it "does not substring-match certificate_id" do
        expect do
          runner.send(:select_cert_or_key, paths: cert_paths, certificate_id: "BBBB")
        end.to raise_error(FastlaneCore::Interface::FastlaneError, "No certificate or key found for certificate_id 'BBBB'")
      end

      it "raises an error when certificate_id does not match any path" do
        expect do
          runner.send(:select_cert_or_key, paths: cert_paths, certificate_id: "NONEXISTENT")
        end.to raise_error(FastlaneCore::Interface::FastlaneError, "No certificate or key found for certificate_id 'NONEXISTENT'")
      end

      it "works with .p12 key paths" do
        result = runner.send(:select_cert_or_key, paths: key_paths, certificate_id: "AAAA111111")
        expect(result).to eq("/fake/certs/distribution/AAAA111111.p12")
      end
    end

    describe '#fetch_certificate certificate_id param resolution' do
      let(:runner) { Match::Runner.new }

      before do
        allow(Spaceship::ConnectAPI).to receive(:token).and_return("fake_token")
      end

      it "uses certificate_id param to select the correct certificate" do
        Dir.mktmpdir do |dir|
          # Create two certs and keys
          cert_dir = File.join(dir, "certs", "distribution")
          FileUtils.mkdir_p(cert_dir)
          File.write(File.join(cert_dir, "FIRST11111.cer"), "cert1")
          File.write(File.join(cert_dir, "FIRST11111.p12"), "key1")
          File.write(File.join(cert_dir, "SECOND2222.cer"), "cert2")
          File.write(File.join(cert_dir, "SECOND2222.p12"), "key2")

          allow(runner).to receive(:prefixed_working_directory).and_return(dir)
          allow(Match::Utils).to receive(:is_cert_valid?).and_return(true)
          allow(Match::Utils).to receive(:get_cert_info).and_return([["Common Name", "test"]])
          allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)

          values = {
            app_identifier: "com.test.app",
            type: "appstore",
            git_url: "https://example.com",
            certificate_id: "FIRST11111"
          }
          config = FastlaneCore::Configuration.create(Match::Options.available_options, values)

          cert_id = runner.send(:fetch_certificate, params: config)
          expect(cert_id).to eq("FIRST11111")
        end
      end

      it "uses MATCH_CERTIFICATE_ID env var for backward compatibility" do
        Dir.mktmpdir do |dir|
          cert_dir = File.join(dir, "certs", "distribution")
          FileUtils.mkdir_p(cert_dir)
          File.write(File.join(cert_dir, "FIRST11111.cer"), "cert1")
          File.write(File.join(cert_dir, "FIRST11111.p12"), "key1")
          File.write(File.join(cert_dir, "SECOND2222.cer"), "cert2")
          File.write(File.join(cert_dir, "SECOND2222.p12"), "key2")

          allow(runner).to receive(:prefixed_working_directory).and_return(dir)
          allow(Match::Utils).to receive(:is_cert_valid?).and_return(true)
          allow(Match::Utils).to receive(:get_cert_info).and_return([["Common Name", "test"]])
          allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)

          ENV['MATCH_CERTIFICATE_ID'] = 'FIRST11111'
          begin
            values = {
              app_identifier: "com.test.app",
              type: "appstore",
              git_url: "https://example.com"
            }
            config = FastlaneCore::Configuration.create(Match::Options.available_options, values)

            cert_id = runner.send(:fetch_certificate, params: config)
            expect(cert_id).to eq("FIRST11111")
          ensure
            ENV.delete('MATCH_CERTIFICATE_ID')
          end
        end
      end

      it "prefers explicit param over env var" do
        Dir.mktmpdir do |dir|
          cert_dir = File.join(dir, "certs", "distribution")
          FileUtils.mkdir_p(cert_dir)
          File.write(File.join(cert_dir, "FIRST11111.cer"), "cert1")
          File.write(File.join(cert_dir, "FIRST11111.p12"), "key1")
          File.write(File.join(cert_dir, "SECOND2222.cer"), "cert2")
          File.write(File.join(cert_dir, "SECOND2222.p12"), "key2")

          allow(runner).to receive(:prefixed_working_directory).and_return(dir)
          allow(Match::Utils).to receive(:is_cert_valid?).and_return(true)
          allow(Match::Utils).to receive(:get_cert_info).and_return([["Common Name", "test"]])
          allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)

          ENV['MATCH_CERTIFICATE_ID'] = 'SECOND2222'
          begin
            values = {
              app_identifier: "com.test.app",
              type: "appstore",
              git_url: "https://example.com",
              certificate_id: "FIRST11111"
            }
            config = FastlaneCore::Configuration.create(Match::Options.available_options, values)

            cert_id = runner.send(:fetch_certificate, params: config)
            expect(cert_id).to eq("FIRST11111")
          ensure
            ENV.delete('MATCH_CERTIFICATE_ID')
          end
        end
      end

      it "imports the matching .p12 key when certificate_id is set and on macOS" do
        Dir.mktmpdir do |dir|
          cert_dir = File.join(dir, "certs", "distribution")
          FileUtils.mkdir_p(cert_dir)
          File.write(File.join(cert_dir, "FIRST11111.cer"), "cert1")
          File.write(File.join(cert_dir, "FIRST11111.p12"), "key1")
          File.write(File.join(cert_dir, "SECOND2222.cer"), "cert2")
          File.write(File.join(cert_dir, "SECOND2222.p12"), "key2")

          allow(runner).to receive(:prefixed_working_directory).and_return(dir)
          allow(Match::Utils).to receive(:is_cert_valid?).and_return(true)
          allow(Match::Utils).to receive(:get_cert_info).and_return([["Common Name", "test"]])
          allow(FastlaneCore::Helper).to receive(:mac?).and_return(true)
          allow(FastlaneCore::CertChecker).to receive(:installed?).and_return(false)

          expected_cert_path = File.join(cert_dir, "FIRST11111.cer")
          expected_key_path = File.join(cert_dir, "FIRST11111.p12")

          expect(Match::Utils).to receive(:import).with(expected_cert_path, "login.keychain", password: nil, skip_set_partition_list: false).ordered
          expect(Match::Utils).to receive(:import).with(expected_key_path, "login.keychain", password: nil, skip_set_partition_list: false).ordered

          values = {
            app_identifier: "com.test.app",
            type: "appstore",
            git_url: "https://example.com",
            certificate_id: "FIRST11111"
          }
          config = FastlaneCore::Configuration.create(Match::Options.available_options, values)

          cert_id = runner.send(:fetch_certificate, params: config)
          expect(cert_id).to eq("FIRST11111")
        end
      end

      it "passes skip_set_partition_list on when installing the stored certificate and key" do
        Dir.mktmpdir do |dir|
          cert_dir = File.join(dir, "certs", "distribution")
          FileUtils.mkdir_p(cert_dir)
          File.write(File.join(cert_dir, "FIRST11111.cer"), "cert1")
          File.write(File.join(cert_dir, "FIRST11111.p12"), "key1")

          allow(runner).to receive(:prefixed_working_directory).and_return(dir)
          allow(Match::Utils).to receive(:is_cert_valid?).and_return(true)
          allow(Match::Utils).to receive(:get_cert_info).and_return([["Common Name", "test"]])
          allow(FastlaneCore::Helper).to receive(:mac?).and_return(true)
          allow(FastlaneCore::CertChecker).to receive(:installed?).and_return(false)

          expect(Match::Utils).to receive(:import).with(File.join(cert_dir, "FIRST11111.cer"), "login.keychain", password: nil, skip_set_partition_list: true).ordered
          expect(Match::Utils).to receive(:import).with(File.join(cert_dir, "FIRST11111.p12"), "login.keychain", password: nil, skip_set_partition_list: true).ordered

          values = {
            app_identifier: "com.test.app",
            type: "appstore",
            git_url: "https://example.com",
            skip_set_partition_list: true
          }
          config = FastlaneCore::Configuration.create(Match::Options.available_options, values)

          runner.send(:fetch_certificate, params: config)
        end
      end

      it "ignores certificate_id when fetching additional cert types" do
        Dir.mktmpdir do |dir|
          # Primary cert type directory with the target certificate
          primary_dir = File.join(dir, "certs", "distribution")
          FileUtils.mkdir_p(primary_dir)
          File.write(File.join(primary_dir, "FIRST11111.cer"), "cert1")
          File.write(File.join(primary_dir, "FIRST11111.p12"), "key1")

          # Additional cert type directory with different certificates
          additional_dir = File.join(dir, "certs", "mac_installer_distribution")
          FileUtils.mkdir_p(additional_dir)
          File.write(File.join(additional_dir, "INSTALLER1.cer"), "cert2")
          File.write(File.join(additional_dir, "INSTALLER1.p12"), "key2")
          File.write(File.join(additional_dir, "INSTALLER2.cer"), "cert3")
          File.write(File.join(additional_dir, "INSTALLER2.p12"), "key3")

          allow(runner).to receive(:prefixed_working_directory).and_return(dir)
          allow(Match::Utils).to receive(:is_cert_valid?).and_return(true)
          allow(Match::Utils).to receive(:get_cert_info).and_return([["Common Name", "test"]])
          allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)

          values = {
            app_identifier: "com.test.app",
            type: "appstore",
            git_url: "https://example.com",
            certificate_id: "FIRST11111"
          }
          config = FastlaneCore::Configuration.create(Match::Options.available_options, values)

          # Primary cert should use certificate_id
          cert_id = runner.send(:fetch_certificate, params: config)
          expect(cert_id).to eq("FIRST11111")

          # Additional cert type should ignore certificate_id and pick the last cert
          additional_cert_id = runner.send(:fetch_certificate, params: config, specific_cert_type: "mac_installer_distribution")
          expect(additional_cert_id).to eq("INSTALLER2")
        end
      end
    end

    describe '#fetch_provisioning_profile with several certificates in storage' do
      let(:runner) { Match::Runner.new }
      let(:dir) { Dir.mktmpdir }
      let(:profile_path) { File.join(dir, "profiles", "appstore", "AppStore_com.test.app.mobileprovision") }
      let(:certificates) { ["FIRST11111", "SECOND2222"].to_h { |id| [id, create_certificate(id)] } }

      def create_certificate(name)
        key = OpenSSL::PKey::RSA.new(2048)
        certificate = OpenSSL::X509::Certificate.new
        certificate.subject = certificate.issuer = OpenSSL::X509::Name.parse("/CN=#{name}")
        certificate.not_before = Time.now
        certificate.not_after = Time.now + 3600
        certificate.public_key = key.public_key
        certificate.sign(key, OpenSSL::Digest.new("SHA256"))
      end

      def fetch_profile(**options)
        values = { app_identifier: "com.test.app", type: "appstore", git_url: "https://example.com" }.merge(options)
        config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
        runner.send(:fetch_provisioning_profile, params: config, profile_type: nil, certificate_id: "SECOND2222", app_identifier: "com.test.app")
      end

      def stub_profile_certificates(*ids)
        allow(FastlaneCore::ProvisioningProfile).to receive(:parse).and_return({
          "UUID" => "uuid",
          "Name" => "match AppStore com.test.app",
          "TeamIdentifier" => ["TEAM"],
          "DeveloperCertificates" => ids.map { |id| StringIO.new(certificates[id].to_der) }
        })
      end

      before do
        FileUtils.mkdir_p([File.join(dir, "certs", "distribution"), File.dirname(profile_path)])
        certificates.each { |id, certificate| File.binwrite(File.join(dir, "certs", "distribution", "#{id}.cer"), certificate.to_der) }
        File.write(profile_path, "profile")

        runner.files_to_commit = []
        allow(runner).to receive(:prefixed_working_directory).and_return(dir)
        allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)
        allow(Match::Utils).to receive(:fill_environment)
      end

      after { FileUtils.remove_entry(dir) }

      it "recreates a profile that doesn't include the selected certificate" do
        stub_profile_certificates("FIRST11111")
        expect(Match::Generator).to receive(:generate_provisioning_profile).with(hash_including(certificate_id: "SECOND2222", force: true)).and_return(profile_path)

        fetch_profile
        expect(runner.files_to_commit).to eq([profile_path])
      end

      it "deletes the old profile on the portal before it recreates the profile" do
        stub_profile_certificates("FIRST11111")
        portal_profile = instance_double(Spaceship::ConnectAPI::Profile)
        runner.spaceship = instance_double(Match::SpaceshipEnsure)
        runner.cache = instance_double(Match::Portal::Cache, portal_profile: portal_profile, forget_portal_profile: nil)

        expect(portal_profile).to receive(:delete!).once.ordered
        expect(Match::Generator).to receive(:generate_provisioning_profile).ordered.and_return(profile_path)

        fetch_profile
      end

      it "warns about a profile that doesn't include the selected certificate in readonly mode" do
        stub_profile_certificates("FIRST11111")
        expect(Match::Generator).not_to receive(:generate_provisioning_profile)
        allow(FastlaneCore::UI).to receive(:important)
        expect(FastlaneCore::UI).to receive(:important).with(/doesn't include the certificate 'SECOND2222'/)
        expect(FastlaneCore::UI).to receive(:important).with(/Run match without `readonly` to recreate the profile/)

        expect(fetch_profile(readonly: true)).to eq("uuid")
      end

      it "mentions force_for_new_certificates in readonly mode with include_all_certificates" do
        stub_profile_certificates("FIRST11111")
        allow(FastlaneCore::UI).to receive(:important)
        expect(FastlaneCore::UI).to receive(:important).with(/Run match without `readonly` and with `force_for_new_certificates` to recreate the profile/)

        expect(fetch_profile(readonly: true, include_all_certificates: true)).to eq("uuid")
      end

      it "keeps a profile that includes the selected certificate" do
        stub_profile_certificates("FIRST11111", "SECOND2222")
        expect(Match::Generator).not_to receive(:generate_provisioning_profile)

        expect(fetch_profile).to eq("uuid")
        expect(runner.files_to_commit).to be_empty
      end
    end

    describe '#fetch_certificate output_path' do
      let(:runner) { Match::Runner.new }

      around do |example|
        old_umask = File.umask(0o022)
        begin
          example.run
        ensure
          File.umask(old_umask)
        end
      end

      def fetch_into(output_path, dir)
        cert_dir = File.join(dir, "certs", "distribution")
        FileUtils.mkdir_p(cert_dir)
        File.write(File.join(cert_dir, "FIRST11111.cer"), "cert1")
        File.write(File.join(cert_dir, "FIRST11111.p12"), "key1")

        allow(Spaceship::ConnectAPI).to receive(:token).and_return("fake_token")
        allow(runner).to receive(:prefixed_working_directory).and_return(dir)
        allow(Match::Utils).to receive(:is_cert_valid?).and_return(true)
        allow(Match::Utils).to receive(:get_cert_info).and_return([["Common Name", "test"]])
        allow(FastlaneCore::Helper).to receive(:mac?).and_return(false)

        values = { app_identifier: "com.test.app", type: "appstore", git_url: "https://example.com", output_path: output_path }
        config = FastlaneCore::Configuration.create(Match::Options.available_options, values)
        runner.send(:fetch_certificate, params: config)
      end

      it "copies the private key readable only by its owner" do
        Dir.mktmpdir do |dir|
          output_path = File.join(dir, "out")
          FileUtils.mkdir_p(output_path)
          fetch_into(output_path, File.join(dir, "repo"))
          expect(File.stat(File.join(output_path, "FIRST11111.p12")).mode & 0o777).to eq(0o600) unless FastlaneCore::Helper.windows?
          expect(File.stat(File.join(output_path, "FIRST11111.cer")).mode & 0o777).to eq(0o644) unless FastlaneCore::Helper.windows?
        end
      end

      it "makes an existing private key copy readable only by its owner" do
        Dir.mktmpdir do |dir|
          output_path = File.join(dir, "out")
          FileUtils.mkdir_p(output_path)
          key_copy = File.join(output_path, "FIRST11111.p12")
          File.write(key_copy, "old")
          File.chmod(0o644, key_copy)
          fetch_into(output_path, File.join(dir, "repo"))
          expect(File.read(key_copy)).to eq("key1")
          expect(File.stat(key_copy).mode & 0o777).to eq(0o600) unless FastlaneCore::Helper.windows?
        end
      end
    end
  end
end

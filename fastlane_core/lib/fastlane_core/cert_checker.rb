require 'tempfile'
require 'openssl'
require 'security'

require_relative 'features'
require_relative 'helper'

# WWDR Intermediate Certificates in https://www.apple.com/certificateauthority/
WWDRCA_CERTIFICATES = [
  {
    alias: 'G2',
    sha256: '9ed4b3b88c6a339cf1387895bda9ca6ea31a6b5ce9edf7511845923b0c8ac94c',
    expires_at: Time.utc(2029, 5, 6, 23, 43, 24),
    url: 'https://www.apple.com/certificateauthority/AppleWWDRCAG2.cer'
  },
  {
    alias: 'G3',
    sha256: 'dcf21878c77f4198e4b4614f03d696d89c66c66008d4244e1b99161aac91601f',
    expires_at: Time.utc(2030, 2, 20),
    url: 'https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer'
  },
  {
    alias: 'G4',
    sha256: 'ea4757885538dd8cb59ff4556f676087d83c85e70902c122e42c0808b5bce14c',
    expires_at: Time.utc(2030, 12, 10),
    url: 'https://www.apple.com/certificateauthority/AppleWWDRCAG4.cer'
  },
  {
    alias: 'G5',
    sha256: '53fd008278e5a595fe1e908ae9c5e5675f26243264a5a6438c023e3ce2870760',
    expires_at: Time.utc(2030, 12, 10),
    url: 'https://www.apple.com/certificateauthority/AppleWWDRCAG5.cer'
  },
  {
    alias: 'G6',
    sha256: 'bdd4ed6e74691f0c2bfd01be0296197af1379e0418e2d300efa9c3bef642ca30',
    expires_at: Time.utc(2036, 3, 19),
    url: 'https://www.apple.com/certificateauthority/AppleWWDRCAG6.cer'
  },
  {
    alias: 'DEV-ID-G1',
    sha256: '7afc9d01a62f03a2de9637936d4afe68090d2de18d03f29c88cfb0b1ba63587f',
    expires_at: Time.utc(2027, 2, 1, 22, 12, 15),
    url: 'https://www.apple.com/certificateauthority/DeveloperIDCA.cer'
  },
  {
    alias: 'DEV-ID-G2',
    sha256: 'f16cd3c54c7f83cea4bf1a3e6a0819c8aaa8e4a1528fd144715f350643d2df3a',
    expires_at: Time.utc(2031, 9, 17),
    url: 'https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer'
  }
]

# Common names of the certificates in `WWDRCA_CERTIFICATES`. The WWDR
# certificates (G2-G6) and the Developer ID certificates (DEV-ID-G1,
# DEV-ID-G2) use different common names, so each of them has to be queried
# separately when looking up the installed certificates
WWDRCA_CERTIFICATE_NAMES = [
  'Apple Worldwide Developer Relations',
  'Developer ID Certification Authority'
]

module FastlaneCore
  # This class checks if a specific certificate is installed on the current mac
  class CertChecker
    def self.installed?(path, in_keychain: nil)
      UI.user_error!("Could not find file '#{path}'") unless File.exist?(path)

      in_keychain &&= FastlaneCore::Helper.keychain_path(in_keychain)
      ids = installed_identities(in_keychain: in_keychain)
      ids += installed_installers(in_keychain: in_keychain)
      finger_print = sha1_fingerprint(path)

      return ids.include?(finger_print)
    end

    # For certificates that are not for code signing, such as pass type ID and Apple Pay ones:
    # looks for a valid identity under the basic policy instead of the code signing one
    def self.installed_identity?(path, in_keychain: nil)
      UI.user_error!("Could not find file '#{path}'") unless File.exist?(path)

      in_keychain &&= FastlaneCore::Helper.keychain_path(in_keychain)
      install_missing_wwdr_certificates(in_keychain: in_keychain)
      finger_print = sha1_fingerprint(path)
      return true if Security::Identity.find(policy: nil, keychain: in_keychain).map(&:sha1).include?(finger_print)

      invalid = Security::Identity.find(policy: nil, valid_only: false, keychain: in_keychain).find { |identity| identity.sha1 == finger_print && identity.status }
      UI.error("The certificate '#{path}' is in the keychain, but macOS does not accept it: #{invalid.status}") if invalid
      false
    rescue Security::Error => e
      UI.error("Could not list the identities: #{e.message}")
      false
    end

    # Legacy Method, use `installed?` instead
    def self.is_installed?(path)
      installed?(path)
    end

    def self.installed_identities(in_keychain: nil)
      install_missing_wwdr_certificates(in_keychain: in_keychain)

      identities = available_identities(in_keychain: in_keychain)
      if identities.empty?
        UI.error([
          "There are no local code signing identities found.",
          "You can run" + " `security find-identity -v -p codesigning #{in_keychain}".rstrip + "` to get this output.",
          "This Stack Overflow thread has more information: https://stackoverflow.com/q/35390072/774.",
          "(Check in Keychain Access for an expired WWDR certificate: https://stackoverflow.com/a/35409835/774 has more info.)"
        ].join("\n"))
      end

      identities.reject { |identity| identity.status.to_s.include?("REVOKED") }.map(&:sha1)
    end

    def self.installed_installers(in_keychain: nil)
      ["3rd Party Mac Developer Installer", "Developer ID Installer"].flat_map do |name|
        find_certificates(name, keychain: in_keychain).map(&:sha1)
      end
    end

    def self.available_identities(in_keychain: nil)
      Security::Identity.find(keychain: in_keychain)
    rescue Security::Error => e
      UI.error("Could not list the code signing identities: #{e.message}")
      []
    end

    def self.find_certificates(name, keychain: nil)
      Security::Certificate.find(name: name, keychain: keychain)
    rescue Security::Error => e
      UI.error("Could not search for '#{name}' certificates: #{e.message}")
      []
    end

    def self.installed_wwdr_certificates(keychain: nil)
      keychain ||= wwdr_keychain # backwards compatibility

      # A single `security find-certificate` call can only match one common
      # name, so query the keychain once per common name used by the certificates
      installed_certs = WWDRCA_CERTIFICATE_NAMES.flat_map do |certificate_name|
        find_certificates(certificate_name, keychain: keychain).map(&:pem)
      end

      # Get the alias (see `WWDRCA_CERTIFICATES`) of the installed WWDRCA certificates
      installed_certs
        .map do |pem|
          sha256 = Digest::SHA256.hexdigest(OpenSSL::X509::Certificate.new(pem).to_der)
          WWDRCA_CERTIFICATES.find { |c| c[:sha256].casecmp?(sha256) }&.fetch(:alias)
        end
        .compact
        .uniq
    end

    def self.install_missing_wwdr_certificates(in_keychain: nil)
      # Install all Worldwide Developer Relations Intermediate Certificates listed here: https://www.apple.com/certificateauthority/
      keychain = in_keychain || wwdr_keychain
      # An expired certificate is never installed, so leave it out instead of downloading it on every run
      current = WWDRCA_CERTIFICATES.select { |c| c[:expires_at] > Time.now }.map { |c| c[:alias] }
      missing = current - installed_wwdr_certificates(keychain: keychain)
      missing.each do |cert_alias|
        install_wwdr_certificate(cert_alias, keychain: keychain)
      end
      missing.count
    end

    def self.install_wwdr_certificate(cert_alias, keychain: nil)
      listed = WWDRCA_CERTIFICATES.find { |c| c[:alias] == cert_alias }
      # The SHA-256 pin fixes the certificate, and with it its expiry date, so this is known before downloading
      if listed.fetch(:expires_at) < Time.now
        UI.important("Not installing WWDR certificate '#{cert_alias}': it expired on #{listed[:expires_at].strftime('%Y-%m-%d')}")
        return false
      end

      url = listed.fetch(:url)
      file = Tempfile.new([File.basename(url, ".cer"), ".cer"])
      filename = file.path
      keychain ||= wwdr_keychain # backwards compatibility
      UI.user_error!("Could not install WWDR certificate: no keychain found to install it into") if keychain.empty?

      # Attempts to fix an issue installing WWDR cert tends to fail on CIs
      # https://github.com/fastlane/fastlane/issues/20960
      curl_extras = ""
      if FastlaneCore::Feature.enabled?('FASTLANE_WWDR_USE_HTTP1_AND_RETRIES')
        curl_extras = "--http1.1 --retry 3 --retry-all-errors "
      end

      download_command = "curl #{curl_extras}-f -o #{filename} #{url}"
      UI.verbose("Downloading WWDR Cert: #{download_command}")

      require 'open3'
      stdout, stderr, status = Open3.capture3(download_command)
      if FastlaneCore::Globals.verbose?
        UI.command_output(stdout)
        UI.command_output(stderr)
      end
      UI.user_error!("Could not download WWDR certificate") unless status.success?

      begin
        certificate = OpenSSL::X509::Certificate.new(File.binread(filename))
      rescue OpenSSL::X509::CertificateError
        UI.user_error!("Could not install WWDR certificate: the download from #{url} is not a certificate")
      end
      sha256 = Digest::SHA256.hexdigest(certificate.to_der)
      unless listed.fetch(:sha256).casecmp?(sha256)
        UI.important("Not installing WWDR certificate '#{cert_alias}': the download from #{url} is not the certificate fastlane expects (SHA-256 #{sha256})")
        return false
      end

      begin
        Security::Certificate.import(filename, keychain: keychain, trusted_applications: [])
      rescue Security::DuplicateItemError
        UI.verbose("WWDR Certificate was already installed")
      rescue Security::Error => e
        UI.user_error!("Could not install WWDR certificate: #{e.message}")
      end
      return true
    end

    def self.wwdr_keychain
      keychain = begin
        Security::Keychain.default_keychain
      rescue Security::Error
        nil
      end
      keychain ||= Security::Keychain.list(:user).first
      keychain ? keychain.filename : ""
    rescue Security::Error
      ""
    end

    def self.sha1_fingerprint(path)
      file_data = File.read(path.to_s)
      cert = OpenSSL::X509::Certificate.new(file_data)
      return OpenSSL::Digest::SHA1.new(cert.to_der).to_s.upcase
    rescue => error
      UI.error(error)
      UI.user_error!("Error parsing certificate '#{path}'")
    end
  end
end

require 'base64'
require 'faraday'
require 'openssl'

require_relative '../model'
require_relative '../../errors'

module Spaceship
  class ConnectAPI
    # An App Store Connect API key of the team. Only works with Apple ID login (not API Key).
    class ApiKey
      include Spaceship::ConnectAPI::Model

      DOWNLOAD_TRIES = 6

      attr_accessor :nickname
      attr_accessor :roles
      attr_accessor :all_apps_visible
      attr_accessor :can_download
      attr_accessor :is_active
      attr_accessor :key_type
      attr_accessor :last_used
      attr_accessor :revoking_date

      # There is no private key here, so that it can't be printed with the model: see download
      attr_mapping({
        "nickname" => "nickname",
        "roles" => "roles",
        "allAppsVisible" => "all_apps_visible",
        "canDownload" => "can_download",
        "isActive" => "is_active",
        "keyType" => "key_type",
        "lastUsed" => "last_used",
        "revokingDate" => "revoking_date"
      })

      def self.type
        return "apiKeys"
      end

      #
      # API
      #

      # Includes the revoked keys
      def self.all(client: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        resps = client.get_api_keys(limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end

      # The key has access to all apps, a team key can't be limited to some of them.
      # The roles can't be changed later, see User::UserRole for their names.
      def self.create(client: nil, nickname:, roles:)
        client ||= Spaceship::ConnectAPI
        roles = Array(roles)
        raise ArgumentError, "An API key needs at least one role" if roles.empty?

        begin
          resp = client.post_api_key(nickname: nickname, roles: roles)
        rescue Faraday::ParsingError, Spaceship::UnreadableResponse
          resp = nil
        end

        data = resp.body["data"] if resp
        unless data.kind_of?(Hash) && data["id"]
          raise Spaceship::UnexpectedResponse, "Could not read the response of Apple, which may have created the API key '#{nickname}': look for it in ApiKey.all before you try again"
        end
        # Not to_models, which fails if Apple includes a type that has no model
        return new(data["id"], data["attributes"])
      end

      # The content of the .p8 file. Apple gives it out once: save it before anything else.
      def download(client: nil)
        client ||= Spaceship::ConnectAPI
        tries = 0
        begin
          resp = client.get_api_key_private_key(api_key_id: id)
        rescue Spaceship::UnexpectedResponse => error
          # It can take a while until Apple finds a key that was just created
          tries += 1
          raise if tries == DOWNLOAD_TRIES || !error.message.include?("no resource of type 'apiKeys'")
          Kernel.sleep(2**(tries - 1))
          retry
        end

        private_key = read_private_key(resp.body["data"])
        return private_key if private_key
        raise Spaceship::UnexpectedResponse, "Apple did not return a usable private key for the API key #{id}, and it may not send it again: if you don't have the key, revoke it and create a new one"
      end

      # The issuer id belongs to the team, it is the same for all of its keys
      def fetch_issuer_id(client: nil)
        client ||= Spaceship::ConnectAPI
        resp = client.get_api_key(api_key_id: id, includes: "provider")
        data = resp.body["data"]
        issuer_id = [data.dig("attributes", "provider", "id"), data.dig("relationships", "provider", "data", "id")].find { |provider_id| !provider_id.to_s.empty? }
        raise Spaceship::UnexpectedResponse, "Apple did not return the issuer id of the API key #{id}" unless issuer_id
        return issuer_id
      end

      def revoke!(client: nil)
        client ||= Spaceship::ConnectAPI
        client.patch_api_key(api_key_id: id, attributes: { isActive: false })
        return nil # irb and pry would print the session of the response
      end

      private

      # nil unless this is the private key of this API key
      def read_private_key(data)
        return nil unless data.kind_of?(Hash) && data["id"] == id
        private_key = Base64.decode64(data.dig("attributes", "privateKey").to_s)
        # The empty password keeps OpenSSL from asking for one
        return private_key if OpenSSL::PKey::EC.new(private_key, "").private?
      rescue OpenSSL::PKey::PKeyError
        nil
      end
    end
  end
end

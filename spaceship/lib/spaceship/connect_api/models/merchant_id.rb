require_relative '../model'

module Spaceship
  class ConnectAPI
    class MerchantId
      include Spaceship::ConnectAPI::Model

      attr_accessor :identifier
      attr_accessor :name

      attr_mapping({
        "identifier" => "identifier",
        "name" => "name"
      })

      def self.type
        return "merchantIds"
      end

      #
      # API
      #

      # rubocop:disable Require/MissingRequireStatement
      def self.all(client: nil, filter: {}, includes: nil, fields: nil, limit: Spaceship::ConnectAPI::MAX_OBJECTS_PER_PAGE_LIMIT, sort: nil)
        client ||= Spaceship::ConnectAPI
        resps = client.get_merchant_ids(filter: filter, includes: includes, fields: fields, limit: limit, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end
      # rubocop:enable Require/MissingRequireStatement

      # filter[identifier] also matches longer identifiers and ignores case, so compare exactly.
      def self.find(identifier, client: nil)
        client ||= Spaceship::ConnectAPI
        return all(client: client, filter: { identifier: identifier }).find do |merchant_id|
          merchant_id.identifier == identifier
        end
      end

      def fetch_all_certificates(client: nil, filter: {}, includes: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        resps = client.get_merchant_id_certificates(merchant_id_id: id, filter: filter, includes: includes, sort: sort).all_pages
        return resps.flat_map(&:to_models)
      end
    end
  end
end

require_relative '../../errors'

module Spaceship
  class ConnectAPI
    # The trader status that the team declared for the EU Digital Services Act.
    # Only works with Apple ID login (not API Key), and is read only.
    #
    # Apple also returns the name, address, email and phone of the seller. They are left out here,
    # so that they can't be printed with this object.
    class TraderStatus
      # verification_status, e.g. "VERIFIED", and eu_covered are what Apple returns, nil if it returns none
      Seller = Struct.new(:verification_status, :eu_covered)

      # What Apple returns, e.g. "TRADER". There is no documentation of the other values
      attr_reader :trader_declaration
      attr_reader :sellers

      def initialize(trader_declaration:, sellers:)
        @trader_declaration = trader_declaration
        @sellers = sellers
      end

      def self.get(client: nil)
        client ||= Spaceship::ConnectAPI
        body = client.fetch_trader_status.body
        declaration = body.fetch("traderDeclaration", false)
        raise Spaceship::UnexpectedResponse, "Apple's response has no trader declaration" unless declaration.nil? || declaration.kind_of?(String)

        sellers = body["sellerInfo"].map { |seller| Seller.new(*seller.values_at("verificationStatus", "isEuCovered")) }
        # An object could have the personal data
        valid = sellers.all? { |seller| [nil, true, false].include?(seller.eu_covered) && (seller.verification_status.nil? || seller.verification_status.kind_of?(String)) }
        raise Spaceship::UnexpectedResponse, "Apple's response has an unknown verification status" unless valid
        return new(trader_declaration: declaration, sellers: sellers)
      end
    end
  end
end

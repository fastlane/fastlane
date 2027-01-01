require_relative '../model'

module Spaceship
  class ConnectAPI
    class ResolutionCenterDraftMessage
      include Spaceship::ConnectAPI::Model

      attr_accessor :message_body

      attr_mapping({
        messageBody: 'message_body'
      })

      def self.type
        return 'resolutionCenterDraftMessages'
      end
    end
  end
end

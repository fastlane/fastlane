require 'digest'
require 'timeout'
require 'fastlane_core/ui/ui'

require_relative 'portal_base'
require_relative '../errors'

module Spaceship
  module Portal
    # An agreement of a team with Apple on the Developer Portal, such as the Apple Developer Program License
    # Agreement. The agreements in the Business section of App Store Connect (paid apps) are not included.
    class Agreement < PortalBase
      # @return (String) The ID of the team, as passed to `all` or `pending`
      attr_accessor :team_id

      # @return (String) e.g. "ABCDE12345". Needed to accept the agreement
      attr_accessor :id

      # @return (String) e.g. "Apple Developer Program License Agreement"
      attr_accessor :title

      # @return (String)
      attr_accessor :version

      # @return (String) What Apple returns, e.g. "active"
      attr_accessor :status

      # @return (Bool) Does Apple ask the team to accept this agreement?
      attr_accessor :outstanding

      attr_mapping({
        'teamId' => :team_id,
        'agreementId' => :id,
        'title' => :title,
        'version' => :version,
        'status' => :status,
        'outstanding' => :outstanding,
        'agreementDownloadUrl' => :download_url
      })

      class << self
        # All agreements of the team: the accepted and the pending ones.
        #
        # @param team_id (String) (required): There is no default, and the selected team is not used
        def all(team_id:, client: self.client)
          team_for(team_id, client)
          history = client.agreement_history(team_id: team_id)
          outstanding = client.outstanding_agreements(team_id: team_id).uniq

          rows = history.map { |row| merge(row, outstanding.select { |other| same?(row, other) }) }
          rows += outstanding.reject { |other| history.any? { |row| same?(row, other) } }.map { |other| merge(other, [other]) }
          return rows.map { |row| new(row.merge("teamId" => team_id), client) }
        end

        # The agreements that Apple asks the team to accept
        def pending(team_id:, client: self.client)
          return all(team_id: team_id, client: client).select(&:pending?)
        end

        # The team, which has to be one of the signed-in user
        def team_for(team_id, client)
          raise ArgumentError, "Pass the ID of the team" if team_id.to_s.strip.empty?
          team = client.teams.find { |item| item["teamId"] == team_id }
          raise ArgumentError, "There is no team with the ID '#{team_id}'" unless team
          return team
        end

        private

        # An outstanding agreement can come without a version. Then it is not one that was accepted before
        def same?(row, other)
          return false unless row["agreementId"] == other["agreementId"]
          return row["version"] == other["version"] if row["version"] && other["version"]
          return !present(row).key?("dateAccepted")
        end

        # What both lists say about an agreement. "notifications" keeps what the second one says, to compare it
        def merge(row, notifications)
          merged = notifications.reverse.reduce(row) { |result, other| result.merge(present(other)) }
          notifications = notifications.map { |other| present(other) }
          return merged.merge(present(row)).merge("outstanding" => !notifications.empty?, "notifications" => notifications)
        end

        def present(row)
          return row.reject { |_, value| [nil, "", 0].include?(value) }
        end
      end

      # @return (Time) When the agreement takes effect, or nil
      def effective_at
        time("dateEffective")
      end

      # @return (Time) When the team accepted the agreement, or nil
      def accepted_at
        time("dateAccepted")
      end

      # @return (Time) Until when the team has to accept the agreement, or nil
      def agree_by
        time("dateAgreeBy")
      end

      def accepted?
        return !outstanding && !accepted_at.nil?
      end

      def pending?
        return outstanding && accepted_at.nil?
      end

      # The full text. Raises an error if Apple doesn't return it.
      #
      # @return (String) The content of the PDF file
      def download
        return client.download_agreement(download_url)
      end

      # Accepts this agreement in the name of the team. This is a contract, and it can't be undone: only call this
      # after the Account Holder has read the full text and has agreed to it.
      #
      # Everything is fetched again first, and nothing is sent if anything is different, or if Apple does not ask for
      # this agreement right now. The request is sent once, and never a second time in the same process.
      #
      # @param agreement_id (String) (required): The ID of this agreement
      # @param team_id (String) (required): The ID of the team that accepts it
      # @param text_sha256 (String) (required): The SHA-256 (lowercase hex) of the PDF file that the user has read
      #
      # @raise AgreementNotAccepted: nothing was sent, or Apple refused it and still shows it as pending
      # @raise AgreementAcceptanceUnknown: it was sent, but Apple doesn't show it as accepted. Check on the
      #   website before you try again. This is also raised when a `Timeout.timeout` around this call runs out after
      #   it was sent. An Interrupt is passed on, after a message that says the same. With any other error, nothing
      #   was sent.
      #
      # @return (Spaceship::Portal::Agreement) The agreement, as Apple shows it after it was accepted
      def accept!(agreement_id:, team_id:, text_sha256:)
        not_accepted!("this is agreement '#{id}' of the team '#{self.team_id}'") unless agreement_id == id && team_id == self.team_id
        not_accepted!("it has no title or no version") if title.to_s.strip.empty? || version.to_s.strip.empty?
        check_account_holder

        current = fetch_again
        not_accepted!("it changed, or Apple does not list it exactly once") unless current && current.raw_data.to_h == raw_data.to_h
        not_accepted!("Apple does not say the same about it in the history and in the notifications") if current.contradictory?
        not_accepted!("Apple shows that it was accepted on #{current.accepted_at}") if current.accepted_at
        not_accepted!("Apple does not ask for it") unless current.outstanding
        not_accepted!("its text is not the one with the SHA-256 '#{text_sha256}'") unless Digest::SHA256.hexdigest(current.download) == text_sha256

        return send_acceptance
      end

      protected

      # Do the two lists have different values for the same field?
      def contradictory?
        return raw_data["notifications"].any? { |other| other.any? { |key, value| raw_data[key] != value } }
      end

      private

      def time(key)
        value = raw_data[key]
        return nil if value.nil? || value == 0
        raise UnexpectedResponse, "Apple returned a date that is not a number for the agreement '#{id}'" unless value.kind_of?(Integer)
        return Time.at(value / 1000).utc
      end

      def not_accepted!(reason)
        raise AgreementNotAccepted, "Nothing was sent to accept the agreement '#{title}': #{reason}"
      end

      # Only refuses if Apple says who the Account Holder is, and that it is somebody else
      def check_account_holder
        team = self.class.team_for(team_id, client)
        members = [team.dig("teamAgent", "teamMemberId"), team.dig("currentTeamMember", "teamMemberId")].compact
        not_accepted!("only the Account Holder of the team can do that") if members.uniq.count > 1
      end

      # From here on Apple may have received the request, so every way out has to say so if the result is not known
      def send_acceptance
        finished = false
        begin
          response = client.send_agreement_acceptance(agreement_id: id, team_id: team_id, version: version)
          answer = "status #{response.status}"
        rescue AgreementAcceptanceUnknown # it was sent before, or about to be, and not again
          finished = true
          raise
        rescue StandardError => error
          answer = error.class.to_s
        end

        current = fetch_after_sending
        finished = true
        return current if current && current.accepted?

        body = response.body if response && response.status == 200
        if body.kind_of?(Hash) && !["", "0"].include?(body["resultCode"].to_s) && current # still pending
          raise AgreementNotAccepted, "Apple refused to accept the agreement '#{title}': #{body['userString'] || body['resultString']} (#{body['resultCode']})"
        end
        raise AgreementAcceptanceUnknown, unknown_message(answer)
      rescue Timeout::ExitException # a `Timeout.timeout` of the caller, which would raise an error that doesn't say it
        finished = true
        raise AgreementAcceptanceUnknown, unknown_message("the time ran out")
      ensure
        # e.g. an Interrupt, which is not rescued
        FastlaneCore::UI.important(unknown_message("interrupted")) unless finished
      end

      def unknown_message(answer)
        return "It is not known whether the agreement '#{title}' was accepted (#{answer}). Check on https://developer.apple.com/account before you try again"
      end

      # nil if there is no such agreement, or more than one
      def fetch_again
        agreements = self.class.all(team_id: team_id, client: client).select { |agreement| agreement.id == id }
        return agreements.first if agreements.count == 1
      end

      # nil if Apple doesn't clearly show this version as accepted or as pending
      def fetch_after_sending
        current = fetch_again
        return current if current && current.version == version && (current.accepted? || current.pending?)
      rescue StandardError
        nil
      end
    end
  end
end

require 'digest'
require 'fileutils'
require 'tmpdir'
require 'credentials_manager/appfile_config'
require 'fastlane_core/helper'
require 'fastlane_core/ui/ui'

require_relative 'portal/portal'
require_relative 'portal/spaceship'

module Spaceship
  # Lets the Account Holder read one agreement of the Developer Portal and accept it
  class AcceptAgreementRunner
    def initialize(agreement_id:, team_id:, username: nil)
      @agreement_id = agreement_id
      @team_id = team_id
      @username = username
    end

    def run
      FastlaneCore::UI.user_error!("An agreement can only be accepted by a person in an interactive terminal") unless FastlaneCore::UI.interactive? && $stdin.tty?
      FastlaneCore::UI.user_error!("Pass the ID of the team with --team_id") if @team_id.to_s.strip.empty?

      username = @username || CredentialsManager::AppfileConfig.try_fetch_value(:apple_id) || FastlaneCore::UI.input("Apple ID:")
      client = Spaceship::Portal.login(username)
      team_name = find_team(client)["name"].to_s.strip
      FastlaneCore::UI.user_error!("Apple did not return the name of the team, or who is signed in") if team_name.empty? || client.user_email.to_s.empty?

      pending = Spaceship::Portal::Agreement.pending(team_id: @team_id, client: client)
      list = "The pending agreements of the team #{team_name} (#{@team_id}):\n#{pending.empty? ? 'none' : pending.map { |agreement| "- #{describe(agreement)}" }.join("\n")}"
      return FastlaneCore::UI.message(list) if @agreement_id.to_s.strip.empty?

      found = pending.select { |agreement| agreement.id == @agreement_id }
      FastlaneCore::UI.user_error!("There is no pending agreement with the ID '#{@agreement_id}'. #{list}") unless found.count == 1
      if [found.first.title, found.first.version, found.first.download_url].any? { |value| value.to_s.strip.empty? }
        FastlaneCore::UI.user_error!("Apple did not return the title, the version or the full text of this agreement. Read and accept it on https://developer.apple.com/account instead")
      end

      # Only the user can read this folder
      folder = Dir.mktmpdir("agreement")
      begin
        accept(found.first, client, team_name, File.join(folder, "agreement.pdf"))
      ensure
        delete(folder)
      end
    end

    private

    def accept(agreement, client, team_name, path)
      text = agreement.download
      show(text, path)

      FastlaneCore::UI.message("Agreement: #{describe(agreement)}")
      FastlaneCore::UI.message("Team:      #{team_name} (#{@team_id})")
      FastlaneCore::UI.message("Apple ID:  #{client.user_email}")
      FastlaneCore::UI.message("Full text: #{path} (deleted when this command ends)")
      FastlaneCore::UI.important("Read the full text, which was opened. If you accept it, you enter into a contract with Apple for this team. This can't be undone.")

      ask("Have you read the full text of '#{agreement.title}', version #{agreement.version}?", "Read the full text first")
      ask("Do you agree to it in the name of the team #{team_name} (#{@team_id})?", "You did not agree")
      confirm("the name of the team", team_name)
      confirm("the title of the agreement", agreement.title.to_s.strip)

      FastlaneCore::UI.important("Sending the acceptance once. If this is interrupted, check on https://developer.apple.com/account before you try again")
      accepted = agreement.accept!(agreement_id: @agreement_id, team_id: @team_id, text_sha256: Digest::SHA256.hexdigest(text))
      FastlaneCore::UI.success("Apple shows the agreement as accepted on #{accepted.accepted_at}")
    end

    def find_team(client)
      return Spaceship::Portal::Agreement.team_for(@team_id, client)
    rescue ArgumentError => error
      FastlaneCore::UI.user_error!(error.message)
    end

    def describe(agreement)
      return "#{agreement.id}: #{agreement.title}, version #{agreement.version || 'unknown'}, status #{agreement.status || 'unknown'}, " \
             "takes effect on #{agreement.effective_at || 'an unknown date'}, to be accepted by #{agreement.agree_by || 'an unknown date'}"
    end

    # The PDF file can't be printed in the terminal
    def show(text, path)
      File.binwrite(path, text)
      FastlaneCore::UI.user_error!("Could not open the full text of the agreement. Accept it on https://developer.apple.com/account instead") unless FastlaneCore::Helper.mac? && system("open", path)
    end

    def delete(folder)
      FileUtils.remove_entry(folder)
    rescue SystemCallError
      FastlaneCore::UI.important("Could not delete the full text of the agreement in #{folder}")
    end

    def ask(question, refusal)
      return if FastlaneCore::UI.confirm(question)
      FastlaneCore::UI.user_error!("#{refusal}. Nothing was accepted")
    end

    def confirm(name, expected)
      return if FastlaneCore::UI.input("To accept, type #{name}, exactly as shown above:") == expected
      FastlaneCore::UI.user_error!("That is not #{name}. Nothing was accepted")
    end
  end
end

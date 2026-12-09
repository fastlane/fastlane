require 'terminal-table'

require_relative 'manager'
require_relative 'tester_install_info'

module Pilot
  class TesterManager < Manager
    def add_tester(options)
      start(options)
      app = find_app(apple_id: config[:apple_id], app_identifier: config[:app_identifier])
      UI.user_error!("You must provide either a Apple ID for the app (with the `:apple_id` option) or app identifier (with the `:app_identifier` option)") unless app

      groups_param = config[:groups]
      UI.user_error!("You must provide 1 or more groups (with the `:groups` option)") unless groups_param

      groups = app.get_beta_groups.select { |group| group.matches_identifiers?(groups_param) }

      # As of 2026-10-22, bulkBetaTesterAssignments is only available with Apple ID auth
      if Spaceship::ConnectAPI.token
        add_tester_with_api_key(groups)
      else
        groups.each do |group|
          user = {
            email: config[:email],
            firstName: config[:first_name],
            lastName: config[:last_name]
          }
          group.post_bulk_beta_tester_assignments(beta_testers: [user])
        end
      end

      group_names = groups_param.join(';')
      UI.success("Successfully added tester #{config[:email]} to app #{app.name} in group(s) #{group_names}")
    end

    def find_tester(options)
      start(options)

      app = find_app(apple_id: config[:apple_id], app_identifier: config[:app_identifier])

      tester = find_app_tester(email: config[:email], app: app)
      UI.user_error!("Tester #{config[:email]} not found") unless tester

      describe_tester(tester, app: app)
      return tester
    end

    def remove_tester(options)
      start(options)

      app = find_app(apple_id: config[:apple_id], app_identifier: config[:app_identifier])

      tester = find_app_tester(email: config[:email], app: app)
      UI.user_error!("Tester #{config[:email]} not found") unless tester

      begin
        # If no groups are passed to options, remove the tester from the app-level,
        # otherwise remove the tester from the groups specified.
        if config[:groups].nil?
          tester.delete_from_apps(apps: [app])
          UI.success("Successfully removed tester #{tester.email} from app: #{app.name}")
        else
          groups = tester.beta_groups.select do |group|
            group.matches_identifiers?(config[:groups])
          end
          tester.delete_from_beta_groups(beta_groups: groups)

          group_names = groups.map(&:name)
          UI.success("Successfully removed tester #{tester.email} from app #{app.name} in group(s) #{group_names}")
        end
      rescue => ex
        UI.error("Could not remove #{tester.email} from app: #{ex}")
        raise ex
      end
    end

    def list_testers(options)
      start(options)

      app = find_app(apple_id: config[:apple_id], app_identifier: config[:app_identifier])
      if app
        list_testers_by_app(app)
      else
        UI.user_error!("You must include an `app_identifier` to `list_testers`")
      end
    end

    private

    def add_tester_with_api_key(groups)
      return if groups.empty?

      tester = Spaceship::ConnectAPI::BetaTester.find(email: config[:email])
      if tester
        missing_groups = groups.reject { |group| tester_in_group?(group) }
      else
        # As of 2026-12-08, Apple rejects creating a tester in more than one group, although its docs show an array (FB25913220)
        tester = Spaceship::ConnectAPI.post_beta_tester_assignment(
          beta_group_ids: [groups.first.id],
          attributes: {
            email: config[:email],
            firstName: config[:first_name],
            lastName: config[:last_name]
          }.compact
        ).to_models.first
        missing_groups = groups.drop(1)
      end

      tester.add_to_beta_groups(beta_groups: missing_groups) unless missing_groups.empty?
    end

    def tester_in_group?(group)
      Spaceship::ConnectAPI::BetaTester.all(filter: { email: config[:email], betaGroups: group.id }).any?
    end

    def find_app(apple_id: nil, app_identifier: nil)
      if app_identifier
        app = Spaceship::ConnectAPI::App.find(app_identifier)
        UI.user_error!("Could not find an app by #{app_identifier}") unless app
        return app
      end

      if apple_id
        app = Spaceship::ConnectAPI::App.get(app_id: apple_id)
        UI.user_error!("Could not find an app by #{apple_id}") unless app
        return app
      end

      UI.user_error!("You must include an `app_identifier` to `list_testers`")
    end

    def find_app_tester(email: nil, app: nil)
      tester = app.get_beta_testers(filter: { email: email }, includes: "apps,betaGroups").first

      if tester
        UI.success("Found existing tester #{email}")
      end

      return tester
    end

    def list_testers_by_app(app)
      testers = app.get_beta_testers(includes: "apps,betaGroups")

      list_by_app(testers, "All Testers")
    end

    def list_by_app(all_testers, title)
      headers = ["First", "Last", "Email", "Groups"]
      list(all_testers, "#{title} (#{all_testers.count})", headers) do |tester|
        tester_groups = tester.beta_groups.nil? ? nil : tester.beta_groups.map(&:name).join(";")
        [
          tester.first_name,
          tester.last_name,
          tester.email,
          tester_groups
          # Testers returned by the query made in the context of an app do not contain
          # the version, or install date information
        ]
      end
    end

    # Requires a block that accepts a tester and returns an array of tester column values
    def list(all_testers, title, headings)
      rows = all_testers.map { |tester| yield(tester) }
      puts(Terminal::Table.new(
             title: title.green,
             headings: headings,
             rows: FastlaneCore::PrintTable.transform_output(rows)
      ))
    end

    # Print out all the details of a specific tester
    def describe_tester(tester, app: nil)
      return unless tester

      rows = []

      rows << ["First name", tester.first_name]
      rows << ["Last name", tester.last_name]
      rows << ["Email", tester.email]

      if tester.beta_groups
        rows << ["Groups", tester.beta_groups.map(&:name).join(";")]
      end

      install = Pilot::TesterInstallInfo.new(app: app).install_for(tester)
      if install
        if install.build
          rows << ["Latest Version", install.display_version]
          rows << ["Latest Install Date", install.build]
        end
        rows << ["Installed", true]
      end

      puts(Terminal::Table.new(
             title: tester.email.green,
             rows: FastlaneCore::PrintTable.transform_output(rows)
      ))
    end
  end
end

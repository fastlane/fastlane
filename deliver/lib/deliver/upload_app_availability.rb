require 'spaceship'
require_relative 'module'

module Deliver
  class UploadAppAvailability
    # Validate before other uploads, then recheck just before creating availability.
    def prepare(options)
      values = options[:initial_availability_territories]
      return if values.nil?

      if options[:edit_live] || options[:use_live_version]
        UI.user_error!("initial_availability_territories cannot be used when editing the live version")
      end

      requested = values.map(&:strip).uniq.sort
      app_id = Deliver.cache[:app].id
      client = Spaceship::ConnectAPI
      catalog = territory_catalog(client, requested) unless already_configured?(client, app_id, requested)

      return lambda do
        next if already_configured?(client, app_id, requested)
        unless catalog
          UI.user_error!("App Store availability changed during the upload. Check App Store Connect before retrying")
        end

        create_availability(client, app_id, catalog.to_h { |id| [id, requested.include?(id)] })
        availability = client.get_app_availability_v2(app_id: app_id)
        unless availability && availability_match(client, availability, requested, catalog: catalog)
          UI.user_error!("Could not verify the new storefront availability. Check App Store Connect before retrying")
        end

        UI.success("Set initial App Store availability: #{requested.join(', ')}")
      end
    end

    private

    def create_availability(client, app_id, territories)
      client.post_app_availability_v2(app_id: app_id, territories: territories)
    rescue StandardError => error
      UI.user_error!("Could not confirm the storefront availability request (#{error.message}). Check App Store Connect before retrying")
    end

    def territory_catalog(client, requested)
      rows = complete_models(client.get_territories)
      if rows && rows.all? { |row| row.kind_of?(Spaceship::ConnectAPI::Territory) && territory_id?(row.id) }
        catalog = rows.map(&:id)
      end
      unless catalog && catalog.uniq.size == catalog.size
        UI.user_error!("Could not read the App Store territory catalog; availability was not created")
      end
      unknown = requested - catalog
      UI.user_error!("Unknown App Store territories: #{unknown.join(', ')}") unless unknown.empty?
      return catalog
    end

    def already_configured?(client, app_id, requested)
      availability = client.get_app_availability_v2(app_id: app_id)
      return false unless availability

      match = availability_match(client, availability, requested)
      if match.nil?
        UI.user_error!("Could not verify existing storefront availability. Check App Store Connect before retrying")
      end
      unless match
        UI.user_error!("App Store availability is already configured differently. Manage it in App Store Connect; no availability changes were made")
      end

      UI.message("App Store availability already matches: #{requested.join(', ')}")
      return true
    end

    # A nil result means the response could not be verified, not that the settings differ.
    def availability_match(client, availability, requested, catalog: nil)
      future_territories = availability.available_in_new_territories
      return unless [true, false].include?(future_territories)
      return false if future_territories

      rows = complete_models(client.get_app_territory_availabilities(app_availability_id: availability.id))
      return unless rows && rows.all? { |row| valid_territory?(row) }
      return false unless rows.none? { |row| preorder?(row) }

      ids = rows.map { |row| row.territory.id }
      return if ids.uniq.size != ids.size || (catalog && !(catalog - ids).empty?)

      return rows.select(&:available).map { |row| row.territory.id }.sort == requested
    end

    def complete_models(response)
      return unless response

      pages = response.all_pages
      # A 2xx response with an empty body can end pagination despite a next link.
      return if pages.last.next_url || pages.last.body.dig("meta", "paging", "nextCursor")
      return unless pages.all? { |page| page.body["links"].kind_of?(Hash) && page.body["data"].kind_of?(Array) }

      rows = pages.flat_map(&:to_models)
      totals = pages.map { |page| page.body.dig("meta", "paging", "total") }.compact
      return if rows.empty? || totals.any? { |total| total != rows.size }

      return rows
    end

    def territory_id?(id)
      return id.kind_of?(String) && id.match?(/\A[A-Z]{3}\z/)
    end

    def valid_territory?(row)
      return row.kind_of?(Spaceship::ConnectAPI::TerritoryAvailability) &&
             row.territory.kind_of?(Spaceship::ConnectAPI::Territory) && territory_id?(row.territory.id) &&
             [true, false].include?(row.available)
    end

    def preorder?(row)
      return row.pre_order_enabled || !row.pre_order_publish_date.nil? ||
             Array(row.content_statuses).any? { |status| status.to_s.match?(/PRE_?ORDER/) }
    end
  end
end

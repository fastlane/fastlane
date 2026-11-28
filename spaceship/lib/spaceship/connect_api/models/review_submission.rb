require_relative '../model'
require_relative './review_submission_item'

module Spaceship
  class ConnectAPI
    class ReviewSubmission
      include Spaceship::ConnectAPI::Model

      attr_accessor :platform
      attr_accessor :state
      attr_accessor :submitted_date

      attr_accessor :app_store_version_for_review
      attr_accessor :items
      attr_accessor :last_updated_by_actor
      attr_accessor :submitted_by_actor

      module ReviewSubmissionState
        CANCELING = "CANCELING"
        COMPLETE = "COMPLETE"
        IN_REVIEW = "IN_REVIEW"
        READY_FOR_REVIEW = "READY_FOR_REVIEW"
        UNRESOLVED_ISSUES = "UNRESOLVED_ISSUES"
        WAITING_FOR_REVIEW = "WAITING_FOR_REVIEW"
      end

      attr_mapping({
         "platform" => "platform",
         "state" => "state",
         "submittedDate" => "submitted_date",

         "appStoreVersionForReview" => "app_store_version_for_review",
         "items" => "items",
         "lastUpdatedByActor" => "last_updated_by_actor",
         "submittedByActor" => "submitted_by_actor",
       })

      def self.type
        return "reviewSubmissions"
      end

      #
      # API
      #

      # appStoreVersionForReview,items,submittedByActor,lastUpdatedByActor
      def self.get(client: nil, review_submission_id:, includes: nil)
        client ||= Spaceship::ConnectAPI
        resp = client.get_review_submission(review_submission_id: review_submission_id, includes: includes)
        return resp.to_models.first
      end

      def submit_for_review(client: nil)
        client ||= Spaceship::ConnectAPI
        attributes = { submitted: true }
        resp = client.patch_review_submission(review_submission_id: id, attributes: attributes)
        return resp.to_models.first
      end

      def cancel_submission(client: nil)
        client ||= Spaceship::ConnectAPI
        attributes = { canceled: true }
        resp = client.patch_review_submission(review_submission_id: id, attributes: attributes)
        return resp.to_models.first
      end

      def add_app_store_version_to_review_items(client: nil, app_store_version_id:)
        client ||= Spaceship::ConnectAPI
        resp = client.post_review_submission_item(review_submission_id: id, app_store_version_id: app_store_version_id)
        return resp.to_models.first
      end

      # True when every active item explicitly has no app store version (e.g. only custom product pages).
      def items_only?(client: nil)
        items = active_review_items(client: client)
        return false if items.nil? || items.empty?

        return items.all? do |item|
          relationship = app_store_version_relationship(item)
          relationship.kind_of?(Hash) && relationship.key?("data") && relationship["data"].nil?
        end
      end

      def includes_app_store_version?(client: nil)
        items = active_review_items(client: client)
        return false if items.nil?

        return items.any? do |item|
          relationship = app_store_version_relationship(item)
          next false unless relationship.kind_of?(Hash)

          linkage = relationship["data"]
          next false unless linkage.kind_of?(Hash) && linkage["type"] == "appStoreVersions"

          version_id = linkage["id"]
          version_id.kind_of?(String) && !version_id.empty?
        end
      end

      def fetch_resolution_center_threads(client: nil)
        client ||= Spaceship::ConnectAPI
        resp = client.get_resolution_center_threads(filter: { reviewSubmission: id }, includes: 'reviewSubmission')
        return resp.to_models
      end

      def latest_resolution_center_messages(client: nil)
        client ||= Spaceship::ConnectAPI
        threads = fetch_resolution_center_threads(client: client)
        threads.first.fetch_messages(client: client)
      end

      private

      def active_review_items(client:)
        client ||= Spaceship::ConnectAPI
        response = client.get_review_submission_items(review_submission_id: id, includes: "appStoreVersion")

        return response.all_pages.flat_map do |page|
          items = page.body["data"] if page.body.kind_of?(Hash)
          return nil unless items.kind_of?(Array)

          # Apple can retain an item's version linkage after removing it from review.
          items.reject do |item|
            attributes = item["attributes"] if item.kind_of?(Hash)
            attributes.kind_of?(Hash) && attributes["state"] == "REMOVED"
          end
        end
      end

      def app_store_version_relationship(item)
        # Keep raw linkage so an omitted relationship is distinguishable from explicit null.
        relationships = item["relationships"] if item.kind_of?(Hash)
        return relationships["appStoreVersion"] if relationships.kind_of?(Hash)
      end
    end
  end
end

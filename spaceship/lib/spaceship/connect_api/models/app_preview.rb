require_relative '../model'
require_relative '../file_uploader'
require 'spaceship/globals'

require 'digest/md5'

module Spaceship
  class ConnectAPI
    class AppPreview
      include Spaceship::ConnectAPI::Model

      attr_accessor :file_size
      attr_accessor :file_name
      attr_accessor :source_file_checksum
      attr_accessor :preview_frame_time_code
      attr_accessor :mime_type
      attr_accessor :video_url
      attr_accessor :preview_image
      attr_accessor :upload_operations
      attr_accessor :asset_delivery_state
      attr_accessor :video_delivery_state
      attr_accessor :upload

      attr_mapping({
        "fileSize" => "file_size",
        "fileName" => "file_name",
        "sourceFileChecksum" => "source_file_checksum",
        "previewFrameTimeCode" => "preview_frame_time_code",
        "mimeType" => "mime_type",
        "videoUrl" => "video_url",
        "previewImage" => "preview_image",
        "uploadOperations" => "upload_operations",
        "assetDeliveryState" => "asset_delivery_state",
        "videoDeliveryState" => "video_delivery_state",
        "uploaded" => "uploaded"
      })

      def self.type
        return "appPreviews"
      end

      def upload_complete?
        (asset_delivery_state || {})["state"] == "UPLOAD_COMPLETE"
      end

      def complete?
        (asset_delivery_state || {})["state"] == "COMPLETE"
      end

      # App Store Connect reports the uploaded file in assetDeliveryState (deprecated for app
      # previews) and the processed video in videoDeliveryState, which has an extra PROCESSING
      # state. Processing is done when every state the preview has is COMPLETE.
      def delivery_states
        { "asset" => asset_delivery_state, "video" => video_delivery_state }.compact
      end

      def processing_complete?
        states = delivery_states.values
        !states.empty? && states.all? { |state| state["state"] == "COMPLETE" }
      end

      def processing_failed?
        delivery_states.values.any? { |state| state["state"] == "FAILED" }
      end

      def error_messages
        failed = delivery_states.values.select { |state| state["state"] == "FAILED" }
        failed.flat_map { |state| state["errors"] || [] }.map do |error|
          [error["code"], error["description"]].compact.join(" - ")
        end
      end

      def delivery_states_description
        return "no delivery state" if delivery_states.empty?

        delivery_states.map { |name, state| "#{name} #{state['state']}" }.join(", ")
      end

      #
      # API
      #

      def self.get(client: nil, app_preview_id: nil)
        client ||= Spaceship::ConnectAPI
        client.get_app_preview(app_preview_id: app_preview_id).first
      end

      # Creates an AppPreview in an AppPreviewSet
      # Setting the optional frame_time_code will force polling until video is done processing
      # @param app_preview_set_id The AppPreviewSet id
      # @param path The path of the file
      # @param frame_time_code The time code for the preview still frame (ex: "00:00:07:01")
      def self.create(client: nil, app_preview_set_id: nil, path: nil, wait_for_processing: true, frame_time_code: nil)
        client ||= Spaceship::ConnectAPI
        require 'faraday'

        filename = File.basename(path)
        filesize = File.size(path)
        bytes = File.binread(path)

        post_attributes = {
          fileSize: filesize,
          fileName: filename
        }

        # Create placeholder
        preview = client.post_app_preview(
          app_preview_set_id: app_preview_set_id,
          attributes: post_attributes
        ).first

        # Upload the file
        upload_operations = preview.upload_operations
        Spaceship::ConnectAPI::FileUploader.upload(upload_operations, bytes)

        # Update file uploading complete
        patch_attributes = {
          uploaded: true,
          sourceFileChecksum: Digest::MD5.hexdigest(bytes)
        }

        begin
          preview = client.patch_app_preview(
            app_preview_id: preview.id,
            attributes: patch_attributes
          ).first
        rescue => error
          puts("Failed to patch app preview. Update may have gone through so verifying") if Spaceship::Globals.verbose?

          preview = Spaceship::ConnectAPI::AppPreview.get(client: client, app_preview_id: preview.id)
          raise error unless preview.upload_complete? || preview.complete?
        end

        # Poll for video processing completion to set still frame time. App Store Connect gives
        # the video a URL while it is still processing, but refuses a new frame time code until
        # processing is done.
        wait_for_processing = true unless frame_time_code.nil?
        if wait_for_processing
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          timeout_minutes = (ENV["SPACESHIP_PREVIEW_PROCESSING_TIMEOUT"] || 20).to_i

          loop do
            puts("Preview '#{filename}' processing: #{preview.delivery_states_description}") if Spaceship::Globals.verbose?

            if preview.processing_complete?
              puts("Preview processing complete!") if Spaceship::Globals.verbose?
              unless frame_time_code.nil?
                preview = preview.update(client: client, attributes: {
                  previewFrameTimeCode: frame_time_code
                })
                puts("Updated preview frame time code!") if Spaceship::Globals.verbose?
              end
              break
            elsif preview.processing_failed?
              messages = ["Error processing app preview '#{filename}'"] + preview.error_messages
              raise messages.join(". ")
            end

            if Process.clock_gettime(Process::CLOCK_MONOTONIC) - started >= 60 * timeout_minutes
              raise "App preview '#{filename}' did not finish processing in #{timeout_minutes} minutes (#{preview.delivery_states_description}). " \
                    "Set SPACESHIP_PREVIEW_PROCESSING_TIMEOUT to wait longer."
            end

            sleep_time = 30
            puts("Waiting #{sleep_time} seconds before checking status of processing...") if Spaceship::Globals.verbose?
            sleep(sleep_time)

            preview = Spaceship::ConnectAPI::AppPreview.get(client: client, app_preview_id: preview.id)
          end
        end

        preview
      end

      def update(client: nil, attributes: nil)
        client ||= Spaceship::ConnectAPI
        attributes = reverse_attr_mapping(attributes)
        client.patch_app_preview(app_preview_id: id, attributes: attributes).first
      end

      def delete!(client: nil, filter: {}, includes: nil, limit: nil, sort: nil)
        client ||= Spaceship::ConnectAPI
        client.delete_app_preview(app_preview_id: id)
      end
    end
  end
end

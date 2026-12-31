require 'json'
require 'fastlane_core'

require_relative 'client'

module Supply
  # Sends one Google Play Developer API request and returns Google's JSON response.
  class ApiRunner
    METHODS = %w(GET POST PUT PATCH DELETE).freeze
    EDIT = "{edit}".freeze

    def initialize(method:, path:, body: nil, paginate: false, json_key: nil, json_key_data: nil, yes: false, edit: false, service: nil)
      @method = method.to_s.upcase
      @path = path.to_s.delete_prefix("/")
      @body = body
      @paginate = paginate
      @json_key = json_key || ENV['SUPPLY_JSON_KEY']
      @json_key_data = json_key_data || ENV['SUPPLY_JSON_KEY_DATA']
      @yes = yes
      @edit = edit
      @service = service
    end

    # The response as JSON text, or nil when Google sends no body.
    def run
      json = request
      return json && JSON.pretty_generate(json)
    end

    # The response parsed: a Hash, or nil when Google sends no body. Error statuses fail.
    def request
      result = response
      UI.user_error!(self.class.error_message(result)) unless success?(result)
      return result[:body].empty? ? nil : result[:json]
    end

    # { status:, body:, json: }, as github_api returns. Error statuses are returned, not raised.
    def response
      validate!
      body = parse_body
      return send_pages(@path, body) unless @edit
      return in_edit { |id| send_pages(@path.sub(EDIT, id), body) }
    end

    # Opens an edit, yields an Edit to send requests in it, and always deletes the edit. Returns the block's value.
    def with_edit
      UI.user_error!("A block needs edit: true and a path ending in /edits/#{EDIT}") unless @edit && @path.end_with?("/edits/#{EDIT}")
      validate!
      return in_edit(raise_open_error: true) do |id|
        edit = Edit.new(@path.sub(EDIT, id), service: service, json_key: @json_key, json_key_data: @json_key_data)
        yield(edit)
      end
    end

    # Requests inside an open edit. Paths are relative to it: "tracks/production", or ":validate".
    class Edit
      attr_reader :path

      def initialize(path, **options)
        @path = path
        @options = options
      end

      METHODS.each do |method|
        define_method(method.downcase) do |path = "", body: nil, paginate: false|
          full = path.empty? || path.start_with?(":") ? "#{@path}#{path}" : "#{@path}/#{path}"
          ApiRunner.new(method: method, path: full, body: body, paginate: paginate, yes: true, **@options).request
        end
      end
    end

    # Google's error message, or the body when it has none.
    def self.error_message(result)
      return "Google Api Error: #{result[:status]} - #{result[:json].dig('error', 'message') || result[:body]}"
    end

    private

    def send_pages(path, body)
      pages = [send_request(path, body)]
      while @paginate && success?(pages.last) && (next_path = next_page_path(path, pages.last[:json]))
        pages << send_request(next_path, nil)
      end
      last = pages.last
      return last unless pages.size > 1 && success?(last)

      merged = merge_pages(pages.map { |page| page[:json] })
      return { status: last[:status], body: merged.to_json, json: merged }
    end

    # Opens an edit, yields its id, and always deletes it: nothing done in the edit is committed.
    # When the edit cannot be opened, returns Google's error, or raises it with raise_open_error.
    def in_edit(raise_open_error: false)
      edits = @path[%r{\A.*/edits(?=/\{edit\})}]
      opened = send_request(edits, nil, "POST")
      unless success?(opened)
        UI.user_error!(self.class.error_message(opened)) if raise_open_error
        return opened
      end
      id = opened[:json]["id"]
      UI.user_error!("No edit id in Google's response: #{opened[:body]}") unless id
      begin
        return yield(id)
      ensure
        delete_edit("#{edits}/#{id}", id)
      end
    end

    def delete_edit(path, id)
      closed = send_request(path, nil, "DELETE")
      UI.important("Could not delete edit #{id}: #{self.class.error_message(closed)}") unless success?(closed)
    rescue StandardError => e
      UI.important("Could not delete edit #{id}: #{e.message}")
    end

    def validate!
      UI.user_error!("Unsupported method '#{@method}', use one of #{METHODS.join(', ')}") unless METHODS.include?(@method)
      UI.user_error!("A path is required, e.g. /androidpublisher/v3/applications/com.example/reviews") if @path.empty?
      # The credentials go to whatever host the URL names.
      UI.user_error!("Pass a path such as /androidpublisher/v3/applications/com.example/reviews, not a full URL") if @path.include?("://")
      UI.user_error!("--paginate only applies to GET") if @paginate && @method != "GET"
      UI.user_error!("GET takes no --body") if @body && @method == "GET"
      UI.user_error!("DELETE needs --yes to confirm") if @method == "DELETE" && !@yes
      UI.user_error!("--edit needs #{EDIT} in the path, e.g. /androidpublisher/v3/applications/com.example/edits/#{EDIT}/tracks") if @edit && !@path.include?("/edits/#{EDIT}")
      UI.user_error!("#{EDIT} in the path needs --edit") if !@edit && @path.include?(EDIT)
    end

    def parse_body
      return nil if @body.nil?
      return @body.to_json if @body.kind_of?(Hash)
      text = @body.start_with?("@") ? File.read(@body[1..]) : @body
      JSON.parse(text)
      return text
    rescue JSON::ParserError => e
      UI.user_error!("--body is not valid JSON: #{e.message}")
    end

    def service
      @service ||= Supply::Client.make_from_config(params: { json_key: @json_key, json_key_data: @json_key_data, timeout: 300 }).client
    end

    # Google's client returns only the body; this command keeps the status too.
    class StatusCommand < Google::Apis::Core::HttpCommand
      attr_reader :status

      # Google's ApiCommand sends the quota project, but it also raises errors that `response` has to return.
      def prepare!
        quota_project = options.quota_project
        quota_project ||= options.authorization.quota_project_id if options.authorization.respond_to?(:quota_project_id)
        header['X-Goog-User-Project'] = quota_project if quota_project
        super
      end

      def process_response(status, header, body)
        @status = status
        super
      end
    end

    # What BaseService#http does, keeping the status. Error statuses come back as results.
    def send_request(path, body, method = @method)
      options = Google::Apis::RequestOptions.new(header: { 'Content-Type' => 'application/json' }) if body
      # An empty body keeps the client from form-encoding the query into a POST.
      body ||= "" if %w(POST PUT PATCH).include?(method)
      command = StatusCommand.new(method.downcase.to_sym, service.root_url + path, body: body)
      command.options = service.request_options.merge(options)
      text = command.execute(service.client)
      return result(command.status, text)
    rescue Google::Apis::ClientError, Google::Apis::ServerError => e
      return result(e.status_code, e.body)
    end

    def result(status, text)
      text = text.to_s
      json = begin
               JSON.parse(text)
             rescue JSON::ParserError
               nil
             end
      return { status: status, body: text, json: json.kind_of?(Hash) ? json : {} }
    end

    def success?(result)
      result[:status].to_i.between?(200, 299)
    end

    # Older endpoints (reviews, in-app products, users) page with `token` and `tokenPagination`,
    # newer ones with `pageToken` and `nextPageToken`.
    def next_page_path(path, json)
      return nil unless json.kind_of?(Hash)
      if (token = json["nextPageToken"])
        return with_query(path, "pageToken", token)
      elsif (token = json.dig("tokenPagination", "nextPageToken"))
        return with_query(path, "token", token)
      end
      return nil
    end

    def with_query(path, key, value)
      uri = URI.parse(path)
      query = URI.decode_www_form(uri.query.to_s).reject { |k, _| k == key } << [key, value]
      uri.query = URI.encode_www_form(query)
      return uri.to_s
    end

    def merge_pages(pages)
      json = pages.first.dup
      json.each_key do |key|
        next unless json[key].kind_of?(Array)
        json[key] = pages.flat_map { |page| page[key] || [] }
      end
      json.delete("nextPageToken")
      json.delete("tokenPagination")
      return json
    end
  end
end

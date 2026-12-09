# Run by `rake asc_api_check`, not by the spec suite (not named *_spec.rb).
# Calls every method of spaceship's App Store Connect API modules as an API-key client, against a
# catch-all stub, and writes each request to ASC_API_CHECK_REQUESTS as one JSON line.
# Reads are called once with each set of path arguments; writes get every keyword, with placeholders.
require 'json'
require 'spaceship'
require 'webmock'

describe 'App Store Connect API requests' do
  PLACEHOLDER = 'PLACEHOLDER'.freeze
  ASC_HOST = 'api.appstoreconnect.apple.com'.freeze

  # Some arguments are iterated over, so they need the right shape
  def value_for(name)
    n = name.to_s
    return ['IOS'] if n == 'platforms'
    return { 'USA' => true } if n == 'territories'
    return [{ locale: 'en-US', title: PLACEHOLDER }] if n == 'localized_titles'
    return [{ email: 'a@example.com', firstName: PLACEHOLDER, lastName: PLACEHOLDER }] if n == 'beta_testers'
    return {} if %w(attributes filter).include?(n)
    # patch_app_info_categories only sends the categories whose key is in the map
    return %i(primary_category_id primary_subcategory_one_id primary_subcategory_two_id secondary_category_id secondary_subcategory_one_id secondary_subcategory_two_id).to_h { |k| [k, PLACEHOLDER] } if n == 'category_id_map'
    # patch_user and post_user_invitation drop the visible apps when all apps are visible
    return false if n == 'all_apps_visible'
    return ["#{PLACEHOLDER}1"] if n.end_with?('_ids') || n == 'ids'
    return [] if %w(settings roles certificates devices emails).include?(n)
    return true if %w(enabled provisioning_allowed).include?(n) || n.start_with?('is_')
    PLACEHOLDER
  end

  def names_of(parameters, *types)
    parameters.filter_map { |type, name| name if types.include?(type) }
  end

  # Reads get path arguments only, together or one at a time (some take one of several ids)
  def attempts_for(method_name, parameters)
    keys = names_of(parameters, :keyreq, :key)
    required = names_of(parameters, :keyreq)
    path_keys = keys.select { |n| n.to_s.end_with?('_id') }
    return [required | path_keys] + path_keys.map { |k| required | [k] } + [required] if method_name.to_s.start_with?('get_', 'fetch_')
    [keys, required | path_keys, required]
  end

  it 'records them' do
    Spaceship::ConnectAPI.token = Spaceship::ConnectAPI::Token.from_json_file(File.expand_path('spaceship/spec/connect_api/fixtures/asc_key.json'))
    client = Spaceship::ConnectAPI.client
    stub_request(:any, /.*/).to_return(status: 200, body: '{"data":{}}', headers: { 'Content-Type' => 'application/json' })
    modules = [Spaceship::ConnectAPI::Tunes::API, Spaceship::ConnectAPI::TestFlight::API,
               Spaceship::ConnectAPI::Users::API, Spaceship::ConnectAPI::Provisioning::API]

    not_called = []
    File.open(ENV.fetch('ASC_API_CHECK_REQUESTS'), 'w') do |out|
      current = nil
      recorded = 0
      WebMock.after_request do |req, _res|
        # A later attempt that left an id out sends nil in the URL (/v1/apps/): not a request spaceship makes
        next if current['attempt'] > 0 && (req.uri.path.end_with?('/') || req.uri.path.include?('//'))
        recorded += 1 if req.uri.host == ASC_HOST
        out.puts(JSON.generate(current.merge('verb' => req.method.to_s.upcase, 'uri' => req.uri.to_s, 'body' => req.body)))
      end

      modules.each do |mod|
        mod.instance_methods(false).sort.each do |m|
          next if m.to_s.include?('request_client')
          method = mod.instance_method(m)
          file, line = method.source_location
          current = { 'method' => m.to_s, 'location' => "#{file.sub(%r{\A.*?(?=spaceship/lib/)}, '')}:#{line}" }
          positional = names_of(method.parameters, :req).map { |n| value_for(n) }
          before = recorded
          # Reads run every attempt, so a method that picks its URL from the ids it gets has each URL checked
          read = m.to_s.start_with?('get_', 'fetch_')
          attempts_for(m, method.parameters).uniq.each_with_index do |names, i|
            current['attempt'] = i
            client.public_send(m, *positional, **names.to_h { |n| [n, value_for(n)] })
            break unless read
          rescue StandardError
            # an error after the request (the stub's empty answer) still counts as sent
            break if !read && recorded > before
          end
          not_called << "#{current['location']} #{m}" if recorded == before
        end
      end
    end
    File.write("#{ENV.fetch('ASC_API_CHECK_REQUESTS')}.not_called", not_called.join("\n"))
  ensure
    Spaceship::ConnectAPI.token = nil
  end
end

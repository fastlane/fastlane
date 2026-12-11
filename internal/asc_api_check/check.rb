# Compares the requests probe.rb recorded with Apple's App Store Connect API OpenAPI spec.
# usage: ruby check.rb <openapi.oas.json> <requests.jsonl> <known_findings.yml> <report.md> [base_requests.jsonl]
# Exits 1 when a finding is not in known_findings.yml (nor, with base_requests, in the base), and,
# with base_requests, when the change makes an entry of known_findings.yml obsolete.
#
# Findings: unknown_path (no documented path), unknown_verb, deprecated_op, unknown_param,
# unknown_value (an include or fields value outside the enum), deprecated_param, unknown_key
# (a body key the request schema does not define), deprecated_key, unknown_enum, no_request_body.
require 'json'
require 'uri'
require 'yaml'

module AscApiCheck
  class Spec
    VERBS = %w(get post patch put delete).freeze

    attr_reader :version

    def initialize(oas)
      @oas = oas
      @version = oas.dig('info', 'version')
      # Literal segments first, so /v1/apps/{id}/builds wins over /v1/apps/{id}/{relationship}
      @routes = oas['paths'].map { |template, ops| [template, Regexp.new("\\A#{template.gsub(/\{[^}]+\}/, '[^/]+')}\\z"), ops] }
                            .sort_by { |template, _, _| template.count('{') }
    end

    # [endpoint, [[kind, detail], ...]], or nil for requests that are not to the App Store Connect API
    def check(verb, uri, body)
      return nil unless uri.host == 'api.appstoreconnect.apple.com'
      path = uri.path.chomp('/')
      verb = verb.downcase
      matches = @routes.select { |_, re, _| re.match?(path) }
      return [generic(path), [['unknown_path', '']]] if matches.empty?
      route = matches.find { |_, _, ops| ops[verb] }
      return [matches.first[0], [['unknown_verb', "documented #{(matches.first[2].keys & VERBS).map(&:upcase).join(', ')}"]]] unless route

      template, _, ops = route
      op = ops[verb]
      findings = []
      findings << ['deprecated_op', ''] if op['deprecated']
      findings.concat(check_query(op, uri.query))
      findings.concat(check_body(op, body)) if body
      [template, findings]
    end

    private

    def generic(path)
      version, rest = path.match(%r{\A(/v\d+)(/.*)\z}).captures
      version + rest.gsub(%r{/(?=[^/]*\d)[^/]+|/PLACEHOLDER\w*}, '/{id}')
    end

    def check_query(op, query)
      params = (op['parameters'] || []).map { |p| deref(p) }.to_h { |p| [p['name'], p] }
      URI.decode_www_form(query.to_s).flat_map do |name, value|
        next [] if name == 'cursor' # Apple's paging token, from links.next; not listed as a parameter
        param = params[name]
        next [['unknown_param', name]] unless param
        found = []
        found << ['deprecated_param', name] if param['deprecated']
        enum = param.dig('schema', 'items', 'enum') || param.dig('schema', 'enum')
        if enum && (name == 'include' || name.start_with?('fields['))
          found.concat((value.split(',') - enum).map { |v| ['unknown_value', "#{name}=#{v}"] })
        end
        found
      end
    end

    def check_body(op, raw)
      body = begin
               JSON.parse(raw)
             rescue JSON::ParserError
               nil
             end
      schema = op.dig('requestBody', 'content', 'application/json', 'schema')
      return [['no_request_body', '']] unless schema
      found = []
      walk(body, schema, 'body', found) if body.kind_of?(Hash)
      found
    end

    def walk(value, schema, path, found)
      schema = flatten(schema)
      return unless schema.kind_of?(Hash)
      case value
      when Hash
        props = schema['properties'] or return # free-form object
        value.each do |key, v|
          prop = props[key]
          next found << ['unknown_key', "#{path}.#{key}"] unless prop
          found << ['deprecated_key', "#{path}.#{key}"] if deref(prop)['deprecated']
          walk(v, prop, "#{path}.#{key}", found)
        end
      when Array
        value.each { |v| walk(v, schema['items'], "#{path}[]", found) } if schema['items']
      when String
        # Placeholders and ${local-id} references are the probe's, not values to check
        found << ['unknown_enum', "#{path} = #{value}"] if schema['enum'] && !schema['enum'].include?(value) && !value.include?('PLACEHOLDER') && !value.start_with?('${')
      end
    end

    def deref(obj)
      obj = @oas.dig(*obj['$ref'].split('/')[1..]).merge(obj.except('$ref')) while obj.kind_of?(Hash) && obj['$ref']
      obj
    end

    # oneOf/anyOf/allOf merged: a key allowed by any branch is allowed
    def flatten(schema)
      schema = deref(schema)
      return schema unless schema.kind_of?(Hash)
      branches = %w(oneOf anyOf allOf).flat_map { |k| schema[k] || [] }
      return schema if branches.empty?
      merged = schema.except('oneOf', 'anyOf', 'allOf')
      branches.map { |b| flatten(b) }.compact.each do |b|
        merged['properties'] = (merged['properties'] || {}).merge(b['properties'] || {}) { |_k, x, y| { 'oneOf' => [x, y] } }
        merged['enum'] = (merged['enum'] || []) | b['enum'] if b['enum']
        merged['items'] ||= b['items']
      end
      merged
    end
  end

  # { finding => Set of "`method` (location)" }, and the number of endpoints checked
  def self.findings_in(spec, requests_path)
    findings = Hash.new { |h, k| h[k] = Set.new }
    endpoints = Set.new
    File.foreach(requests_path) do |line|
      req = JSON.parse(line)
      endpoint, found = spec.check(req['verb'], URI(req['uri']), req['body'].to_s.empty? ? nil : req['body'])
      next unless endpoint
      endpoints << "#{req['verb']} #{endpoint}"
      found.each { |kind, detail| findings[[kind, req['verb'], endpoint, detail].reject(&:empty?).join(' ')] << "`#{req['method']}` (#{req['location']})" }
    end
    [findings, endpoints.size]
  end

  # With base_requests (the probe run on the base of a pull request), only findings the change adds
  # count as new, so a change at Apple cannot fail an unrelated pull request; and entries the change
  # makes obsolete fail too, so they are removed with the fix.
  def self.run(spec_path, requests_path, known_path, report_path, base_requests = nil)
    spec = Spec.new(JSON.parse(File.read(spec_path)))
    known = (YAML.safe_load_file(known_path) || []).to_h { |entry| [entry['finding'], entry] }
    findings, endpoints = findings_in(spec, requests_path)

    if base_requests
      base = findings_in(spec, base_requests).first.keys
      new_findings = findings.keys.sort - base - known.keys
      gone = (known.keys & base) - findings.keys
    else
      new_findings = findings.keys.sort - known.keys
      gone = known.keys.sort - findings.keys
    end

    obsolete_fails = base_requests && !gone.empty?
    report = ["App Store Connect API check: Apple's spec #{spec.version}, #{endpoints} endpoints, " \
              "#{findings.size} findings, #{new_findings.size} new#{' in this change' if base_requests}.", '']
    unless new_findings.empty?
      report << '## New: not in Apple\'s spec' << '' << '| Finding | spaceship |' << '|---|---|'
      new_findings.each { |f| report << "| `#{f}` | #{findings[f].to_a.join(', ')} |" }
      report << '' << 'Fix the request, or add the finding to `internal/asc_api_check/known_findings.yml` with a reason.' << ''
    end
    unless gone.empty?
      report << "## No longer found: remove from known_findings.yml#{' in this change' if base_requests}" << ''
      gone.sort.each { |f| report << "- `#{f}`" }
      report << ''
    end
    not_called = not_called_in(requests_path)
    # By file and method, without the line: a change that only moves a method is not a new miss
    base_not_called = base_requests ? not_called_in(base_requests).map { |l| l.sub(/:\d+ /, ' ') } : nil
    new_not_called = base_requests ? not_called.reject { |l| base_not_called.include?(l.sub(/:\d+ /, ' ')) } : []
    unless new_not_called.empty?
      report << '## Not checked, new in this change: the probe could not call these methods' << ''
      new_not_called.each { |l| report << "- #{l}" }
      report << '' << 'Give the probe an argument shape it can call them with (`value_for` in probe.rb).' << ''
    end
    unless (not_called - new_not_called).empty?
      report << '## Not checked: the probe could not call these methods' << ''
      (not_called - new_not_called).each { |l| report << "- #{l}" }
      report << ''
    end
    File.write(report_path, report.join("\n"))
    puts(report)
    new_findings.empty? && !obsolete_fails && new_not_called.empty?
  end

  def self.not_called_in(requests_path)
    path = "#{requests_path}.not_called"
    File.exist?(path) ? File.readlines(path, chomp: true).reject(&:empty?) : []
  end
end

exit(AscApiCheck.run(*ARGV) ? 0 : 1) if $PROGRAM_NAME == __FILE__

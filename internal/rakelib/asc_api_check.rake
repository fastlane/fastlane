ASC_OPENAPI_SPEC_URL = "https://developer.apple.com/sample-code/app-store-connect/app-store-connect-openapi-specification.zip".freeze

# Apple's current spec, unzipped into dir
def download_asc_openapi_spec(dir)
  require 'net/http'
  require 'zip'

  uri = URI(ASC_OPENAPI_SPEC_URL)
  response = nil
  5.times do
    response = Net::HTTP.get_response(uri)
    break unless response.kind_of?(Net::HTTPRedirection)
    uri = URI.join(uri, response['location'])
  end
  raise "Could not download #{ASC_OPENAPI_SPEC_URL}: HTTP #{response.code}" unless response.kind_of?(Net::HTTPSuccess)

  zip_path = File.join(dir, "spec.zip")
  File.binwrite(zip_path, response.body)
  spec_path = File.join(dir, "openapi.oas.json")
  Zip::File.open(zip_path) do |zip|
    entry = zip.glob("*.oas.json").first or raise("No *.oas.json in #{ASC_OPENAPI_SPEC_URL}")
    File.write(spec_path, entry.get_input_stream.read)
  end
  spec_path
end

def run_asc_api_probe(requests, lib: nil)
  args = ["rspec", "internal/asc_api_check/probe.rb", "--format", "progress"]
  args += ["-I", lib] if lib # loads that spaceship instead of this checkout's
  sh({ "ASC_API_CHECK_REQUESTS" => requests }, *args)
end

desc "Check spaceship's App Store Connect API requests against Apple's current OpenAPI spec (internal/asc_api_check/README.md)"
task :asc_api_check do
  require 'tmpdir'

  dir = ENV["ASC_API_CHECK_DIR"] || Dir.mktmpdir("asc_api_check")
  FileUtils.mkdir_p(dir)
  spec_path = ENV["ASC_API_CHECK_SPEC"] || download_asc_openapi_spec(dir)
  requests = File.join(dir, "requests.jsonl")
  report = File.join(dir, "report.md")
  FileUtils.rm_f([requests, report])
  run_asc_api_probe(requests)

  # ASC_API_CHECK_BASE=<git ref>: only fail on findings this checkout adds to that ref's spaceship
  base_requests = []
  if (base = ENV["ASC_API_CHECK_BASE"])
    base_dir = File.join(dir, "base")
    FileUtils.rm_rf(base_dir)
    FileUtils.mkdir_p(base_dir)
    sh("git", "archive", "--format=tar", "-o", File.join(dir, "base.tar"), base, "spaceship/lib")
    sh("tar", "-xf", File.join(dir, "base.tar"), "-C", base_dir)
    base_requests = [File.join(dir, "base_requests.jsonl")]
    run_asc_api_probe(base_requests.first, lib: File.join(base_dir, "spaceship/lib"))
  end

  ruby("internal/asc_api_check/check.rb", spec_path, requests, "internal/asc_api_check/known_findings.yml", report, *base_requests)
end

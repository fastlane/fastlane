# App Store Connect API check

Compares the requests spaceship sends to the App Store Connect API with Apple's current OpenAPI spec: paths, verbs, query parameters, body keys and deprecated operations. Requests outside the spec fail with an API key even when the specs, which stub them, pass (#30801).

```
bundle exec rake asc_api_check
```

It downloads Apple's spec (or uses `ASC_API_CHECK_SPEC=path/to/openapi.oas.json`), runs `probe.rb`, which calls every method of the ConnectAPI API modules as an API-key client against a catch-all stub, and checks each recorded request with `check.rb`. The report goes to stdout and to `report.md` in `ASC_API_CHECK_DIR` (a temporary directory by default).

It fails on findings not listed in `known_findings.yml`. For a new one, fix the request, or add it there with a reason. Findings listed there but no longer found are reported, to be removed.

With `ASC_API_CHECK_BASE=<git ref>`, it also runs the probe on that ref's `spaceship/lib` and only fails on findings this checkout adds, so a change at Apple cannot fail an unrelated pull request. It also fails when the change makes an entry of `known_findings.yml` obsolete (remove the entry with the fix), and when the probe can no longer call a method it could call on the base.

`.github/workflows/asc_api_check.yml` runs it:
- every Monday, against Apple's latest spec, and opens or updates an issue when it fails, under its own title when the check could not run;
- on pull requests that touch `spaceship/lib/spaceship/connect_api`, comparing with the base. A pull request that adds a request outside the spec on purpose adds its finding to `known_findings.yml` with a reason.

Limits:
- "Not in Apple's spec" means undocumented, not broken: many of these work with an Apple ID login.
- The probe sends placeholder arguments, so it checks the keys and values a method builds itself, not those its callers pass in through `attributes:`.
- Requests to the Apple ID endpoints (iris, the developer portal) are not checked: Apple publishes no spec for them.

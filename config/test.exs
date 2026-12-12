import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :cockpit, Cockpit.Repo,
  database: Path.expand("../cockpit_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :cockpit, CockpitWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: Base.encode64(:crypto.strong_rand_bytes(48)),
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# The fixture brain, never the real one
config :cockpit, :brain, path: Path.expand("../test/fixtures/brain", __DIR__), show_private: false

# A fake Cloudflare Access team (test/support/access_team.ex): keys made at run time, never a real secret
config :cockpit, :access,
  team_domain: "https://test-team.cloudflareaccess.com",
  aud: "test-aud-0123456789",
  allowed_emails: "owner@example.com",
  dev_bypass: "false"

config :cockpit, :jwks_fetcher, {Cockpit.AccessTeam, :fetch}

config :cockpit, :allowed_hosts, ["cockpit-phoenix.example.com", "www.example.com"]

config :cockpit, CockpitWeb.Endpoint, check_origin: ["https://cockpit-phoenix.example.com"]

# « Demander au brain »: no engine by default; tests set {:fake, text}. Claude calls go to Req.Test, never the network.
config :cockpit, :ask, engine: nil, per_hour: 20, cap_cents: 500
config :cockpit, :ask_req_options, plug: {Req.Test, Cockpit.Ask}

# Web push: own test keys under tmp/, push services stubbed with Req.Test; no scheduler, no agenda unless a test sets one
config :cockpit, :push, keys_file: Path.expand("../tmp/test-vapid.json", __DIR__)
config :cockpit, :push_req_options, plug: {Req.Test, Cockpit.Push}
config :cockpit, :jobs, enabled: false

# WhatsApp: disabled by default; tests start an inbox with the fake client in a temporary folder
config :cockpit, :whatsapp, client: nil

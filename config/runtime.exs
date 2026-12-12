import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/cockpit start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :cockpit, CockpitWeb.Endpoint, server: true
end

config :cockpit, CockpitWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

# The brain copy this run reads (never your only copy). Private parts stay hidden unless BRAIN_SHOW_PRIVATE=true.
if config_env() != :test do
  brain_path =
    System.get_env("BRAIN_PATH") ||
      if(config_env() == :dev,
        do: "demo-brain",
        else: raise("environment variable BRAIN_PATH is missing")
      )

  config :cockpit, :brain,
    path: brain_path,
    show_private: System.get_env("BRAIN_SHOW_PRIVATE") == "true"
end

# « Demander au brain »: off unless a key file is given (the key is read from the file at call time, never logged)
if config_env() != :test do
  config :cockpit, :ask,
    engine:
      (case System.get_env("ASK_CLAUDE_KEY_FILE") do
         nil -> nil
         "" -> nil
         file -> {:claude, file, System.get_env("ASK_CLAUDE_MODEL", "")}
       end),
    per_hour: String.to_integer(System.get_env("ASK_PER_HOUR", "20")),
    cap_cents: String.to_integer(System.get_env("ASK_CAP_CENTS", "500"))
end

# Web push: cockpit-phoenix's own VAPID keys (made on first use, 0600) next to its SQLite; the scheduler (evening
# recap) runs in prod only. No agenda source until the owner gives this instance its own read access.
if config_env() != :test do
  data_dir =
    case System.get_env("DATABASE_PATH") do
      nil -> Path.expand("../tmp", __DIR__)
      db -> Path.dirname(db)
    end

  config :cockpit, :push,
    keys_file: System.get_env("PUSH_KEYS_FILE") || Path.join(data_dir, "vapid.json"),
    subject: "mailto:owner@example.com"

  config :cockpit, :jobs, enabled: config_env() == :prod

  # WhatsApp: no real client, never a QR or a linked device. Dev shows the fake client's fictional chats;
  # production stays disabled (`Cockpit.WhatsApp.enabled?/0` refuses the fake there too).
  config :cockpit, :whatsapp,
    client: if(config_env() == :dev, do: :fake, else: nil),
    dir: Path.join(data_dir, "whatsapp")
end

# Cloudflare Access (validated at boot by Cockpit.Access.Config: the app refuses to start without them)
if config_env() != :test do
  config :cockpit, :access,
    team_domain: System.get_env("ACCESS_TEAM_DOMAIN"),
    aud: System.get_env("ACCESS_AUD"),
    allowed_emails: System.get_env("ACCESS_ALLOWED_EMAILS"),
    dev_bypass: System.get_env("ACCESS_DEV_BYPASS")
end

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :cockpit, CockpitWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Gettext translations
        ~r"priv/gettext/.*\.po$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/cockpit_web/router\.ex$"E,
        ~r"lib/cockpit_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  database_path =
    System.get_env("DATABASE_PATH") ||
      raise """
      environment variable DATABASE_PATH is missing.
      For example: /etc/cockpit/cockpit.db
      """

  config :cockpit, Cockpit.Repo,
    database: database_path,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "5")

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host =
    System.get_env("PHX_HOST") ||
      raise "environment variable PHX_HOST is missing (cockpit-phoenix.example.com)"

  config :cockpit, :allowed_hosts, [host]

  config :cockpit, CockpitWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    # nginx in front; never listen beyond the loopback
    http: [ip: {127, 0, 0, 1}],
    check_origin: ["https://" <> host],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :cockpit, CockpitWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :cockpit, CockpitWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end

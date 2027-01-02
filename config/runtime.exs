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
#     PHX_SERVER=true bin/padocs start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :padocs, PadocsWeb.Endpoint, server: true
end

if config_env() != :test do
  config :padocs, PadocsWeb.Endpoint,
    http: [port: String.to_integer(System.get_env("PORT", "4000"))]
end

# The public host name: PHX_HOST, or the host name the platform gives the
# application: on Fly.io <app>.fly.dev, from the FLY_APP_NAME that Fly sets in
# every machine; on Render <service>.onrender.com, RENDER_EXTERNAL_HOSTNAME.
public_host =
  System.get_env("PHX_HOST") ||
    if(fly_app = System.get_env("FLY_APP_NAME"), do: "#{fly_app}.fly.dev") ||
    System.get_env("RENDER_EXTERNAL_HOSTNAME") ||
    "example.com"

# With DATABASE_ADAPTER=hrana (see config/config.exs), the database is a libSQL
# server, e.g. Bunny Database, in every environment.
if System.get_env("DATABASE_ADAPTER") == "hrana" do
  config :padocs, Padocs.SqliteRepo,
    uri:
      System.get_env("BUNNY_DATABASE_URL") ||
        raise("environment variable BUNNY_DATABASE_URL is missing"),
    auth_token: System.get_env("BUNNY_DATABASE_AUTH_TOKEN")
end

# Sign-in with GitHub and GitLab: an OAuth application on each, whose callback
# URL is <app>/auth/user/github/callback (resp. .../gitlab/callback). Without
# its client id and secret, the sign-in page does not offer the provider.
auth_url =
  if config_env() == :prod,
    do: "https://#{public_host}/auth",
    else: "http://localhost:#{System.get_env("PORT", "4000")}/auth"

if config_env() != :test do
  config :padocs, :github,
    client_id: System.get_env("GITHUB_CLIENT_ID"),
    client_secret: System.get_env("GITHUB_CLIENT_SECRET"),
    redirect_uri: auth_url

  # GITLAB_URL, for a self-hosted instance, must be one trusted to verify its
  # users' email addresses as gitlab.com does: whoever runs it could otherwise
  # sign in to any account here.
  config :padocs, :gitlab,
    base_url: System.get_env("GITLAB_URL", "https://gitlab.com"),
    client_id: System.get_env("GITLAB_CLIENT_ID"),
    client_secret: System.get_env("GITLAB_CLIENT_SECRET"),
    redirect_uri: auth_url

  # Comma-separated email addresses whose confirmed accounts have the
  # administrator role (see Padocs.Accounts.admin?/1 and ADR 0017). Read at
  # start in development and production; changes take effect at the next
  # restart.
  config :padocs, :admin_emails, System.get_env("ADMIN_EMAILS")
end

# The files of the documents, their images (see Padocs.Files): in an S3
# bucket when FILES_S3_BUCKET is set, e.g. on Tigris (`fly storage create`
# sets the AWS_* variables), under an optional FILES_S3_PREFIX; in a Bunny
# Storage zone when STORAGE_ZONE is set (with STORAGE_ACCESS_KEY,
# STORAGE_REGION or STORAGE_HOSTNAME, as Bunny names them). Read in
# development too, to try a storage service locally; otherwise a local
# folder (config/dev.exs, or FILES_PATH in production, below). Never in the
# tests, which stub the services.
remote_files_storage =
  cond do
    config_env() == :test ->
      nil

    bucket = System.get_env("FILES_S3_BUCKET") ->
      {Padocs.Files.S3Storage,
       bucket: bucket,
       prefix: System.get_env("FILES_S3_PREFIX", ""),
       endpoint:
         System.get_env("AWS_ENDPOINT_URL_S3") ||
           raise("environment variable AWS_ENDPOINT_URL_S3 is missing"),
       region: System.get_env("AWS_REGION", "auto"),
       access_key_id:
         System.get_env("AWS_ACCESS_KEY_ID") ||
           raise("environment variable AWS_ACCESS_KEY_ID is missing"),
       secret_access_key:
         System.get_env("AWS_SECRET_ACCESS_KEY") ||
           raise("environment variable AWS_SECRET_ACCESS_KEY is missing")}

    # The variables Bunny sets in a container linked to a storage zone
    zone = System.get_env("STORAGE_ZONE") ->
      {Padocs.Files.BunnyStorage,
       zone: zone,
       access_key:
         System.get_env("STORAGE_ACCESS_KEY") ||
           raise("environment variable STORAGE_ACCESS_KEY is missing"),
       hostname: System.get_env("STORAGE_HOSTNAME"),
       region: System.get_env("STORAGE_REGION")}

    true ->
      nil
  end

if remote_files_storage do
  config :padocs, Padocs.Files.Store, storage: remote_files_storage
end

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :padocs, PadocsWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Gettext translations
        ~r"priv/gettext/.*\.po$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/padocs_web/router\.ex$"E,
        ~r"lib/padocs_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  # Optional HTTP basic auth credentials for the LiveDashboard
  # (/admin/dashboard), in addition to signed-in administrators (ADR 0017).
  # Without them, only administrators can open the dashboard.
  config :padocs, :dashboard_auth,
    username: System.get_env("DASHBOARD_USER"),
    password: System.get_env("DASHBOARD_PASSWORD")

  # A local SQLite file: on Fly.io, on a volume, replicated to S3 by Litestream
  # which runs next to the release (see litestream.yml and bin/fly_start).
  if System.get_env("DATABASE_ADAPTER") != "hrana" do
    database_path =
      System.get_env("DATABASE_PATH") ||
        raise """
        environment variable DATABASE_PATH is missing.
        For example: /data/padocs.db
        """

    # SQLite runs one write transaction at a time: more connections only wait
    # longer on its lock, and each keeps a page cache of its own. That cache is
    # SQLite's default of 2 MB here, not ecto_sqlite3's 64 MB, which a growing
    # database would fill on every connection.
    config :padocs, Padocs.SqliteRepo,
      database: database_path,
      pool_size: String.to_integer(System.get_env("POOL_SIZE") || "3"),
      cache_size: -2000
  else
    # The libSQL server serializes the writes itself; the pool only bounds the
    # requests in flight.
    config :padocs, Padocs.SqliteRepo,
      pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10")
  end

  # Without a remote storage (above), the files go in FILES_PATH, by default
  # the folder `files` next to the SQLite database (on Fly.io, on the volume).
  # On Bunny, whose database is remote, FILES_PATH goes on a persistent volume.
  # Without any, in a temporary folder, lost when the container restarts.
  unless remote_files_storage do
    database_path = System.get_env("DATABASE_PATH")

    root =
      System.get_env("FILES_PATH") ||
        (database_path && Path.join(Path.dirname(database_path), "files")) ||
        Path.join(System.tmp_dir!(), "padocs_files")

    config :padocs, Padocs.Files.Store, storage: {Padocs.Files.LocalStorage, root: root}
  end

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

  config :padocs, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :padocs, PadocsWeb.Endpoint,
    url: [host: public_host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      # 16 acceptors (down from ThousandIsland's default 100) are plenty for a
      # 1-CPU instance and avoid ~250 idle processes at rest.
      thousand_island_options: [num_acceptors: 16]
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :padocs, PadocsWeb.Endpoint,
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
  #     config :padocs, PadocsWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Configuring the mailer
  #
  # In production you need to configure the mailer to use a different adapter.
  # Here is an example configuration for Mailgun:
  #
  #     config :padocs, Padocs.Mailer,
  #       adapter: Swoosh.Adapters.Mailgun,
  #       api_key: System.get_env("MAILGUN_API_KEY"),
  #       domain: System.get_env("MAILGUN_DOMAIN")
  #
  # Most non-SMTP adapters require an API client. Swoosh supports Req, Hackney,
  # and Finch out-of-the-box. This configuration is typically done at
  # compile-time in your config/prod.exs:
  #
  #     config :swoosh, :api_client, Swoosh.ApiClient.Req
  #
  # See https://swoosh.hexdocs.pm/Swoosh.html#module-installation for details.
end

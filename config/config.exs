# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :hamster_travel, :public_url, "http://localhost"

config :hamster_travel,
  ecto_repos: [HamsterTravel.Repo]

# Configures the endpoint
config :hamster_travel, HamsterTravelWeb.Endpoint,
  adapter: Bandit.PhoenixAdapter,
  url: [host: "localhost"],
  # LiveView sends photos in 64 KB chunks. Repeated bytes in an image can
  # exceed Bandit's default 25:1 ratio and disconnect the entire LiveView.
  # Keep compressed messages bounded while allowing those chunks to inflate.
  http: [
    websocket_options: [
      max_inflate_ratio: 1_100,
      max_frame_size: 128_000,
      max_fragmented_message_size: 128_000
    ]
  ],
  render_errors: [
    formats: [html: HamsterTravelWeb.ErrorHTML, json: HamsterTravelWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: HamsterTravel.PubSub,
  live_view: [signing_salt: "ZN8HpKjW"]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.28.2",
  default: [
    # Phoenix digests app.js, but does not rewrite JavaScript import paths. Keep
    # esbuild's content-hashed chunk names and ship their original files alongside
    # Phoenix's digested copies (phx.digest preserves both).
    args: ~w(
      js/app.js --bundle --format=esm --splitting
      --chunk-names=chunks/[name]-[hash] --target=es2020 --outdir=../priv/static/assets
    ),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => Path.expand("../deps", __DIR__)}
  ]

config :tailwind,
  version: "4.3.5",
  version_check: false,
  path: Path.expand("../assets/node_modules/.bin/tailwindcss", __DIR__),
  default: [
    args: ~w(
            --input=css/app.css
            --output=../priv/static/assets/app.css
            ),
    cd: Path.expand("../assets", __DIR__)
  ]

# Configures Elixir's Logger
config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

config :phoenix,
       :filter_parameters,
       ~w(password code code_verifier access_token refresh_token token consent client_secret download_url)

# Use Jason for currency and localisation
config :ex_cldr,
  json_library: Jason

config :ex_money,
  auto_start_exchange_rate_service: false,
  json_library: Jason

config :localize,
  allow_runtime_locale_download: true,
  default_locale: :en,
  otp_app: :hamster_travel,
  supported_locales: [:en, :ru]

config :waffle,
  storage: Waffle.Storage.S3,
  bucket: {:system, "AWS_S3_BUCKET"},
  asset_host: {:system, "S3_ASSET_HOST"}

config :ex_aws,
  http_client: ExAws.Request.Req,
  json_codec: Jason,
  access_key_id: [{:system, "AWS_ACCESS_KEY_ID"}, :instance_role],
  secret_access_key: [{:system, "AWS_SECRET_ACCESS_KEY"}, :instance_role],
  region: {:system, "AWS_REGION"}

config :petal_components,
       :error_translator_function,
       {HamsterTravelWeb.CoreComponents, :translate_error}

config :hamster_travel, HamsterTravelWeb.Telemetry,
  report_metrics: false,
  periodic_measurements_enabled: false

config :hamster_travel, :geonames_req_options, []

config :hamster_travel, :trip_pdf_renderer, HamsterTravelWeb.TripPdf.ChromicRenderer

config :live_stash, adapters: [LiveStash.Adapters.BrowserMemory]

# Keep autocomplete inside the Geoapify free plan unless explicitly configured otherwise.
config :hamster_travel, :places, requests_per_second: 5, daily_budget: 2_500

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

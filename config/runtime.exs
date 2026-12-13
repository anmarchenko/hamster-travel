import Config

# Pre-registered public OAuth client. Redirect URIs must exactly match those shown by the MCP client.
mcp_redirect_uris = System.get_env("MCP_REDIRECT_URIS", "") |> String.split(",", trim: true)

if Enum.any?(mcp_redirect_uris, fn value ->
     uri = URI.parse(value)

     uri.scheme != "https" or is_nil(uri.host) or not is_nil(uri.fragment) or
       not is_nil(uri.userinfo)
   end) do
  raise "MCP_REDIRECT_URIS must contain exact HTTPS callback URLs without fragments or userinfo"
end

config :hamster_travel,
       :mcp_clients,
       if(mcp_redirect_uris == [],
         do: %{},
         else: %{
           "hamster-travel" => %{
             name: "Hamster Travel travel planner",
             redirect_uris: mcp_redirect_uris
           }
         }
       )

config :hamster_travel, :places, api_key: System.get_env("GEOAPIFY_API_KEY")

config :hamster_travel, :mapbox,
  access_token: System.get_env("MAPBOX_ACCESS_TOKEN"),
  style_url: System.get_env("MAPBOX_STYLE_URL")

env_true? = fn value ->
  value
  |> to_string()
  |> String.downcase()
  |> then(&(&1 in ["1", "true", "yes", "on"]))
end

config :hamster_travel, :trip_pdf_renderer, HamsterTravelWeb.TripPdf.ChromicRenderer

if config_env() == :dev do
  # ChromicPDF's default executable list does not include Google Chrome's stable binary.
  if executable = System.get_env("CHROME_BIN") || System.find_executable("google-chrome-stable") do
    config :hamster_travel, ChromicPDF, chrome_executable: executable
  end
end

if config_env() == :test do
  config :hamster_travel, ChromicPDF, on_demand: true

  if executable = System.get_env("E2E_CHROMIUM") do
    config :hamster_travel, ChromicPDF,
      chrome_executable: executable,
      no_sandbox: true,
      session_pool: [size: 1]
  end
end

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.
if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  pool_size = String.to_integer(System.get_env("POOL_SIZE") || "10")

  config :hamster_travel, HamsterTravel.Repo,
    ssl: false,
    url: database_url,
    pool_size: pool_size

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

  phx_host = System.fetch_env!("PHX_HOST")
  phx_scheme = System.get_env("PHX_SCHEME", "https")
  phx_port = String.to_integer(System.get_env("PHX_PORT", "443"))
  http_port = String.to_integer(System.get_env("PORT", "4000"))

  default_origin =
    if (phx_scheme == "https" and phx_port == 443) or (phx_scheme == "http" and phx_port == 80) do
      "#{phx_scheme}://#{phx_host}"
    else
      "#{phx_scheme}://#{phx_host}:#{phx_port}"
    end

  config :hamster_travel, :public_url, default_origin

  check_origins =
    System.get_env("PHX_CHECK_ORIGINS", default_origin)
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))

  if check_origins == [] or
       Enum.any?(check_origins, &(not Regex.match?(~r/^https?:\/\/[^\/*]+(?::\d+)?$/, &1))) do
    raise "PHX_CHECK_ORIGINS must contain one or more explicit comma-separated HTTP(S) origins"
  end

  config :hamster_travel, HamsterTravelWeb.Endpoint,
    server: true,
    url: [scheme: phx_scheme, host: phx_host, port: phx_port],
    check_origin: check_origins,
    http: [
      ip: {0, 0, 0, 0},
      port: http_port
    ],
    secret_key_base: secret_key_base

  config :hamster_travel, HamsterTravelWeb.Telemetry,
    report_metrics: true,
    periodic_measurements_enabled: false

  config :hamster_travel, :warm_chromic_pdf, true

  chromic_pdf_on_demand? =
    System.get_env("CHROMIC_PDF_ON_DEMAND", "false")
    |> env_true?.()

  chromic_pdf_no_sandbox? =
    System.get_env("CHROMIC_PDF_NO_SANDBOX", "true")
    |> env_true?.()

  chromic_pdf_discard_stderr? =
    System.get_env("CHROMIC_PDF_DISCARD_STDERR", "true")
    |> env_true?.()

  chromic_pdf_disable_dev_shm_usage? =
    System.get_env("CHROMIC_PDF_DISABLE_DEV_SHM_USAGE", "false")
    |> env_true?.()

  chromic_pdf_pool_size =
    System.get_env("CHROMIC_PDF_POOL_SIZE", "4")
    |> String.to_integer()

  chromic_pdf_ghostscript_pool_size =
    System.get_env("CHROMIC_PDF_GHOSTSCRIPT_POOL_SIZE", "2")
    |> String.to_integer()

  if chromic_pdf_pool_size < 1 or chromic_pdf_ghostscript_pool_size < 1 do
    raise "ChromicPDF pool sizes must be positive integers"
  end

  chrome_args =
    if chromic_pdf_disable_dev_shm_usage? do
      "--disable-dev-shm-usage"
    else
      nil
    end

  config :hamster_travel, ChromicPDF,
    on_demand: chromic_pdf_on_demand?,
    no_sandbox: chromic_pdf_no_sandbox?,
    discard_stderr: chromic_pdf_discard_stderr?,
    chrome_args: chrome_args,
    chrome_executable: System.get_env("CHROME_BIN", "/usr/bin/chromium"),
    session_pool: [
      size: chromic_pdf_pool_size,
      timeout: 60_000,
      init_timeout: 60_000,
      checkout_timeout: 60_000,
      max_uses: 500
    ],
    ghostscript_pool: [size: chromic_pdf_ghostscript_pool_size]

  open_exchange_rates_app_id = System.fetch_env!("OPEN_EXCHANGE_RATES_APP_ID")

  config :ex_money,
    # 2 hours
    exchange_rates_retrieve_every: 7_200_000,
    open_exchange_rates_app_id: open_exchange_rates_app_id
end

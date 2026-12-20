defmodule HamsterTravel.Application do
  @moduledoc false

  use Boundary, top_level?: true, deps: [HamsterTravel, HamsterTravelWeb, HamsterTravel.Repo]
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications

  use Application
  require Logger

  @impl true
  def start(_type, _args) do
    chromic_pdf_opts = Application.get_env(:hamster_travel, ChromicPDF, [])
    log_chromic_pdf_startup_config(chromic_pdf_opts)

    children =
      [
        # Start the Ecto repository
        HamsterTravel.Repo,
        HamsterTravel.Places.GeoapifyRequestLimiter,
        HamsterTravel.Places.CategoryCache,
        Money.ExchangeRates.Retriever,
        {ChromicPDF, chromic_pdf_opts},
        # Start the Telemetry supervisor
        HamsterTravelWeb.Telemetry,
        # Start the PubSub system
        {Phoenix.PubSub, name: HamsterTravel.PubSub},
        # Start the Endpoint (http/https)
        HamsterTravelWeb.Endpoint
        # Start a worker by calling: HamsterTravel.Worker.start_link(arg)
        # {HamsterTravel.Worker, arg}
      ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: HamsterTravel.Supervisor]

    case Supervisor.start_link(children, opts) do
      {:ok, pid} ->
        warm_chromic_pdf()
        log_storage_startup_check()
        {:ok, pid}

      error ->
        error
    end
  end

  defp warm_chromic_pdf do
    if Application.get_env(:hamster_travel, :warm_chromic_pdf, false) do
      {duration_us, result} =
        :timer.tc(fn ->
          ChromicPDF.print_to_pdf(
            {:html, "<html><body><p>Hamster Travel PDF warm-up</p></body></html>"}
          )
        end)

      case result do
        {:ok, _pdf} ->
          Logger.info("ChromicPDF warm-up completed in #{div(duration_us, 1_000)}ms")

        {:error, reason} ->
          raise "ChromicPDF warm-up failed: #{inspect(reason)}"
      end
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    HamsterTravelWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp log_storage_startup_check do
    waffle_storage = Application.get_env(:waffle, :storage)

    if waffle_storage == Waffle.Storage.S3 do
      bucket = resolve_config_value(Application.get_env(:waffle, :bucket))
      asset_host = resolve_config_value(Application.get_env(:waffle, :asset_host))
      region = resolve_config_value(Application.get_env(:ex_aws, :region))
      access_key = summarize_access_key_source(Application.get_env(:ex_aws, :access_key_id))

      Logger.info(
        "Storage startup check: storage=s3 bucket=#{present_or_missing(bucket)} asset_host=#{present_or_missing(asset_host)} region=#{present_or_missing(region)}"
      )

      missing =
        []
        |> maybe_add_missing(bucket, "AWS_S3_BUCKET")
        |> maybe_add_missing(asset_host, "S3_ASSET_HOST")
        |> maybe_add_missing(region, "AWS_REGION")
        |> maybe_add_missing(access_key, "AWS_ACCESS_KEY_ID / instance role")

      if missing != [] do
        Logger.warning(
          "Storage startup check: missing or unresolved config #{Enum.join(missing, ", ")}"
        )
      end
    end
  end

  defp log_chromic_pdf_startup_config(chromic_pdf_opts) do
    effective_opts =
      chromic_pdf_opts
      |> Keyword.take([
        :on_demand,
        :no_sandbox,
        :discard_stderr,
        :chrome_args,
        :chrome_executable,
        :session_pool,
        :ghostscript_pool,
        :offline,
        :ignore_certificate_errors
      ])

    Logger.info("ChromicPDF startup config: #{inspect(effective_opts)}")
  end

  defp maybe_add_missing(missing, nil, key), do: missing ++ [key]
  defp maybe_add_missing(missing, "MISSING", key), do: missing ++ [key]
  defp maybe_add_missing(missing, _value, _key), do: missing

  defp present_or_missing(nil), do: "MISSING"
  defp present_or_missing(value), do: value

  defp resolve_config_value({:system, env_var}) when is_binary(env_var),
    do: System.get_env(env_var)

  defp resolve_config_value(value) when is_binary(value), do: value
  defp resolve_config_value(_), do: nil

  defp summarize_access_key_source(config) when is_list(config) do
    case Enum.find_value(config, &resolve_access_key_source/1) do
      nil -> "MISSING"
      value -> value
    end
  end

  defp summarize_access_key_source(config) do
    case resolve_access_key_source(config) do
      nil -> "MISSING"
      value -> value
    end
  end

  defp resolve_access_key_source({:system, env_var}) when is_binary(env_var) do
    case System.get_env(env_var) do
      nil -> nil
      key -> "env:#{env_var}:#{mask_key(key)}"
    end
  end

  defp resolve_access_key_source(:instance_role), do: "instance_role"
  defp resolve_access_key_source(_), do: nil

  defp mask_key(key) when is_binary(key) do
    String.slice(key, 0, 4) <> "***"
  end
end

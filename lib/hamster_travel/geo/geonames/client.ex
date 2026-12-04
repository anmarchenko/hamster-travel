defmodule HamsterTravel.Geo.Geonames.Client do
  @base_url "https://download.geonames.org/export/dump"

  require Logger

  def fetch_countries do
    Logger.info("Downloading countries...")

    case Req.get("#{@base_url}/countryInfo.txt", options()) do
      {:ok, %Req.Response{body: body} = resp} ->
        if resp.status < 400 do
          Logger.info("Countries downloaded")
          {:ok, body}
        else
          Logger.error("Failed to download countries: #{inspect(resp)}")
          {:error, "HTTP error: #{resp.status}"}
        end

      {:error, reason} = error_tuple ->
        Logger.error("Failed to download countries: #{inspect(reason)}")
        error_tuple
    end
  end

  def fetch_features_for_country(country_code) do
    Logger.info("Downloading features for #{country_code}...")

    case Req.get("#{@base_url}/#{country_code}.zip", options()) do
      {:ok, resp} ->
        if resp.status < 400 do
          Logger.info("Features downloaded for #{country_code}")

          parse_geonames_archive(resp, country_code)
        else
          Logger.error("Failed to download features for #{country_code}: #{inspect(resp)}")
          {:error, "HTTP error: #{resp.status}"}
        end

      {:error, reason} = error_tuple ->
        Logger.error("Failed to download features for #{country_code}: #{inspect(reason)}")
        error_tuple
    end
  end

  def fetch_alternate_names_for_country(country_code) do
    Logger.info("Downloading alternate names for #{country_code}...")

    case Req.get("#{@base_url}/alternatenames/#{country_code}.zip", options()) do
      {:ok, resp} ->
        if resp.status < 400 do
          Logger.info("Alternate names downloaded for #{country_code}")

          parse_geonames_archive(resp, country_code)
        else
          Logger.error("Failed to download alternate names for #{country_code}: #{inspect(resp)}")
          {:error, "HTTP error: #{resp.status}"}
        end

      {:error, reason} = error_tuple ->
        Logger.error("Failed to download alternate names for #{country_code}: #{inspect(reason)}")
        error_tuple
    end
  end

  defp parse_geonames_archive(%Req.Response{body: <<"PK", _::binary>> = zip}, country_code) do
    case :zip.extract(zip, [:memory]) do
      {:ok, files} -> extract_country_file(files, country_code)
      {:error, reason} -> {:error, {:invalid_archive, reason}}
    end
  end

  defp parse_geonames_archive(%Req.Response{body: files}, country_code) when is_list(files) do
    extract_country_file(files, country_code)
  end

  defp parse_geonames_archive(%Req.Response{body: text}, _country_code) when is_binary(text) do
    validate_text(text)
  end

  defp extract_country_file(files, country_code) do
    case List.keyfind(files, String.to_charlist("#{country_code}.txt"), 0) do
      {_, text} -> validate_text(text)
      nil -> {:error, :missing_country_file}
    end
  end

  defp validate_text(text) do
    if String.valid?(text) and String.contains?(text, "\t") do
      {:ok, text}
    else
      {:error, :invalid_dump}
    end
  end

  defp options do
    Keyword.merge(
      [receive_timeout: 120_000],
      Application.get_env(:hamster_travel, :geonames_req_options, [])
    )
  end
end

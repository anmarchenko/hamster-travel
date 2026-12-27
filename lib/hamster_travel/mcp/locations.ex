defmodule HamsterTravel.Mcp.Locations do
  @moduledoc false

  alias HamsterTravel.Geo
  alias HamsterTravel.Places
  alias HamsterTravel.Places.PlaceSuggestion
  alias HamsterTravel.Planning.Location

  @spec search(map(), map()) :: {:ok, map()} | {:error, map()}
  def search(user, args) do
    language = args["language"] || user.locale || "en"

    with {:ok, queries} <- prepare_queries(args["queries"], language) do
      results =
        queries
        |> Task.async_stream(&search_query/1,
          max_concurrency: 2,
          timeout: 60_000,
          on_timeout: :kill_task
        )
        |> Enum.zip(queries)
        |> Enum.map(fn
          {{:ok, result}, _query} ->
            result

          {{:exit, _reason}, query} ->
            Map.put(query.result, :error, search_error(:provider_error))
        end)

      {:ok, %{results: results}}
    end
  end

  @spec item_attrs(String.t(), map(), struct() | nil) :: {:ok, map()} | {:error, map()}
  def item_attrs(type, attrs, existing)
      when type in ~w(activity accommodation bookmarked_place) do
    cond do
      Map.has_key?(attrs, "address") && Map.has_key?(attrs, "location") ->
        invalid("location", "Supply address or location in each item")

      Map.has_key?(attrs, "address") ->
        {address, attrs} = Map.pop(attrs, "address")
        {:ok, Map.put(attrs, "location", %{"address" => address})}

      true ->
        normalize_fields(attrs, ["location"], existing)
    end
  end

  def item_attrs("transfer", attrs, existing),
    do: normalize_fields(attrs, ~w(departure_location arrival_location), existing)

  def item_attrs(_type, attrs, _existing), do: {:ok, attrs}

  defp prepare_queries(queries, language) do
    queries
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {query, index}, {:ok, prepared} ->
      text = String.trim(query["query"])

      with :ok <- validate_query(text, index),
           {:ok, context} <- city_context(query["city_id"], index) do
        purpose = String.to_existing_atom(query["purpose"])

        options =
          Keyword.merge(context,
            language: language,
            purpose: purpose,
            mode: if(purpose == :address, do: :address, else: :place)
          )

        {:cont, {:ok, prepared ++ [%{result: %{index: index, query: text}, options: options}]}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp validate_query(query, index) do
    if String.length(query) in 3..256,
      do: :ok,
      else: invalid("arguments.queries[#{index}].query", "Query must contain 3 to 256 characters")
  end

  defp city_context(nil, _index), do: {:ok, []}

  defp city_context(id, index) do
    case Geo.get_city(id) do
      nil ->
        invalid("arguments.queries[#{index}].city_id", "City ID was not found")

      city ->
        {:ok, [bias: {city.lat, city.lon}, country_codes: [city.country_code], city: city.name]}
    end
  end

  defp search_query(%{result: result, options: options}) do
    case Places.lookup(result.query, options) do
      {:ok, suggestions} ->
        Map.put(result, :places, Enum.map(suggestions, &candidate(&1, options)))

      {:error, reason} ->
        Map.put(result, :error, search_error(reason))
    end
  end

  defp candidate(suggestion, options) do
    point = PlaceSuggestion.location_attrs(suggestion, options[:mode])
    address = PlaceSuggestion.readable_address(suggestion.address, options[:language])

    %{
      name: PlaceSuggestion.selected_name(suggestion, options[:purpose]),
      address: if(address == "", do: suggestion.address, else: address),
      lat: point["lat"],
      lon: point["lon"],
      category: suggestion.category,
      airport_codes: suggestion.airport_codes
    }
    |> Map.reject(fn {_key, value} -> value in [nil, "", []] end)
  end

  defp search_error(:unavailable),
    do: %{
      code: "search_unavailable",
      message: "Place search is unavailable; freeform entry is available"
    }

  defp search_error(:rate_limited),
    do: %{code: "rate_limited", message: "Place search request budget is exhausted; retry later"}

  defp search_error(_),
    do: %{code: "search_error", message: "Place search failed; retry later"}

  defp normalize_fields(attrs, fields, existing) do
    Enum.reduce_while(fields, {:ok, attrs}, fn field, {:ok, result} ->
      case Map.fetch(result, field) do
        :error ->
          {:cont, {:ok, result}}

        {:ok, value} ->
          saved = existing && Map.get(existing, String.to_existing_atom(field))

          case normalize_location(value, field, saved) do
            {:ok, location} -> {:cont, {:ok, Map.put(result, field, location)}}
            error -> {:halt, error}
          end
      end
    end)
  end

  defp normalize_location(nil, _field, _existing), do: {:ok, nil}

  defp normalize_location(location, field, existing) do
    with :ok <- validate_point(location, field) do
      point? = Map.has_key?(location, "lat")

      attrs = %{
        "address" => location["address"],
        "lat" => location["lat"],
        "lon" => location["lon"],
        "location_source" => if(point?, do: "manual"),
        "location_provider_id" => nil,
        "location_attribution" => nil
      }

      {:ok, preserve_provenance(attrs, existing)}
    end
  end

  defp preserve_provenance(attrs, %Location{lat: lat, lon: lon} = existing)
       when is_number(lat) and is_number(lon) do
    if attrs["lat"] == lat && attrs["lon"] == lon do
      provenance =
        existing
        |> Map.take(~w(location_source location_provider_id location_attribution)a)
        |> Map.new(fn {field, value} -> {Atom.to_string(field), value} end)

      Map.merge(attrs, provenance)
    else
      attrs
    end
  end

  defp preserve_provenance(attrs, _existing), do: attrs

  defp validate_point(location, field) do
    cond do
      Map.has_key?(location, "lat") != Map.has_key?(location, "lon") ->
        invalid(field, "Supply latitude and longitude together")

      !Map.has_key?(location, "lat") && !Map.has_key?(location, "address") ->
        invalid(field, "Supply coordinates or an address, or use null to clear the location")

      true ->
        :ok
    end
  end

  defp invalid(path, message),
    do: {:error, %{code: "invalid_arguments", path: path, message: message}}
end

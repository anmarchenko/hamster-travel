defmodule HamsterTravel.Planning.MapPlace do
  @moduledoc false

  alias HamsterTravel.Planning.Location

  @spec params(map()) :: {:ok, map()} | :error
  def params(%{"name" => name, "lat" => lat, "lon" => lon} = place)
      when is_binary(name) and is_number(lat) and is_number(lon) do
    name = String.trim(name)

    address = if is_binary(place["address"]), do: String.slice(place["address"], 0, 512), else: ""

    location = %{
      "lat" => lat,
      "lon" => lon,
      "address" => address,
      "location_source" => "manual",
      "location_attribution" => %{"provider" => "mapbox"}
    }

    location =
      case place["provider_id"] do
        id when is_binary(id) and byte_size(id) in 1..512 ->
          Map.merge(location, %{
            "location_source" => "geoapify_place",
            "location_provider_id" => id,
            "location_attribution" => %{"provider" => "geoapify", "source" => "OpenStreetMap"}
          })

        _ ->
          location
      end

    if String.length(name) in 1..256 && Location.changeset(%Location{}, location).valid? do
      {:ok,
       Map.merge(Map.take(place, ["link", "description"]), %{
         "name" => name,
         "location" => location
       })}
    else
      :error
    end
  end

  def params(_), do: :error

  @spec same_place?(map(), map()) :: boolean()
  def same_place?(%{name: name, location: %{lat: lat, lon: lon}}, attrs)
      when is_number(lat) and is_number(lon) do
    String.downcase(name) == String.downcase(attrs["name"]) &&
      abs(lat - attrs["location"]["lat"]) < 0.00001 &&
      abs(lon - attrs["location"]["lon"]) < 0.00001
  end

  def same_place?(_, _), do: false
end

defmodule HamsterTravel.Planning.ProfileCosts do
  @moduledoc false

  alias HamsterTravel.Geo
  alias HamsterTravel.Geo.Country
  alias HamsterTravel.Planning.{Accommodation, Expense, Trip}

  @type hotel_entry :: %{
          id: integer(),
          name: String.t(),
          amount: Money.t(),
          nights: pos_integer(),
          link: String.t() | nil,
          country_iso: String.t() | nil,
          country_name: String.t() | nil,
          trip_name: String.t(),
          trip_slug: String.t(),
          year: integer() | nil
        }
  @type activity_entry :: %{
          id: integer(),
          name: String.t(),
          amount: Money.t(),
          trip_name: String.t(),
          trip_slug: String.t(),
          year: integer() | nil
        }
  @type rankings :: %{hotels: [hotel_entry()], activities: [activity_entry()]}

  @doc """
  Ranks recorded hotel stays by nightly cost and activities by total cost.
  Uses the application's inclusive night ranges and excludes items with missing
  prices or failed currency conversions. Booking.com country codes take priority
  over unambiguous itinerary matches when locating a hotel.
  """
  @spec build([Trip.t()], atom() | String.t(), String.t(), pos_integer()) :: rankings()
  def build(trips, currency, locale, limit \\ 5) do
    entries =
      Enum.reduce(trips, %{hotels: [], activities: []}, &trip_entries(&1, &2, currency, locale))

    %{hotels: rank(entries.hotels, limit), activities: rank(entries.activities, limit)}
  end

  defp trip_entries(trip, entries, currency, locale) do
    expenses = Enum.reject(trip.expenses, &Expense.budget_role_actual?/1)
    hotel_prices = Enum.group_by(expenses, & &1.accommodation_id)
    activity_prices = Enum.group_by(expenses, & &1.activity_id)

    hotels =
      trip.accommodations
      |> Enum.flat_map(&hotel_entry(&1, Map.get(hotel_prices, &1.id, []), trip, currency, locale))

    activities =
      trip.activities
      |> Enum.flat_map(&activity_entry(&1, Map.get(activity_prices, &1.id, []), trip, currency))

    %{hotels: entries.hotels ++ hotels, activities: entries.activities ++ activities}
  end

  defp hotel_entry(
         %Accommodation{start_day: first, end_day: last} = hotel,
         expenses,
         trip,
         currency,
         locale
       )
       when is_integer(first) and is_integer(last) and first >= 0 and last >= first do
    case item_total(expenses, currency) do
      nil ->
        []

      total ->
        uri = booking_uri(hotel.link)
        country = hotel_country(hotel, trip, uri)
        country_name = country && Geo.country_name(country, locale)
        nightly = Accommodation.price_per_night(%{hotel | expense: %Expense{price: total}})

        [
          trip_metadata(trip)
          |> Map.merge(%{
            id: hotel.id,
            name: hotel.name,
            amount: nightly,
            nights: last - first + 1,
            link: saved_link(hotel.link),
            country_iso: country && country.iso,
            country_name: country_name
          })
        ]
    end
  end

  defp hotel_entry(_hotel, _expenses, _trip, _currency, _locale), do: []

  defp activity_entry(activity, expenses, trip, currency) do
    case item_total(expenses, currency) do
      nil ->
        []

      total ->
        [Map.merge(trip_metadata(trip), %{id: activity.id, name: activity.name, amount: total})]
    end
  end

  defp item_total(expenses, currency) do
    total =
      Enum.reduce_while(expenses, Money.new(currency, 0), fn expense, total ->
        case convert_price(expense.price, total.currency) do
          {:ok, price} -> {:cont, Money.add!(total, price)}
          {:error, _reason} -> {:halt, nil}
        end
      end)

    if total && Decimal.positive?(total.amount), do: total
  end

  defp convert_price(price, currency) do
    if price.currency == currency || Decimal.equal?(price.amount, 0),
      do: {:ok, Money.new(currency, price.amount)},
      else: Money.to_currency(price, currency)
  end

  defp booking_uri(link) when is_binary(link) do
    uri = URI.parse(String.trim(link))
    host = String.downcase(uri.host || "")

    if uri.scheme in ["http", "https"] &&
         (host == "booking.com" || String.ends_with?(host, ".booking.com")),
       do: uri
  end

  defp booking_uri(_link), do: nil

  defp hotel_country(hotel, trip, uri) do
    case uri && Regex.run(~r"^/hotel/([a-zA-Z]{2})/", uri.path || "") do
      [_, iso] ->
        iso = String.upcase(iso)
        Enum.find(trip.countries, &(&1.iso == iso)) || %Country{iso: iso, name: iso, name_ru: iso}

      _ ->
        itinerary_country(hotel, trip)
    end
  end

  defp itinerary_country(hotel, trip) do
    countries =
      trip.destinations
      |> Enum.flat_map(&overlapping_country(&1, hotel))
      |> Enum.uniq_by(& &1.iso)

    case countries do
      [country] -> country
      [] -> single_country(trip.countries)
      _countries -> nil
    end
  end

  defp overlapping_country(
         %{city: %{country: %Country{} = country}, start_day: first, end_day: last},
         hotel
       )
       when is_integer(first) and is_integer(last) do
    if first <= hotel.end_day && last >= hotel.start_day, do: [country], else: []
  end

  defp overlapping_country(_destination, _hotel), do: []

  defp single_country(countries) do
    case Enum.uniq_by(countries, & &1.iso) do
      [country] -> country
      _countries -> nil
    end
  end

  defp saved_link(link) when is_binary(link) do
    link = String.trim(link)
    uri = URI.parse(link)

    if String.downcase(uri.scheme || "") in ["http", "https"] && uri.host not in [nil, ""],
      do: link
  end

  defp saved_link(_link), do: nil

  defp trip_metadata(%Trip{} = trip) do
    %{trip_name: trip.name, trip_slug: trip.slug, year: trip.start_date && trip.start_date.year}
  end

  defp rank(entries, limit) do
    entries
    |> Enum.sort_by(&{&1.trip_slug, &1.id})
    |> Enum.sort_by(& &1.amount.amount, {:desc, Decimal})
    |> Enum.take(limit)
  end
end

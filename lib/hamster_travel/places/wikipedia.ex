defmodule HamsterTravel.Places.Wikipedia do
  @moduledoc false

  alias HamsterTravel.Places.PlaceDetails

  @user_agent "HamsterTravel/0.1 (https://github.com/anmarchenko/hamster-travel)"

  @spec enrich(PlaceDetails.t(), String.t() | nil) :: PlaceDetails.t()
  def enrich(details, language) do
    language = if language == "ru", do: "ru", else: "en"

    with title when is_binary(title) <- article_title(details, language),
         {:ok, %{"query" => %{"pages" => [%{} = page | _]}}} <-
           request("https://#{language}.wikipedia.org/w/api.php",
             action: "query",
             prop: "extracts|pageprops",
             titles: title,
             redirects: 1,
             exintro: 1,
             explaintext: 1,
             exsentences: 3,
             formatversion: 2
           ),
         false <- Map.has_key?(page, "missing"),
         false <- disambiguation?(page["pageprops"]),
         text when is_binary(text) and text != "" <- page["extract"],
         title when is_binary(title) <- page["title"] do
      url =
        "https://#{language}.wikipedia.org/wiki/" <>
          URI.encode(String.replace(title, " ", "_"), &URI.char_unreserved?/1)

      %{details | introduction: String.trim(text), wikipedia_url: url}
    else
      _ -> details
    end
  end

  defp disambiguation?(properties) when is_map(properties),
    do: Map.has_key?(properties, "disambiguation")

  defp disambiguation?(_), do: false

  defp article_title(%{wikipedia: reference} = details, language) do
    case wikipedia_reference(reference) do
      {^language, title} ->
        title

      {source, title} ->
        translated_title(source, title, language) || wikidata_title(details.wikidata, language)

      _ ->
        wikidata_title(details.wikidata, language)
    end
  end

  defp wikipedia_reference(reference) when is_binary(reference) do
    case Regex.run(~r/^([a-z]{2,3}):(.+)$/u, reference) do
      [_, language, title] -> {language, title}
      _ -> nil
    end
  end

  defp wikipedia_reference(_), do: nil

  defp translated_title(source, title, language) do
    case request("https://#{source}.wikipedia.org/w/api.php",
           action: "query",
           prop: "langlinks",
           titles: title,
           redirects: 1,
           lllang: language,
           formatversion: 2
         ) do
      {:ok, %{"query" => %{"pages" => [%{"langlinks" => links} | _]}}} when is_list(links) ->
        Enum.find_value(links, fn
          %{"lang" => ^language, "title" => title} when is_binary(title) -> title
          _ -> nil
        end)

      _ ->
        nil
    end
  end

  defp wikidata_title(id, language) when is_binary(id) do
    site = "#{language}wiki"

    with true <- Regex.match?(~r/^Q[1-9][0-9]*$/, id),
         {:ok, %{"entities" => %{^id => %{"sitelinks" => sitelinks}}}} <-
           request("https://www.wikidata.org/w/api.php",
             action: "wbgetentities",
             ids: id,
             props: "sitelinks",
             sitefilter: "#{language}wiki"
           ) do
      case sitelinks do
        %{^site => %{"title" => title}} when is_binary(title) -> title
        _ -> nil
      end
    else
      _ -> nil
    end
  end

  defp wikidata_title(_, _), do: nil

  defp request(url, params) do
    options = Application.get_env(:hamster_travel, :wikipedia_req_options, [])

    [
      url: url,
      params: Keyword.put(params, :format, "json"),
      headers: [{"user-agent", @user_agent}],
      connect_options: [timeout: 2_000],
      receive_timeout: 3_000,
      redirect: false,
      retry: false
    ]
    |> Keyword.merge(options)
    |> Req.get()
    |> case do
      {:ok, %{status: 200, body: body}} when is_map(body) -> {:ok, body}
      _ -> {:error, :unavailable}
    end
  end
end

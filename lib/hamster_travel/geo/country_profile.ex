defmodule HamsterTravel.Geo.CountryProfile do
  @moduledoc """
  Country profile facts keyed by ISO code. Local names and calling codes are
  adapted from Annexare countries-list 3.4.1, checked against GeoNames and NANPA.
  Traffic sides follow https://www.worldstandards.eu/cars/list-of-left-driving-countries/
  and https://cv.cm/en/datasets/driving-side/.
  """

  alias Localize.DateTime.Timezone

  # The MIT License (MIT)
  #
  # Copyright (c) 2014 Annexare Studio
  #
  # Permission is hereby granted, free of charge, to any person obtaining a copy
  # of this software and associated documentation files (the "Software"), to deal
  # in the Software without restriction, including without limitation the rights
  # to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  # copies of the Software, and to permit persons to whom the Software is
  # furnished to do so, subject to the following conditions:
  #
  # The above copyright notice and this permission notice shall be included in all
  # copies or substantial portions of the Software.
  #
  # THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  # IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  # FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  # AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  # LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  # OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  # SOFTWARE.

  # One local name, international calling prefixes, and side of the road.
  @profiles %{
    "AD" => {"Andorra", ["+376"], :right},
    "AE" => {"الإمارات العربية المتحدة", ["+971"], :right},
    "AF" => {"افغانستان", ["+93"], :right},
    "AG" => {"Antigua and Barbuda", ["+1 268"], :left},
    "AI" => {"Anguilla", ["+1 264"], :left},
    "AL" => {"Shqipëria", ["+355"], :right},
    "AM" => {"Հայաստան", ["+374"], :right},
    "AO" => {"Angola", ["+244"], :right},
    "AR" => {"Argentina", ["+54"], :right},
    "AS" => {"American Samoa", ["+1 684"], :right},
    "AT" => {"Österreich", ["+43"], :right},
    "AU" => {"Australia", ["+61"], :left},
    "AW" => {"Aruba", ["+297"], :right},
    "AX" => {"Åland", ["+358"], :right},
    "AZ" => {"Azərbaycan", ["+994"], :right},
    "BA" => {"Bosna i Hercegovina", ["+387"], :right},
    "BB" => {"Barbados", ["+1 246"], :left},
    "BD" => {"Bangladesh", ["+880"], :left},
    "BE" => {"België", ["+32"], :right},
    "BF" => {"Burkina Faso", ["+226"], :right},
    "BG" => {"България", ["+359"], :right},
    "BH" => {"البحرين", ["+973"], :right},
    "BI" => {"Burundi", ["+257"], :right},
    "BJ" => {"Bénin", ["+229"], :right},
    "BL" => {"Saint-Barthélemy", ["+590"], :right},
    "BM" => {"Bermuda", ["+1 441"], :left},
    "BN" => {"Negara Brunei Darussalam", ["+673"], :left},
    "BO" => {"Bolivia", ["+591"], :right},
    "BQ" => {"Caribisch Nederland", ["+599"], :right},
    "BR" => {"Brasil", ["+55"], :right},
    "BS" => {"Bahamas", ["+1 242"], :left},
    "BT" => {"འབྲུག་ཡུལ་", ["+975"], :left},
    "BW" => {"Botswana", ["+267"], :left},
    "BY" => {"Беларусь", ["+375"], :right},
    "BZ" => {"Belize", ["+501"], :right},
    "CA" => {"Canada", ["+1"], :right},
    "CC" => {"Cocos (Keeling) Islands", ["+61"], :left},
    "CD" => {"République démocratique du Congo", ["+243"], :right},
    "CF" => {"Ködörösêse tî Bêafrîka", ["+236"], :right},
    "CG" => {"République du Congo", ["+242"], :right},
    "CH" => {"Schweiz", ["+41"], :right},
    "CI" => {"Côte d'Ivoire", ["+225"], :right},
    "CK" => {"Cook Islands", ["+682"], :left},
    "CL" => {"Chile", ["+56"], :right},
    "CM" => {"Cameroon", ["+237"], :right},
    "CN" => {"中国", ["+86"], :right},
    "CO" => {"Colombia", ["+57"], :right},
    "CR" => {"Costa Rica", ["+506"], :right},
    "CU" => {"Cuba", ["+53"], :right},
    "CV" => {"Cabo Verde", ["+238"], :right},
    "CW" => {"Curaçao", ["+599"], :right},
    "CX" => {"Christmas Island", ["+61"], :left},
    "CY" => {"Κύπρος", ["+357"], :left},
    "CZ" => {"Česko", ["+420"], :right},
    "DE" => {"Deutschland", ["+49"], :right},
    "DJ" => {"Djibouti", ["+253"], :right},
    "DK" => {"Danmark", ["+45"], :right},
    "DM" => {"Dominica", ["+1 767"], :left},
    "DO" => {"República Dominicana", ["+1 809", "+1 829", "+1 849"], :right},
    "DZ" => {"الجزائر", ["+213"], :right},
    "EC" => {"Ecuador", ["+593"], :right},
    "EE" => {"Eesti", ["+372"], :right},
    "EG" => {"مصر", ["+20"], :right},
    "EH" => {"الصحراء الغربية", ["+212"], :right},
    "ER" => {"ኤርትራ", ["+291"], :right},
    "ES" => {"España", ["+34"], :right},
    "ET" => {"ኢትዮጵያ", ["+251"], :right},
    "FI" => {"Suomi", ["+358"], :right},
    "FJ" => {"Fiji", ["+679"], :left},
    "FK" => {"Falkland Islands", ["+500"], :left},
    "FM" => {"Micronesia", ["+691"], :right},
    "FO" => {"Føroyar", ["+298"], :right},
    "FR" => {"France", ["+33"], :right},
    "GA" => {"Gabon", ["+241"], :right},
    "GB" => {"United Kingdom", ["+44"], :left},
    "GD" => {"Grenada", ["+1 473"], :left},
    "GE" => {"საქართველო", ["+995"], :right},
    "GF" => {"Guyane française", ["+594"], :right},
    "GG" => {"Guernsey", ["+44"], :left},
    "GH" => {"Ghana", ["+233"], :right},
    "GI" => {"Gibraltar", ["+350"], :right},
    "GL" => {"Kalaallit Nunaat", ["+299"], :right},
    "GM" => {"Gambia", ["+220"], :right},
    "GN" => {"Guinée", ["+224"], :right},
    "GP" => {"Guadeloupe", ["+590"], :right},
    "GQ" => {"Guinea Ecuatorial", ["+240"], :right},
    "GR" => {"Ελλάδα", ["+30"], :right},
    "GS" => {"South Georgia and the South Sandwich Islands", ["+500"], nil},
    "GT" => {"Guatemala", ["+502"], :right},
    "GU" => {"Guam", ["+1 671"], :right},
    "GW" => {"Guiné-Bissau", ["+245"], :right},
    "GY" => {"Guyana", ["+592"], :left},
    "HK" => {"香港", ["+852"], :left},
    "HN" => {"Honduras", ["+504"], :right},
    "HR" => {"Hrvatska", ["+385"], :right},
    "HT" => {"Haïti", ["+509"], :right},
    "HU" => {"Magyarország", ["+36"], :right},
    "ID" => {"Indonesia", ["+62"], :left},
    "IE" => {"Éire", ["+353"], :left},
    "IL" => {"יִשְׂרָאֵל", ["+972"], :right},
    "IM" => {"Isle of Man", ["+44"], :left},
    "IN" => {"भारत", ["+91"], :left},
    "IO" => {"British Indian Ocean Territory", ["+246"], :right},
    "IQ" => {"العراق", ["+964"], :right},
    "IR" => {"ایران", ["+98"], :right},
    "IS" => {"Ísland", ["+354"], :right},
    "IT" => {"Italia", ["+39"], :right},
    "JE" => {"Jersey", ["+44"], :left},
    "JM" => {"Jamaica", ["+1 658", "+1 876"], :left},
    "JO" => {"الأردن", ["+962"], :right},
    "JP" => {"日本", ["+81"], :left},
    "KE" => {"Kenya", ["+254"], :left},
    "KG" => {"Кыргызстан", ["+996"], :right},
    "KH" => {"កម្ពុជា", ["+855"], :right},
    "KI" => {"Kiribati", ["+686"], :left},
    "KM" => {"Komori", ["+269"], :right},
    "KN" => {"Saint Kitts and Nevis", ["+1 869"], :left},
    "KP" => {"조선", ["+850"], :right},
    "KR" => {"대한민국", ["+82"], :right},
    "KW" => {"الكويت", ["+965"], :right},
    "KY" => {"Cayman Islands", ["+1 345"], :left},
    "KZ" => {"Қазақстан", ["+7"], :right},
    "LA" => {"ລາວ", ["+856"], :right},
    "LB" => {"لبنان", ["+961"], :right},
    "LC" => {"Saint Lucia", ["+1 758"], :left},
    "LI" => {"Liechtenstein", ["+423"], :right},
    "LK" => {"ශ්‍රී ලංකාව", ["+94"], :left},
    "LR" => {"Liberia", ["+231"], :right},
    "LS" => {"Lesotho", ["+266"], :left},
    "LT" => {"Lietuva", ["+370"], :right},
    "LU" => {"Lëtzebuerg", ["+352"], :right},
    "LV" => {"Latvija", ["+371"], :right},
    "LY" => {"ليبيا", ["+218"], :right},
    "MA" => {"المغرب", ["+212"], :right},
    "MC" => {"Monaco", ["+377"], :right},
    "MD" => {"Moldova", ["+373"], :right},
    "ME" => {"Црна Гора", ["+382"], :right},
    "MF" => {"Saint-Martin", ["+590"], :right},
    "MG" => {"Madagasikara", ["+261"], :right},
    "MH" => {"M̧ajeļ", ["+692"], :right},
    "MK" => {"Северна Македонија", ["+389"], :right},
    "ML" => {"Mali", ["+223"], :right},
    "MM" => {"မြန်မာ", ["+95"], :right},
    "MN" => {"Монгол Улс", ["+976"], :right},
    "MO" => {"澳門", ["+853"], :left},
    "MP" => {"Northern Mariana Islands", ["+1 670"], :right},
    "MQ" => {"Martinique", ["+596"], :right},
    "MR" => {"موريتانيا", ["+222"], :right},
    "MS" => {"Montserrat", ["+1 664"], :left},
    "MT" => {"Malta", ["+356"], :left},
    "MU" => {"Maurice", ["+230"], :left},
    "MV" => {"ދިވެހިރާއްޖެ", ["+960"], :left},
    "MW" => {"Malawi", ["+265"], :left},
    "MX" => {"México", ["+52"], :right},
    "MY" => {"Malaysia", ["+60"], :left},
    "MZ" => {"Moçambique", ["+258"], :left},
    "NA" => {"Namibia", ["+264"], :left},
    "NC" => {"Nouvelle-Calédonie", ["+687"], :right},
    "NE" => {"Niger", ["+227"], :right},
    "NF" => {"Norfolk Island", ["+672"], :left},
    "NG" => {"Nigeria", ["+234"], :right},
    "NI" => {"Nicaragua", ["+505"], :right},
    "NL" => {"Nederland", ["+31"], :right},
    "NO" => {"Norge", ["+47"], :right},
    "NP" => {"नेपाल", ["+977"], :left},
    "NR" => {"Nauru", ["+674"], :left},
    "NU" => {"Niuē", ["+683"], :left},
    "NZ" => {"Aotearoa", ["+64"], :left},
    "OM" => {"عمان", ["+968"], :right},
    "PA" => {"Panamá", ["+507"], :right},
    "PE" => {"Perú", ["+51"], :right},
    "PF" => {"Polynésie française", ["+689"], :right},
    "PG" => {"Papua Niugini", ["+675"], :left},
    "PH" => {"Pilipinas", ["+63"], :right},
    "PK" => {"پاکستان", ["+92"], :left},
    "PL" => {"Polska", ["+48"], :right},
    "PM" => {"Saint-Pierre-et-Miquelon", ["+508"], :right},
    "PN" => {"Pitcairn Islands", ["+64"], :left},
    "PR" => {"Puerto Rico", ["+1 787", "+1 939"], :right},
    "PS" => {"فلسطين", ["+970"], :right},
    "PT" => {"Portugal", ["+351"], :right},
    "PW" => {"Palau", ["+680"], :right},
    "PY" => {"Paraguay", ["+595"], :right},
    "QA" => {"قطر", ["+974"], :right},
    "RE" => {"La Réunion", ["+262"], :right},
    "RO" => {"România", ["+40"], :right},
    "RS" => {"Србија", ["+381"], :right},
    "RU" => {"Россия", ["+7"], :right},
    "RW" => {"Rwanda", ["+250"], :right},
    "SA" => {"المملكة العربية السعودية", ["+966"], :right},
    "SB" => {"Solomon Islands", ["+677"], :left},
    "SC" => {"Seychelles", ["+248"], :left},
    "SD" => {"السودان", ["+249"], :right},
    "SE" => {"Sverige", ["+46"], :right},
    "SG" => {"Singapore", ["+65"], :left},
    "SH" => {"Saint Helena", ["+290", "+247"], :left},
    "SI" => {"Slovenija", ["+386"], :right},
    "SJ" => {"Svalbard og Jan Mayen", ["+47"], :right},
    "SK" => {"Slovensko", ["+421"], :right},
    "SL" => {"Sierra Leone", ["+232"], :right},
    "SM" => {"San Marino", ["+378"], :right},
    "SN" => {"Sénégal", ["+221"], :right},
    "SO" => {"Soomaaliya", ["+252"], :right},
    "SR" => {"Suriname", ["+597"], :left},
    "SS" => {"South Sudan", ["+211"], :right},
    "ST" => {"São Tomé e Príncipe", ["+239"], :right},
    "SV" => {"El Salvador", ["+503"], :right},
    "SX" => {"Sint Maarten", ["+1 721"], :right},
    "SY" => {"سوريا", ["+963"], :right},
    "SZ" => {"Eswatini", ["+268"], :left},
    "TC" => {"Turks and Caicos Islands", ["+1 649"], :left},
    "TD" => {"Tchad", ["+235"], :right},
    "TF" => {"Terres australes et antarctiques françaises", ["+262"], nil},
    "TG" => {"Togo", ["+228"], :right},
    "TH" => {"ประเทศไทย", ["+66"], :left},
    "TJ" => {"Тоҷикистон", ["+992"], :right},
    "TK" => {"Tokelau", ["+690"], :left},
    "TL" => {"Timor-Leste", ["+670"], :left},
    "TM" => {"Türkmenistan", ["+993"], :right},
    "TN" => {"تونس", ["+216"], :right},
    "TO" => {"Tonga", ["+676"], :left},
    "TR" => {"Türkiye", ["+90"], :right},
    "TT" => {"Trinidad and Tobago", ["+1 868"], :left},
    "TV" => {"Tuvalu", ["+688"], :left},
    "TW" => {"臺灣", ["+886"], :right},
    "TZ" => {"Tanzania", ["+255"], :left},
    "UA" => {"Україна", ["+380"], :right},
    "UG" => {"Uganda", ["+256"], :left},
    "US" => {"United States", ["+1"], :right},
    "UY" => {"Uruguay", ["+598"], :right},
    "UZ" => {"Oʻzbekiston", ["+998"], :right},
    "VA" => {"Città del Vaticano", ["+39"], :right},
    "VC" => {"Saint Vincent and the Grenadines", ["+1 784"], :left},
    "VE" => {"Venezuela", ["+58"], :right},
    "VG" => {"British Virgin Islands", ["+1 284"], :left},
    "VI" => {"United States Virgin Islands", ["+1 340"], :left},
    "VN" => {"Việt Nam", ["+84"], :right},
    "VU" => {"Vanuatu", ["+678"], :right},
    "WF" => {"Wallis et Futuna", ["+681"], :right},
    "WS" => {"Samoa", ["+685"], :left},
    "XK" => {"Kosova", ["+383"], :right},
    "YE" => {"اليَمَن", ["+967"], :right},
    "YT" => {"Mayotte", ["+262"], :right},
    "ZA" => {"South Africa", ["+27"], :left},
    "ZM" => {"Zambia", ["+260"], :left},
    "ZW" => {"Zimbabwe", ["+263"], :left}
  }

  # CLDR's status flags describe language use for localization. These entries
  # account for changes in status and countrywide languages tagged as regional.
  # BF, ER, IQ, MG, ML and NE follow the UK PCGN toponymic factfiles.
  @official_languages %{
    "BF" => ~w(mos dyu ff bib),
    "CH" => ~w(de fr it rm),
    "CW" => ~w(nl pap en),
    "DZ" => ~w(ar ber),
    "ER" => [],
    "IL" => ~w(he),
    "IQ" => ~w(ar ku),
    "KM" => ~w(swb fr ar),
    "ME" => ~w(cnr),
    "MG" => ~w(mg fr),
    "ML" => ~w(bm bbo boz dogon ff mey kao man myk senufo songhay snk tmh),
    "NE" => ~w(ha),
    "NG" => ~w(en),
    # New Zealand English Language Act 2026, Māori Language Act and NZSL Act
    "NZ" => ~w(en mi nzs),
    "PR" => ~w(es en),
    "RW" => ~w(rw en fr sw),
    "TN" => ~w(ar),
    # Executive Order 14224
    "US" => ~w(en),
    # South African Constitution, section 6, including the Eighteenth Amendment
    "ZA" => ~w(af en nr nso st tn ss ve ts xh zu sfs)
  }

  @type t :: %{
          local_name: String.t() | nil,
          official_languages: [String.t()],
          calling_codes: [String.t()],
          domain: String.t() | nil,
          driving_side: :left | :right | nil,
          utc_offsets: [integer()]
        }

  @spec for_country(String.t(), DateTime.t()) :: t()
  def for_country(iso, instant) do
    {name, codes, side} = Map.get(@profiles, iso, {nil, [], nil})

    %{
      local_name: name,
      official_languages:
        Map.get_lazy(@official_languages, iso, fn -> official_languages(iso) end),
      calling_codes: codes,
      domain: domain(iso),
      driving_side: side,
      utc_offsets: utc_offsets(iso, instant)
    }
  end

  defp official_languages(iso) do
    case Localize.Territory.info(iso) do
      {:ok, %{language_population: population}} when is_map(population) ->
        for {tag, %{official_status: "official"}} <- population, uniq: true do
          tag |> String.split("-", parts: 2) |> hd()
        end
        |> Enum.sort()

      _ ->
        []
    end
  end

  defp domain("GB"), do: ".uk"
  # Skip codes with no delegated domain in the IANA root zone.
  defp domain(iso) when iso in ~w(BL BQ EH MF XK), do: nil
  defp domain(iso) when is_map_key(@profiles, iso), do: "." <> String.downcase(iso)
  defp domain(_), do: nil

  @doc "Current offset in minutes, using a shared country offset until GeoNames supplies the city zone."
  @spec city_offset(String.t() | nil, String.t(), DateTime.t()) :: integer() | nil
  def city_offset(zone, iso, instant) do
    zone_offset(zone, instant) || single_offset(utc_offsets(iso, instant))
  end

  defp single_offset([offset]), do: offset
  defp single_offset(_), do: nil

  defp zone_offset(zone, instant) when is_binary(zone) and zone != "" do
    case DateTime.shift_zone(instant, zone, Tz.TimeZoneDatabase) do
      {:ok, local} -> current_offset(zone, instant, div(local.utc_offset + local.std_offset, 60))
      {:error, _} -> nil
    end
  end

  defp zone_offset(_zone, _instant), do: nil

  # Retire these two corrections when tz ships IANA 2026f or newer.
  defp current_offset(zone, instant, offset) when zone in ~w(America/Havana Cuba) do
    if Tz.iana_version() in ~w(2026d 2026e) and
         DateTime.compare(instant, ~U[2026-11-01 05:00:00Z]) != :lt and
         DateTime.compare(instant, ~U[2027-03-14 05:00:00Z]) == :lt,
       do: -240,
       else: offset
  end

  defp current_offset(zone, instant, offset)
       when zone in ~w(America/Winnipeg America/Rainy_River Canada/Central) do
    if Tz.iana_version() == "2026d" and DateTime.compare(instant, ~U[2026-11-01 07:00:00Z]) != :lt,
      do: -300,
      else: offset
  end

  defp current_offset(_zone, _instant, offset), do: offset

  defp utc_offsets(iso, instant) do
    zone_names(iso)
    |> Enum.map(&zone_offset(&1, instant))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  # Kosovo shares Central European time and has no separate CLDR zone.
  defp zone_names("XK"), do: ["Europe/Belgrade"]
  defp zone_names("CN"), do: ["Asia/Shanghai"]

  defp zone_names(iso) do
    with {:ok, territory} <- Localize.validate_territory(iso),
         {:ok, zones} <- Timezone.timezones_for_territory(territory) do
      for %{aliases: [name | _]} <- zones, do: name
    else
      _ -> []
    end
  end
end

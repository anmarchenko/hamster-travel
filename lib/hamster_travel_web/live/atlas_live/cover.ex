defmodule HamsterTravelWeb.AtlasLive.Cover do
  @moduledoc "Illustrations and binding colors for the world atlas."

  # Sky, title ink and cloth binding for the matching ISO-named illustrations.
  @palettes [
    {~w(GR), {"#98dcf1", "#123f77", "#1e4c78"}},
    {~w(IS), {"#122f49", "#fff6cf", "#12504f"}},
    {~w(IT), {"#f9cb83", "#7a2c20", "#883d2a"}},
    {~w(JP), {"#ffead2", "#182d49", "#8b2437"}},
    {~w(KE), {"#f5ab4d", "#4b211c", "#73401f"}},
    {~w(MA), {"#ee9376", "#541e34", "#612d48"}},
    {~w(PE), {"#254d6a", "#f7dda4", "#2e455e"}},
    {~w(VN), {"#a7d7c2", "#163c39", "#235440"}},
    {~w(BG BL ER FR ID MO MW NL PR TK UY ZA), {"#f9b9ac", "#562547", "#6c385a"}},
    {~w(AR BQ BV CH DJ GB GE GG GS KW MP NP PA SJ TF), {"#acd9eb", "#173457", "#284468"}},
    {~w(AO DE IQ NA SM YE), {"#ffcc77", "#522638", "#7c3540"}},
    {~w(AE GQ HT LV RE RO RU SB), {"#27395f", "#fff0cd", "#283965"}},
    {~w(CN CO ES GW GY LK MD SZ), {"#f7da8d", "#303a39", "#306154"}},
    {~w(DZ GU HU NE OM PT XK), {"#f9cdad", "#552637", "#74384a"}},
    {~w(AD BI BY CA CM KG KN NZ PK SI ST UG), {"#acd8ce", "#163638", "#215459"}},
    {~w(AL BB CU CW GH GI IR MC NU SC SO TC TL TN), {"#8adbf2", "#12376c", "#174779"}},
    {~w(AT HM LS SK TJ), {"#d1d1ef", "#342950", "#433d6e"}},
    {~w(AQ AX BW EE GL KP MY NO SH TM), {"#123b5a", "#fff4ca", "#183854"}},
    {~w(BA BN CC CR DM FI GA GF IM ME NF NG TW), {"#104950", "#fff0c4", "#164854"}},
    {~w(BE BM BO LU MU PS TR WF), {"#e8bdcd", "#44294e", "#563861"}},
    {~w(AI AM BH CI CL CY FJ HR LC MG MK NI SV TD TH TZ US), {"#ffc793", "#3c2942", "#563657"}},
    {~w(AZ CZ EH MS QA SE TO VI), {"#424479", "#ffecc2", "#37396e"}},
    {~w(AU DK EC LR MH MN PM SX UA ZM), {"#91c9df", "#112e51", "#245273"}},
    {~w(AS AW BJ BR BS FK FO GN IN LB LI MF NC PH PW RS SL VE),
     {"#bfe5cd", "#113b49", "#226477"}},
    {~w(BD CF CX GP IE PG PY RW TG VC WS), {"#dbe3a0", "#183d3b", "#17625a"}},
    {~w(BF EG GM JE KH KI KZ MR MX SN ZW), {"#f5b04a", "#462034", "#6c2934"}},
    {~w(AF BT GT JO LT LY SA SS TT VU), {"#f4a278", "#512331", "#792d3c"}},
    {~w(DO ET IL ML MT NR SD SY VA VG), {"#f6d79d", "#452736", "#665033"}},
    {~w(KR PL), {"#f6abc3", "#592040", "#522e56"}},
    {~w(CD HK MM), {"#63395d", "#ffeec5", "#552856"}},
    {~w(CG FM HN JM KM LA MQ PN SG SR YT), {"#157073", "#fff6cb", "#134653"}},
    {~w(AG BZ CK CV GD IO KY MV MZ PF TV UM UZ), {"#99e1dd", "#123854", "#196175"}}
  ]
  @colors for {countries, colors} <- @palettes, iso <- countries, into: %{}, do: {iso, colors}

  def scene(iso) when is_map_key(@colors, iso), do: String.downcase(iso)
  def scene(_iso), do: "islands"

  def style(%{country: %{iso: iso}}) do
    {sky, ink, cloth} = Map.get(@colors, iso, {"#8fdade", "#113d4f", "#146366"})
    "--sky: #{sky}; --ink: #{ink}; --cloth: #{cloth};"
  end

  def title_size(title) do
    longest = title |> String.split() |> Enum.map(&String.length/1) |> Enum.max()
    length = String.length(title)

    cond do
      length > 25 or longest > 15 -> "atlas-title-small"
      length > 15 or longest > 11 -> "atlas-title-medium"
      length > 9 -> "atlas-title-large"
      true -> nil
    end
  end
end

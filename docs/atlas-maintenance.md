# World Atlas maintenance

The weekly atlas job checks facts maintained in source. The separate Sunday 04:00
Berlin GeoNames service updates the database, including population, area,
currency and continent. World and continent ranks use the full atlas at runtime.
GDP ranks use the annual snapshot, with amounts compared in cents.
Keep the original statistics migration and GeoNames test fixtures intact.

## Run the comparison

Use a fresh checkout of `origin/master` and the project's installed Elixir toolchain.
From the repository root, run

```bash
mix deps.get
review_dir="$(mktemp -d)"
MIX_ENV=test mix run --no-start scripts/check-atlas.exs "$review_dir/atlas.jsonl"
cat "$review_dir/atlas.jsonl"
```

For later runs, pass the previous successful full report as the final argument.
Keep the previous file and both new reports with the automation notes outside Git.

```bash
MIX_ENV=test mix run --no-start scripts/check-atlas.exs "$review_dir/atlas.jsonl" --previous "$previous_full_report"
```

Use a new report path each time. The script accepts the original five-column
report for the first comparison. When running local helpers by absolute path in
an older worktree, keep the scripts and decisions file together. A checkout
predating GDP prints a coverage notice. Partial sources, country coverage changes
or missing profiles fail the audit. Investigate failures before publishing.
Use only completed runs as history.

## Soul

Apply these rules to new and existing country stories in `priv/atlas/soul.json`.

- **Opening spread** — Write an essay across both pages, with no illustration. Find a thread through
  the country’s history, culture or landscape. Show how it shapes life today and what a visitor might
  experience. A specific scene can make the story memorable. Avoid instructions, itineraries, seasonal
  recommendations and generalisations about national character.
- **Selection** — Weigh cultural and natural significance across art, daily life, history, sport,
  food and nature. Choose as many symbols as the evidence warrants. Landmarks belong in Discovery.
- **Sport** — Show why the game matters to people in this country. Describe how communities play,
  follow and adapt it. Leave out championship recaps, individual victories and trophy anecdotes.
- **Food and drink** — Look at regional cooking and everyday meals alongside famous dishes.
  Explain the local ingredient, history, craft or social custom that makes a dish revealing.
  Keep the range of subjects broad, including technology, sport, the arts and nature.
- **Symbol text** — Explain what the symbol is, why it matters and what it reveals about this country.
  Let a concrete detail carry the point. For the Shinkansen, the change in travel time between Tokyo
  and Osaka explains how high-speed rail reshaped daily life. Seat advice belongs in practical guidance.
- **Sources and language** — Check the story and each symbol against reliable online sources such as
  museums, local cultural institutions, primary accounts and conservation organisations. Record essay
  references in `sources` and link each entry to a source that supports its central claim. Omit uncertain
  details. Write natural English and Russian with the same facts and emphasis.
- **Review** — Read both versions aloud or as continuous prose. Check that the reader could explain
  why the symbol belongs in this country’s book. Review both languages on desktop and phone, including
  the last spread when it has a single symbol.

## Essentials

When the checkout includes `priv/atlas/essentials.json`, run this second check
each week and keep its output in the same review directory.

```bash
python3 scripts/check-essentials.py > "$review_dir/essentials.jsonl"
```

The script compares published records, without changing them. Exit 1 with rows
means review the differences. A download or decoding error means the check is
incomplete. Keep the last reviewed facts and report the gap. A clean comparison
still requires the visa review below. For an offline replay, use `--from-dir`
with files named as in the script's SOURCES table. The weekly check needs fresh
downloads. Track new coverage in the ten-country rotation.

### Weekly travel advisories

Use the [Canadian directory](https://data.international.gc.ca/travel-voyage/index-alpha-eng.json)
for destination identifiers only. Verify changes in coverage, joint destinations
and territorial boundaries against the [official risk table](https://travel.gc.ca/travelling/advisories).
Stage a fresh candidate in the review directory every Sunday.

```bash
python3 -m unittest discover -s test/scripts
python3 scripts/update_advisories.py "$review_dir/advisories.json"
git diff --no-index priv/atlas/advisories.json "$review_dir/advisories.json"
```

A diff exits with status 1 when the candidate changed. Confirm every change to
risk level or regional coverage on the corresponding destination page under
**Risk level**, including any lifted warning. Spot-check an ordinary destination,
a regional warning and an avoid-travel entry. The source update date belongs to
each destination. The UTC check date records when the complete table was fetched.
After review, copy the candidate over `priv/atlas/advisories.json` and include
the new check date in the weekly release even if every risk level stayed the same.

On download failure, missing destinations, changed labels or date discrepancies,
retry and investigate before publishing. Retain the previous file and report
any unresolved failure. The book displays a source link alone for unmapped
destinations and checks more than seven days old. Only a verified normal level
without a regional warning qualifies for the Safe label.

### Weekly entry requirements

Review the two ordinary passports in `priv/atlas/visas.json` independently.
Check the German Foreign Office directory and entry guidance with

```bash
python3 scripts/check-visas.py "$review_dir/visas.json"
```

Append `--previous "$previous_visa_report"` after the first complete run.
The helper checks the destination IDs and compares the text of the entry and
current notices sections against the last report. Read every flagged page,
including pages with missing sections. A changed rule, a new ID or an edit
to the source needs human review. Keep the report outside the repository.
An interrupted run creates no new baseline. A blocked request requires
manual verification before renewing any affected guidance.

- For Germany, review the [Foreign Office](https://www.auswaertiges-amt.de/de/reiseundsicherheit/reise-und-sicherheitshinweise)
  under Einreise und Zoll. Each `office` value is the official numeric page ID.
  Check [EU free movement](https://europa.eu/youreurope/citizens/travel/entry-exit/eu-citizen/index_en.htm)
  separately. Check the [US Visa Waiver Program](https://travel.state.gov/content/travel/en/us-visas/tourism-visit/visa-waiver-program.html)
  and local electronic authorizations, including travel by air and transit.
- For Russia, open the [Russian consular department table](https://www.kdmid.ru/info-for-traveling-abroad/reference-information-for-traveling-abroad/list-of-countries-with-simplified-entry/)
  every week and read the **Общегражданский паспорт** column, merged cells
  and footnotes. Check the publication date and direction of travel. Use the
  browser if a direct download is blocked. Confirm exceptions against the
  receiving authority. For example, [Türkiye](https://www.mfa.gov.tr/visa-information-for-foreigners.en.mfa)
  gives a 60-day individual limit for Russian tourists. Check restrictions in
  [Poland](https://www.gov.pl/web/diplomacy/deputy-minister-marcin-bosacki-at-fac-meeting-in-Luxembourg),
  [Finland](https://um.fi/current-affairs/-/asset_publisher/gc654PySnjTX/content/id/132113146),
  [Norway](https://www.regjeringen.no/en/whats-new/restricting-the-possibilities-of-entry-for-russian-citizens/id3040398/),
  the Baltic states and Czechia, including residence permit exceptions.
- For both, check [Japan MOFA exemptions and footnotes](https://www.mofa.go.jp/j_info/visit/visa/short/novisa.html),
  [Japan MOFA for Russian citizens](https://www.mofa.go.jp/j_info/visit/visa/short/russia.html),
  [Schengen membership](https://home-affairs.ec.europa.eu/policies/schengen/schengen-area_en)
  and [the Commission's visa policy](https://home-affairs.ec.europa.eu/policies/schengen/schengen-visas/eu-visa-policy_en).
  Check suspensions, registration, biometric conditions, single stays and
  cumulative limits for short tourist visits. Keep unresolved rules absent.
  Only advance the passport's UTC date in `@reviewed` in
  `lib/hamster_travel/geo/tourist_visas.ex` after confirming all its retained
  rules. Update both translations and source links with changed conditions.
  The guide falls back to the source after seven days.
- Check emergency numbers against [EU 112](https://digital-strategy.ec.europa.eu/en/policies/112),
  [UK 999 and 112](https://www.gov.uk/guidance/999-and-112-the-uks-national-emergency-numbers)
  and the destination's Getting help page in [FCDO advice](https://www.gov.uk/foreign-travel-advice).
  Cross-check new numbers with local authorities. Preserve separate fire, ambulance
  and police services, geographic limits and leading zeros.

### Source changes and country rotation

- Climate uses [WMO 1991–2020 normals via NOAA NCEI](https://www.ncei.noaa.gov/products/wmo-climate-normals),
  accession 0253808, version 6.6. Check a new archive version before changing
  VERSION. Match country, station name and station ID in both min24 TAVG and
  PRCP files. Check coordinates, place and all twelve months. Use Celsius and
  millimetres of total precipitation, including snow water equivalent. A null
  place uses the localized first capital. Keep the station's name for other
  locations. These observations describe the chart's station only.
- For each country in the weekly rotation, review the links in
  `priv/atlas/seasons.json`. Look for additional guidance in the national
  tourism board's travel planner or an official regional or city guide.
  [Japan](https://www.japan.travel/en/gc/tips/) covers spring and autumn
  across the country. [Austria](https://www.austria.info/en-us/inspiration/holidays-in-the-mountains/)
  gives separate mountain seasons for walking and skiing. Preserve the
  activity and geographical scope in English and Russian. Cite the page
  giving the months, and record the ISO codes and review dates in the weekly
  report. Use inclusive month pairs, including year-end ranges such as
  `[12,3]` for December through March. Use localized `dates` for partial
  months. Omit unsupported periods. Keep the chart independent of the guide.
- Power entries store the [WorldStandards row name](https://www.worldstandards.eu/electricity/plug-voltage-by-country/),
  common plug types, nominal household voltage and frequency. Check the
  [country comparison table](https://en.wikipedia.org/wiki/Mains_electricity_by_country)
  for discrepancies and resolve them with the local utility or standards body.
  Check regional exceptions, multiple frequencies and supplies. Withhold
  conflicting data. Preserve any qualifiers when reviewing changed rows.
- Review traveler-reported daily averages at least monthly for
  [Japan](https://www.budgetyourtrip.com/japan), [Austria](https://www.budgetyourtrip.com/austria)
  and [Poland](https://www.budgetyourtrip.com/poland). Compare the same expense
  categories per person in local currency, check sample size and flag anomalies.
  Advance `@budget_reviewed` only after all published amounts are verified.
  Estimates expire after 90 days. Check tipping separately with
  [JNTO](https://www.japan.travel/en/gastronomy-tourism/faq/),
  [Vienna Tourist Board](https://www.wien.info/en/travel-info/tourist-info/money-needs-352200)
  and [Poland Travel](https://herway.poland.travel/travel-tips-for-poland/).
  Keep city guidance local and update both languages.

## Review the findings

Each row contains ISO code, field, atlas value, comparison value, source, status
and reason. A global check uses `*`. Treat each country and fact as one question
when several sources flag it, including `capital` and `capitals`.

| Report | Contents |
| --- | --- |
| `atlas.jsonl` | New and changed comparisons, unresolved questions, and previous noncosmetic differences that cleared. |
| `atlas.jsonl.all.jsonl` | Every current comparison, including exact known exceptions and cosmetic differences. Use this file for the next run. |
| `atlas.jsonl.gdp.json` | Candidate GDP snapshot when the series changes. |

Review new and changed items first. Recheck unresolved items against primary
sources. A cleared row shows the **old** values. Check which side moved before
retiring a decision. A source may have caught up, or the atlas may have lost a
deliberate correction. Summarize material changes and questions needing a
decision. Keep routine confirmations in the full report.

The initial triage in `scripts/atlas-decisions.jsonl` was recorded on 2026-12-30.
Each decision matches all five original fields exactly. The 19 language entries
record explicit application overrides. Continue reviewing their legal basis
during the country rotation. Record a specific reason and an authority URL for
new confirmed exceptions. Use `unresolved` for questions awaiting evidence.
Review changes to the decisions file alongside the relevant facts. Keep the
original atlas strings intact when comparing spelling, punctuation and accents.

### Decisions from 30 December 2026

Keep the role labels in `AtlasLive` and the order in `Capitals` aligned for Sri
Lanka and Palestine. Use the main city for Western Sahara and the administrative
station for South Georgia. Omit a fixed capital for Tokelau and the Caribbean
Netherlands. The exact comparisons and evidence are in `scripts/atlas-decisions.jsonl`.

Pitcairn follows the left-driving rule in
[local regulation 17](https://faolex.fao.org/docs/pdf/pit75221.pdf#page=45),
also recorded by [World Standards](https://www.worldstandards.eu/cars/list-of-left-driving-countries/).
Omit driving advice for South Georgia and
the French Southern Territories given their restricted road access.

The installed tz release bundles 2026d. The atlas corrects Winnipeg from
[2026e](https://www.iana.org/time-zones/releases/2026e) and Havana from
[2026f](https://www.iana.org/time-zones/releases/2026f). The audit checks both
winter offsets while the older versions are in use. When the dependency job
installs 2026f or later, remove the temporary corrections, audit probes and
old version decision together. Keep the winter regression test.

Each week verify the next ten populated ISO codes in alphabetical order against
primary sources, including where sources agree. Record the last code and wrap at ZW.

## GDP per capita

The same command uses `scripts/atlas_gdp.exs` and curl to check nominal GDP per
person at current US dollar prices. Use the latest complete year in the
[UN per capita GDP workbook](https://unstats.un.org/unsd/snaama/downloads).
Fill gaps for that year from the [World Bank indicator NY.GDP.PCAP.CD](https://data.worldbank.org/indicator/NY.GDP.PCAP.CD)
and then [IMF WEO NGDPDPC](https://www.imf.org/external/datamapper/NGDPDPC@WEO).
Exclude regional aggregates, PPP figures, other years and whole-country substitutes for territories.

A revision produces `gdp_usd_cents` rows. A new reporting year produces one
`gdp_year` row. Both write a candidate beside the report. Inspect it with

```bash
git diff --no-index priv/atlas/gdp_per_capita_usd_cents.json "$review_dir/atlas.jsonl.gdp.json"
```

Check the year, source changes, large movements and any change in coverage.
Confirm territory mappings, including Kosovo (UN 412), and use national figures
for Tanzania. Keep the existing snapshot if the release is incomplete.
After verification replace the snapshot with the candidate, review the GDP
expectations in the Geo and AtlasLive tests, and rerun checks. Store cents
for ranking and round to whole dollars in the guide.

## Where to verify a change

| Field | Check and decision |
| --- | --- |
| Capitals in both languages | Compare [GeoNames countryInfo](https://download.geonames.org/export/dump/countryInfo.txt) and [REST Countries](https://github.com/restcountries/restcountries/blob/master/src/main/resources/countriesV3.1.json). Check government notices for actual relocation dates and the roles of multiple capitals. For Russian spelling match the city's GeoNames ID to the preferred current `ru` entry in [alternate names](https://download.geonames.org/export/dump/alternatenames/) for that ISO code. Cross-check [UNGEGN](https://unstats.un.org/unsd/geoinfo/geonames/). Update `lib/hamster_travel/geo/capitals.ex` in English and Russian together. |
| Local names | Compare [Annexare](https://github.com/annexare/Countries) with UNGEGN and the country's own government or statistical office. Preserve local scripts, short names and diacritics. |
| Calling prefixes | Compare Annexare with [ITU numbering plans](https://www.itu.int/en/ITU-T/inr/Pages/default.aspx), the national regulator and [NANPA in-service reports](https://www.nanpa.com/reports/npa-reports) for +1. Check overlays and shared calling codes. Keep all active prefixes and the existing display spacing. |
| Traffic side | Compare REST Countries and [World Standards](https://www.worldstandards.eu/cars/list-of-left-driving-countries/). Confirm with the road authority. Preserve missing values for territories without a meaningful road convention. |
| Domains | Check [IANA's delegated TLD list](https://data.iana.org/TLD/tlds-alpha-by-domain.txt) and [root zone records](https://www.iana.org/domains/root/db). Check .uk for GB and verify any exceptions before editing. |
| Time zones | Compare the installed tz database version with [IANA](https://www.iana.org/time-zones). Review the latest release notes, country zone mapping and local notices, including winter and summer dates. Keep offsets computed dynamically. Flag dependency updates for the dependency job. |
| Official languages | Use [CLDR territoryInfo](https://github.com/unicode-org/cldr-json/blob/main/cldr-json/cldr-core/supplemental/territoryInfo.json) as a signal. Check current constitutions, language laws, government gazettes and [PCGN country material](https://www.gov.uk/government/publications/country-names). CLDR's [definitions](https://cldr.unicode.org/index/cldr-spec/definitions) differ from legal status. Confirm nationwide official status, combine writing systems and keep every official language. Exclude regional-only, de facto and popularity-based entries. |

Profile data and exceptions live in `lib/hamster_travel/geo/country_profile.ex`.
If a language lacks a localized display name, check `language_name/1` in
`lib/hamster_travel_web/live/atlas_live/atlas_live.ex` and the English and Russian
gettext catalogs. Verify that France still lists French alone and Bosnia and
Herzegovina lists Bosnian, Croatian and Serbian exactly once each.

## Validate and publish

Treat external data as untrusted input. Verify the effective date with the relevant
authority and record its URL for each edit. Preserve disputed facts pending review.
Run the comparison again after edits. Include regression tests and inspect affected
guides on desktop and mobile in both languages as directed by AGENTS.md.

```bash
mix format
mix credo --strict
mix test
npm ci --prefix test/e2e
E2E_CHROMIUM=/usr/bin/chromium ./scripts/check
git diff --check
git status --short
```

Use the automation's publication instructions for verified changes. Skip publication
when no data changes are warranted. If a pushed revision awaits deployment, check
the prior run's notes and verify the revision on master before retrying through
`mix deploy.run`. Confirm the revision and health in the deployment service journal.

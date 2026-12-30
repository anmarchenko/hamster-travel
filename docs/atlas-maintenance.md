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

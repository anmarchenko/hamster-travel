# Photos, reviews and ratings for Hamster Travel

Research checked 27 December 2026. This is a proposal; the implemented change in this task exposes
bookmarked places through MCP. No review provider or new paid subscription has been enabled.

## Recommendation

Prototype **Google Places UI Kit Essentials** inside the existing Mapbox planner. It directly addresses
the need to see the Google photos, ratings and people reviews that currently require a second window.
Keep Geoapify and user-entered locations as the saved trip data. Load a Google-owned information
component for the selected place, with clear source attribution and our own planning actions alongside it.

Google expressly permits UI Kit alongside third-party maps. This is an important distinction in its
service terms: the ordinary Places API has separate map-use restrictions, including stricter rules
for EEA billing accounts. The UI Kit exception covers the practical Mapbox integration we need.
([Service terms §16](https://cloud.google.com/maps-platform/terms/maps-service-terms#16.-places-ui-kit),
[EEA integration guide](https://developers.google.com/maps/comms/eea/places))

Start with Essentials. It includes photos and reviews; Pro adds media/review filters and more action
configuration. Google exposes CSS colors, fonts and spacing to fit the surrounding interface.
([Components](https://developers.google.com/maps/documentation/javascript/places-ui-kit/overview),
[Details](https://developers.google.com/maps/documentation/javascript/places-ui-kit/place-details),
[Advanced details](https://developers.google.com/maps/documentation/javascript/places-ui-kit/advanced-place-details),
[Styling](https://developers.google.com/maps/documentation/javascript/places-ui-kit/custom-styling))

## Providers compared

| Source | Useful content | Fit for Hamster Travel | Main constraints |
| --- | --- | --- | --- |
| Google Places UI Kit | Photos, average rating, review count, people reviews, hours | Preferred initial option; works beside Mapbox and closely matches the user's existing research habit | Provider-rendered UI, attribution, online loading, Google billing and ID matching |
| Foursquare Places Premium | Photos, tips, 0–10 rating, photo/rating/tip counts | Alternative for a fully custom presentation | Paid Premium data; venue-specific coverage needs measurement; PAYG retention restrictions |
| Tripadvisor Terra Discover | Traveler ratings, reviews, photos, tourism-oriented details | Candidate for a later tourism-focused integration | Restrictive display, caching and AI terms; self-service content pool depends on package |
| Geoapify + Wikimedia Commons | Existing locations, wiki references and some images; licensed landmark photos | Useful photo fallback and historical/cultural context | Venue-level review/rating service would require another source; license metadata needed per image |
| Mapbox Places Details | Optional official-site photos, popularity/activity signals | Worth monitoring because our map already uses Mapbox | Current published response schema supplies popularity/quality signals; consumer review text/star-rating fields are absent |
| Yelp Places | Local business ratings, review excerpts and photos | Regional/business-category supplement | Excerpt and photo limits vary by plan; global trip coverage needs testing |

**Foursquare:** its documented `rating` is 0–10 and some venues have no rating. `stats` includes
rating, tip and photo counts. Its 1–5 `veracity_rating` measures data reliability; keep that separate
from visitor satisfaction. Photos, tips and rating fields require Premium requests.
([Response fields](https://docs.foursquare.com/fsq-developers-places/reference/response-fields),
[Photos](https://docs.foursquare.com/fsq-developers-places/reference/place-photos))

**Tripadvisor:** Terra is replacing the legacy Content API. Its self-service terms limit ordinary
caching to location IDs unless the contract adds permission. They also restrict modifications,
review selection, combinations and placement near third-party booking links. Consumer-facing AI
use requires a separate agreement; the narrow standard exception concerns internal noncommercial
testing. These constraints deserve particular attention in an agent-assisted trip planner with hotel links.
([Migration](https://docs.terra.tripadvisor.com/docs/faq),
[Caching](https://docs.terra.tripadvisor.com/docs/caching-policy),
[Master terms](https://docs.terra.tripadvisor.com/docs/api-master-terms))

**Geoapify/Wikimedia:** Geoapify can return Wikidata, Wikipedia, Commons and image references. For
landmarks, these can identify a suitable Commons image. Resolve its author, source file page and
license before display. An arbitrary image URL supplies no blanket reuse permission.
([Geoapify media fields](https://apidocs.geoapify.com/docs/place-details/),
[Commons API](https://commons.wikimedia.org/wiki/Commons:API),
[Wikimedia reuse](https://developer.wikimedia.org/use-content/content/))

**Mapbox:** Details is currently labelled Public Preview. Default photos come from official websites;
partner-contributed images require sales access. Its documented popularity score is a separate signal
from people reviews. The endpoint would address part of the photo gap.
([Details API](https://docs.mapbox.com/api/search/places/))

**Yelp:** the default Reviews endpoint returns up to three excerpts. Current plan documentation
advertises up to seven excerpts and up to twelve business photos depending on plan. Treat these as
licensed samples; keep the full-review source link available.
([Reviews](https://docs.developer.yelp.com/reference/v3_business_reviews),
[Plan attributes](https://docs.developer.yelp.com/page/start-your-free-trial))

## Costs and retention

Current published global list prices, USD, first paid volume band:

| Option | Allowance / pricing unit | First paid rate |
| --- | --- | --- |
| Google UI Kit Essentials | 10,000 monthly queries free | $1 / 1,000 queries |
| Google UI Kit Pro | 5,000 monthly queries free | $5 / 1,000 queries |
| Foursquare Premium | Premium calls | $18.75 / 1,000 calls |
| Tripadvisor Terra Discover | First 1,000 billable entities free once per account lifetime | $0.015 / entity, with monthly volume tiers |

Google's UI Kit query SKU applies to Place Details/Search requests regardless of the displayed fields.
Separate raw Places, matching or photo API calls can introduce other SKUs. Foursquare may need several
calls for details, photos and tips. Tripadvisor meters returned entities, so a batched request can bill
multiple entities. Personal usage can fit Google's monthly allowance, while billing and quotas still
need explicit setup. Pricing should be rechecked when enabling the service.
([Google prices](https://developers.google.com/maps/billing-and-pricing/pricing),
[Google billing triggers](https://developers.google.com/maps/billing-and-pricing/sku-details/places),
[Foursquare pricing](https://foursquare.com/pricing/),
[Terra pricing](https://docs.terra.tripadvisor.com/docs/usage-based-pricing))

Keep the first version demand-driven: load details after a person selects a place or opens Photos &
reviews. Reuse the mounted widget while inspecting that place. Avoid requests for every pin on every
pan, hover or LiveView update. Count calls and validate actual billing before adding a rated discovery list.

Google permits storing place IDs, while its ordinary content storage/export restrictions still apply
to the UI Kit integration. Persist our independently sourced coordinates, addresses and personal notes;
keep provider review/photo content in its live component. Organic Maps exports continue to carry our
pins and comments. The review experience requires a connection.
([Google service terms](https://cloud.google.com/maps-platform/terms/maps-service-terms#16.-places-ui-kit),
[Places policies](https://developers.google.com/maps/documentation/places/web-service/policies))

Foursquare's current PAYG EULA likewise needs review against the selected account's caching terms.
Keep provider content transient and retain approved IDs while the integration is evaluated.
([PAYG agreement](https://foursquare.com/legal/terms/apilicenseagreement/))

## Proposed interaction

Selecting a place opens a bounded place-information panel inside the planner. On mobile it can use
most of the map area and return directly to the same viewport. Keep the existing day/activity sidebar
and compact pin popup behavior.

The panel should show a photo, source-labelled rating and review count, and a short set of available
people reviews with dates and author attribution. Use the provider's source link for further reading.
Keep Bookmark and Add to selected day as Hamster actions. Clearly separate the user's saved comment
from external reviews. Preserve the source's rating scale.

Start with details on demand. A later discovery view could help answer which nearby places are worth
visiting before each click. That needs a separate search/ranking design and a measured request budget.
Review count, age and the user's interests should influence interpretation: a tiny sample of high
ratings gives different evidence from thousands of recent reviews. Keep user priorities explicit.

Loading, provider errors, no reviews, missing photos and ambiguous matches all need distinct states.
Saving a bookmark or activity must remain possible when review enrichment fails. Avoid fake zero ratings
and automatic replacement of user-written descriptions with external summaries.

## Correct place matching

Our saved places originate from Geoapify, map clicks or freeform input. They have no automatic
Google/Foursquare/Tripadvisor identity. The most important correctness check is matching the same venue.
Coordinate-only lookup can select a restaurant inside a museum or another branch of the same chain.

Use the saved name, address and coordinates to propose a candidate. When it is ambiguous, show the
provider's candidate selector and let the user confirm. Cache a confirmed provider ID internally; MCP
continues to expose the simple name/address/coordinate shape. Reset or recheck the association when a
location changes. Places without coordinates can still match by sufficiently specific name/address.

The current Google component accepts either a place-ID request or a location request. Its read-only
place object exposes identity/location information, which can help preserve a confirmed match.
Use the current reference when prototyping: older examples name methods that newer element APIs replace.
([Widget reference](https://developers.google.com/maps/documentation/javascript/reference/places-widget))

## Prototype acceptance checks

Use around forty real places spanning continents and categories: major/small museums, parks, temples,
restaurants, cafes, independent hotels, shopping places and remote attractions. Include our difficult
queries: Louvre/Petit Palais, Don Quijote Dotonbori, Pokémon Café Nihombashi, Hotel Grand Bach Kyoto Select,
Suminoyu Ryokan and Nanzen-ji. Include Cyrillic and local-script names, duplicate branches and locations
inside larger venues. Antarctic research stations are a useful sparse-data check.

Record match correctness, available review/photo counts, language behavior, first-load latency and
requests per interaction. Verify light/dark mode and 320/390px mobile widths. Test missing keys, blocked
third-party scripts, offline mode, rate limits and mismatched candidates. Keep export files and MCP reads
free of transient licensed review/photo content. Confirm that re-renders do not trigger repeated billing.

The public Google overview's generated summary still mentions experimental status while other Google
integration text references general availability. Check the exact components/version and current account
terms during the prototype. Coverage, matching quality and actual API billing have not been benchmarked
in this research; new provider credentials have not been configured.

The next implementation I recommend is a small Google UI Kit Essentials place-details prototype on the
existing Mapbox map, measured against this fixture set before a broader discovery/ranking feature.

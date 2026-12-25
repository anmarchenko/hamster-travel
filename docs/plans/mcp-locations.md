# MCP location support

## Agreed scope

Add `search_places` and support saving its location snapshots through `create_trip` and `update_trip`.
The host agent researches websites, opening hours and introductions using its browsing tools and saves
useful content through the existing link/prose fields.

Locations and coordinates remain optional. Freeform activity/hotel names, addresses and transfer station
names continue to work. All MCP-created trips remain public, with dates or duration for scheduling.
The existing owned `locations` table supports this feature without a migration.

## Search contract

`search_places` requires `travel:read` and accepts:

```json
{
  "queries": [
    {"query": "Louvre", "purpose": "activity", "city_id": 123},
    {"query": "BER", "purpose": "airport"}
  ],
  "language": "en"
}
```

Queries are batched 1–5 per call, with 3–256 trimmed characters each. Language is optional and defaults
to the connected user's locale. Purposes are `activity`, `accommodation`, `airport`, `train_station`,
`bus_station`, `ferry_terminal`, `transfer` and `address`.

An optional application `city_id` supplies proximity bias, city matching and a provider-side country
filter. Omit it for worldwide search. Exact IATA/ICAO searches retain global matching.

Results retain input order and return up to five candidates per query:

```ts
interface PlaceCandidate {
  name: string;
  address?: string;
  lat?: number;
  lon?: number;
  category?: string;
  airport_codes?: string[];
}
```

Names and addresses disambiguate results for every purpose. Coordinates appear together for precise
amenity/building results. Broad address candidates can contain address text alone. Airport names include
a verified IATA prefix, with ICAO fallback.

Each result is `{index, query, places}` or `{index, query, error: {code, message}}`. Search failures use
`search_unavailable`, `rate_limited` or `search_error`; a successful empty search returns `places: []`.
Invalid arguments and missing city IDs reject the whole call before provider work starts.

## Saving selected data

Activity and accommodation `data.location` accept a complete coordinate pair, an address, or both.
Transfer `data.departure_location` and `data.arrival_location` accept coordinate pairs.
The agent copies the chosen result name into the corresponding transfer station field.

```json
{
  "type": "activity",
  "data": {
    "name": "Louvre",
    "day_index": 0,
    "location": {
      "address": "Rue de Rivoli, Paris, France",
      "lat": 48.8606,
      "lon": 2.3376
    }
  }
}
```

Latitude is -90..90 and longitude -180..180. Addresses keep the existing 500-character limit.
Persistence source, attribution and external identifiers stay internal. A saved point retains its
existing provenance when the coordinates are unchanged. New or moved coordinates receive the existing
manual-source default. Address-only replacements clear point metadata according to the existing rules.

| Input | Effect |
| --- | --- |
| Location omitted | Preserve the saved association; create with no location. |
| Supplied object | Replace all location fields, clearing omitted old fields. |
| `null` | Clear the saved association while preserving independent text fields. |

Legacy top-level activity/hotel `address` remains supported. Supplying both `address` and `location`
for the same item is rejected. Names, links and prose retain their current write semantics.
Transfer endpoint addresses are excluded from write schemas and stored/read endpoint DTOs. The app
keeps city names, airport codes and full station names on hover. Changing a city, station label or
transport mode clears the affected endpoint unless that write supplies its replacement.

Writes use address/coordinate snapshots and make no external requests. Search results, tool schemas,
trip reads, instructions and type definitions keep persistence metadata private. No extra selection
token, table or details lookup is required. Existing authorization, revisions, atomic batches, previews
and idempotency receipts apply. Revisions continue to cover the hidden metadata.

## Code organization

- `Places.lookup/2` completes full-query/autocomplete refinement and shared final ranking. UI and MCP
  call the same method. Existing purpose-specific policies and the shared request limiter remain in use.
- `Mcp.Locations` validates city context, orchestrates bounded query batches, returns compact candidates
  and maps public location snapshots to Planning association attributes.
- `Mcp.Catalog` advertises the read tool and optional location fields. `Mcp.Schema` validates bounded
  numeric coordinates and nullable location objects alongside the existing item schemas.
- Existing Planning changesets own persistence and endpoint invalidation. Existing MCP transactions
  retain write guarantees because location writes require no external work.
- The catalog, complete TypeScript declarations and server instructions document the same contract.

## Verification

Cover purpose-specific discovery, English/Russian context, final-only refinement, stable batch ordering,
empty/error/partial results, unavailable search and freeform fallback. Cover location create/edit/preserve/
replace/clear, precision, bounds, provenance, independent transfer endpoints, stale revisions, previews,
atomic failures and successful receipt replay.

Run the full test suite, strict Credo, formatting, MCP transport/type checks and Chromium workflows.
The dedicated browser fixture creates activity/hotel/airport locations through MCP and verifies rendering,
hover behavior and editing with persisted coordinates. Preserve existing mobile/desktop forms and search
loading, empty, error and selection behavior. Live provider smoke checks depend on available credentials.

The published contracts and usage examples are in `docs/mcp.md`, `docs/mcp-tools.json` and `docs/mcp-types.d.ts`.

# Hamster Travel MCP v1

Implementation: authenticated MCP tools with shared server instructions and OAuth account linking.
The exact machine-readable `tools/list` payload is [mcp-tools.json](mcp-tools.json).
Regenerate it with `mix mcp.spec --output docs/mcp-tools.json` after changing the catalog.
Complete tool inputs, decoded outputs, item records and transport types are in [mcp-types.d.ts](mcp-types.d.ts).

## Product boundary

ChatGPT supplies conversation, reasoning, research, and content generation. Hamster Travel supplies
live planning data, authorization, validation, and persistence. No server-side LLM calls, API key,
model subscription, or second inference step are required by this integration.

| Goal | Workflow | Hamster Travel tool calls, excluding research and discovery |
| --- | --- | --- |
| Suggest an activity | Read the relevant day, research, return suggestions; save when requested | 1 read; +1 write to save |
| Plan a day | Read the day and relevant constraints; research; batch activities | 1 read + 1 update |
| Suggest day trips | Read base destinations and schedule; research return journeys; optionally save | 1 read; +1 update to save |
| Text/guide to activities | Host reads source, extracts and deduplicates stops, then saves a batch | 1 create, or 1 read + 1 update |
| Cuisine/country notes | Read destinations and existing notes, generate sourced text, save notes together | 1 read + 1 update |
| Plan a whole trip | Clarify material constraints, research, resolve all cities, save the itinerary | 1 city lookup + 1 create |

Add a search call if the trip ID is unknown. A new trip with no destination or transfer records
needs no city lookup. Suggestions alone do not mutate a trip. A known fresh revision can remove
a read when the agent already has the necessary context. Trips with over 100 items require batches.

All these goals use MCP tools with shared server instructions. An in-app AI helper is useful later for generation
inside the website, unattended/background planning, scheduled refreshes, or deterministic enrichment
that must work without the host's browsing capability. A blocked guide requires pasted text or a
separate document ingestion service. The MCP server itself does not fetch arbitrary guide URLs.

## Architecture and dependency decision

`HamsterTravelWeb.McpTransport` handles protocol and bearer authentication before browser sessions
and ordinary parsers. `HamsterTravel.Mcp` is a domain adapter calling the existing Planning, Geo and Places
APIs. `Catalog` provides discovery and shared validation schemas; `Records` controls serialization.
`Mcp.Scheduling` translates agent-facing hotel check-in/checkout days and transfer clocks to and from
the existing persistence conventions. These semantics are confined to MCP; the website, planning models
and database schema retain their existing behavior.
OAuth uses the existing website login and consent, with separate hashed credentials. Successful
writes store compact durable receipts and emit one trip or journal update after commit. Individual planning
notifications are suppressed during the batch; failed writes, previews, and receipt replays emit none.

`Mcp.Markdown` converts stored editor HTML to Markdown for MCP reads and uses MDEx to parse incoming
Markdown. Floki, already used in tests, is now a runtime HTML parser. The small HTML-to-Markdown
adapter targets the app's editor vocabulary and preserves note content. Editor prose remains HTML in storage; bookmarked-place descriptions remain plain text. Ordinary website context APIs are unchanged. Revisions continue
to hash original stored HTML, including formatting attributes.

Use the existing Phoenix, Plug, Jason, Ecto, and crypto stack. No additional MCP library is added.
The server supports stateless JSON responses and tool discovery. A client stack, SSE processes, resource
subscriptions, and additional supervision do not currently improve this interface. The protocol is
isolated so an SDK can replace it if streaming, tasks, resources, or broader protocol coverage become
necessary. The schema validator supports only the vocabulary emitted by this catalog; it is not a
general JSON Schema implementation.

## Transport contract

- Endpoint: `POST https://YOUR_HOST/mcp`, UTF-8 JSON-RPC 2.0.
- Supported protocol versions: `2025-03-26`, `2025-06-18`, `2025-11-25`.
- An initialize request negotiates a supported version, falling back to `2025-11-25`.
- Stateless: no `Mcp-Session-Id`, resumable streams, server-to-client requests, or SSE stream.
- Clients should send `Accept: application/json, text/event-stream`, JSON content type, and
  `MCP-Protocol-Version` after initialization. Unsupported version headers return HTTP 400.
- GET/DELETE return HTTP 405 with `Allow: POST` after authentication.
- Accepted notifications return HTTP 202 without a body.
- POST body limit: 1,000,000 bytes. Oversized bodies return 413; unsupported content types return 415.
- Missing/invalid bearer credentials return HTTP 401 with OAuth resource discovery in `WWW-Authenticate`.
- An invalid supplied Origin returns HTTP 403. No Origin is accepted for server-side MCP clients.
- Default allowed origins: the configured endpoint URL, `https://chatgpt.com`, and
  `https://chat.openai.com`. Override `:mcp_origins` with exact values in application configuration.
- Methods: `initialize`, `ping`, `tools/list`, `tools/call`; tools capability has `listChanged: false`.
- No MCP resources or prompts are advertised. Shared workflow guidance is returned in `initialize.instructions`;
  tool-specific fields and constraints are described in the tool schemas.
- JSON-RPC batches are rejected. Domain-level item batching is supported inside write tools.
- Malformed JSON: `-32700`; invalid envelope: `-32600`; unknown method: `-32601`;
  unknown tool or invalid protocol-method parameters: `-32602`.
- No claim of support for newer protocol revisions is made. Test a new client version before extending negotiation.

Initialization example:

```json
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"travel-client","version":"1"}}}
```

Tool call example:

```json
{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"search_trips","arguments":{"query":"Japan","limit":5}}}
```

Success results have one text content block containing compact JSON. They deliberately do not
repeat the same payload in both `content` and `structuredContent`. Domain failures use a normal
JSON-RPC result with `isError: true` and a JSON error in the text content. An insufficient-scope
tool error additionally includes `_meta["mcp/www_authenticate"]` to enable OAuth reauthorization.

## Authentication and authorization

V1 uses a pre-registered public OAuth client, authorization code flow, S256 PKCE, and token
endpoint authentication method `none`. The client ID is `hamster-travel`; there is no client secret.
Configure exact callback URLs with comma-separated `MCP_REDIRECT_URIS`. The production Compose file
configures ChatGPT's stable `https://chatgpt.com/connector_platform_oauth_redirect` callback, supported
by the issuer identification metadata and authorization responses. An empty list authorizes no clients.
Startup rejects non-HTTPS callbacks, URI fragments, and userinfo. There is no DCR or
Client ID Metadata Document fetching in v1.

| Endpoint | Purpose |
| --- | --- |
| `GET /.well-known/oauth-protected-resource` | Canonical resource and scopes |
| `GET /.well-known/oauth-protected-resource/mcp` | Path-based resource discovery alias |
| `GET /.well-known/oauth-authorization-server` | OAuth endpoints and capabilities |
| `GET /oauth/authorize` | Website login followed by consent |
| `POST /oauth/authorize` | CSRF-protected allow/deny using a user-bound signed consent request |
| `POST /oauth/token` | Code exchange or refresh |
| `POST /oauth/revoke` | Revoke the connection's token family |

Canonical issuer: the configured Phoenix endpoint URL. Canonical resource: that URL plus `/mcp`.
Trusted application configuration supplies these values. Authorization
and token requests must send the exact `resource`. Code exchange also requires the same client ID,
redirect URI, and original PKCE verifier. `iss` is returned on success and denial redirects, along
with the original `state`. Invalid client/redirect requests fail locally without redirecting.

Scopes:

- `travel:read`: accessible trip search, trip reads, city lookup.
- `travel:write`: create trips and change itinerary data the connected account can edit.

Every request authenticates its token, audience, expiry, and still-configured client; each tool
checks its scope. Read visibility is the existing application policy, including public trips,
friends' trips, and participant trips. Editing requires ownership or participation. Item IDs are
looked up only inside the authorized trip. Model-provided author IDs, trip foreign keys, expense
foreign keys, and persistence details are rejected by the schemas.

Codes expire after 5 minutes and are single-use. Access tokens expire after 1 hour; rotating refresh
tokens expire after 30 days. Tokens are random opaque values stored only as SHA-256 hashes. Refresh
replay fails; revocation invalidates the whole token family, including earlier access tokens.
Removing a configured client disables its tokens. Website session cookies are never MCP credentials.
Token endpoint responses are not cached, and Phoenix filters OAuth secrets from parameter logs.
Expired credentials and receipts are not automatically pruned in v1; define retention before large-scale use.

## Shared conventions

- All object schemas reject unknown keys, including nested objects. Null is not accepted; omit
  unchanged optional fields. Empty strings can clear optional scalar text through Ecto casting;
  existing nonempty prose (`text`, `description`, `note`) requires an explicit excerpt edit.
- Trip IDs are UUID strings; item and city IDs are positive integers.
- Days are zero-based, from 0 to `duration - 1`; trip length is 1–30 days. Destination ranges are inclusive.
  Hotels use check-in `start_day` and exclusive checkout `end_day`: Friday 0 to Sunday 2 means two nights.
  Checkout must follow check-in and can equal `duration`. Reads use these same hotel semantics.
- Dates use `YYYY-MM-DD`. Supplying `start_date` selects known-date mode; send both dates when
  changing an unknown-date trip. Known-date duration is derived from the inclusive date range.
- `status` is `draft`, `planned`, or `finished`; internal database prefixes are not exposed.
- Costs use `{ "amount": "12.50", "currency": "EUR" }`, in major currency units.
  Currency defaults to the existing expense currency on updates, otherwise the trip's currency.
  Amounts are nonnegative decimal strings with at most
  12 integer digits and 4 fractional digits; supported currency validation is delegated to Money.
  Missing cost means unknown/unset and is not silently converted to a zero-price claim.
  Linked itinerary items can therefore have no expense row. Website cards must omit their price,
  and editing an unpriced item must preserve that state until a price is explicitly entered.
- Notes and bookmarked places are trip-wide. Activity timing/duration belongs in `description`; no activity time fields exist.
- Priority: 1 high, 2 normal, 3 optional; default for new activities is 2.
- `position` is a zero-based ordered-list insertion position, 0–100; omitted means append for new
  items and for day moves. For ordinary patches without a day change, omitted position preserves order.
  `rank` is a read-only, opaque ordering value.
- Activity, note, hotel and transfer prose (`text`, `description`, `note`) crosses MCP as **Markdown**, including full-detail reads,
  new content and `text_edits.find`/`replace`. Markdown is parsed and sanitized into the existing
  editor-compatible HTML. Titles, names and addresses remain plain strings. Links must use HTTP or HTTPS.
- Supported formatting: paragraphs, hard line breaks (two trailing spaces), bold, italic,
  strikethrough, headings, quotes, code, images, links, ordered/nested bullet lists and GFM todos
  (`- [ ]` / `- [x]`). Todos map to the editor's actual task-list nodes and checked state.
  Full reads may use inline HTML for underline or emphasis boundaries Markdown cannot express.
  Videos are exposed as links. Tables and arbitrary HTML layout are not part of this dialect.
  Adjacent compatible lists and redundant blank paragraphs can normalize in a Markdown projection.
- Most text fields allow 8,000 characters; trip names, activity/stay names and note titles allow 200;
  activity/stay links allow 2,000 and their addresses 500. Exact bounds are in the JSON schema.
- Write item batches contain at most 100 operations; execution is sequential and atomic.
- An operation's optional `ref` (up to 80 characters) is echoed back as a client label.

Bookmarked places have no day, cost, priority or standalone link field. They appear on the map and stay
outside daily plans, routes and budgets. Their descriptions and exact text edits remain plain text throughout;
put opening hours, a short reason to visit and source URLs there. Use `search_places` with `purpose="activity"`
to resolve a bookmark's location. Saving a visit as an activity preserves its bookmark until explicitly removed.
Bookmarks participate in trip revisions, idempotent writes, dry runs and atomic batches. They are returned by
`get_trip` by default, can be selected with `sections=["bookmarked_places"]`, and survive a `days` filter.
Summary detail omits their descriptions; full detail returns them unchanged.

## Tool 1: search_trips

Scope: `travel:read`. Read-only, idempotent, closed-world.

| Argument | Required | Default / bounds |
| --- | --- | --- |
| `query` | no | case-insensitive name or indexed destination text, max 200 chars |
| `status` | no | `all`; or `draft`, `planned`, `finished` |
| `limit` | no | 20; 1–50 |
| `offset` | no | 0; nonnegative integer |

Returns `{trips: [TripSummary], next_offset: integer|null}`. No itineraries or prose. Stable ordering
uses newest insertion first and UUID as a tiebreaker. SQL wildcard characters in queries are treated
as separators. `TripSummary` contains `id`, `name`,
`slug`, `status`, `duration`, `currency`, `people_count`, and the date pair when dates are set.
Null and empty summary values are omitted.

## Tool 2: get_trip

Scope: `travel:read`. Read-only, idempotent, closed-world.

| Argument | Required | Default / bounds |
| --- | --- | --- |
| `trip_id` | yes | UUID |
| `sections` | no | destinations, accommodations, transfers, activities, bookmarked_places |
| `days` | no | all days; up to 30 zero-based indices |
| `detail` | no | `summary` or `full`; default `summary` |
| `limit` | no | 100; 1–100 per section |
| `offset` | no | 0; applied independently to each requested section |

Allowed sections: `destinations`, `accommodations`, `transfers`, `activities`, `bookmarked_places`, `notes`,
`day_expenses`, `expenses`, `photos`. An empty sections list reads metadata and revision only. Day filtering
includes overlapping destination/stay ranges; notes and general expenses remain trip-wide.

Returns `{trip: TripSummary, revision, editable, ...requestedSections}`. Each section is
`{items: [...], total, next_offset}` after filtering. Summary detail omits `description`, `text`, and
`note`. Full detail includes them. Both include stable IDs, scalar record fields, costs when present,
and ordering rank for ordered records. Destination results include city name and country code.
Records are ordered by scheduled day and rank/time, or start day; notes by rank; expenses by ID.
Full-detail editor prose is Markdown. Bookmark descriptions are plain text.

The optional `photos` section returns saved image IDs, filenames, display and thumbnail URLs, and
`entity: {type, id, name}` for every image. Its pagination follows upload order and day filtering follows
the attached activity, transfer or hotel nights. Photos are omitted from the default sections.

`expenses` includes linked and category expenses; linked costs can also appear on their parent items.
Read the expense section only when budget details are needed. Do not sum parent costs and that
section together. V1 does not perform exchange-rate aggregation or expose budget category editing.

## Tool 3: search_cities

Each query uses the trimmed text before its first comma. `Vienna, Austria` searches `Vienna`;
the response `query` contains the exact city query used. An empty prefix returns no cities.
Place and address queries retain their full text.

Scope: `travel:read`. Read-only, idempotent, closed-world.

Required argument: `queries`, a list of 1–20 city name prefixes, each at most 100 characters.
Uses the existing local Geo search, including Russian-name prefix matching; up to 10 candidates
per query. No web requests or attraction discovery.

Returns `{results: [{query, cities: [{id,name,name_ru,country,region,lat,lon}]}]}`. Nullable translated
or regional values may be null. Choose an existing ID from the appropriate country/region.

## Tool 4: search_places

Scope: `travel:read`. Read-only, idempotent, open-world. Uses the configured location search service and
shared request limiter. Freeform writes remain available when search is unconfigured or unavailable.

Input: `{queries: [{query, purpose, city_id?}], language?}`. Supply 1–5 queries, each containing
3–256 trimmed characters. Language is `en` or `ru`, defaulting to the connected user's locale.
Purposes: `activity`, `accommodation`, `airport`, `train_station`, `bus_station`, `ferry_terminal`,
`transfer`, `address`. Each uses the application's existing filtering, ranking and multilingual fallback.
Activity/hotel searches await full-query and autocomplete refinement before returning a final list.

Optional `city_id` comes from `search_cities`. It supplies proximity bias, city matching and a country filter.
Omit it for worldwide search. Exact IATA/ICAO airport searches retain global matching.
Invalid city IDs or arguments reject the call before search work starts. Two query jobs can run concurrently;
each request uses the shared limiter.

Returns `{results: [{index, query, places: [...]} | {index, query, error: {code, message}}]}` in input order.
Each query returns up to five candidates. Empty successful searches contain `places: []`; search errors
use `search_unavailable`, `rate_limited` or `search_error` per query.

Candidate fields: `name`, optional `address`, `lat`/`lon`, `category` and verified `airport_codes`.
Airport names include the verified IATA prefix, with ICAO fallback.
Addresses help disambiguate every search purpose, including transfer endpoints. Coordinates are returned
together for precise amenity/building results; broad address candidates can contain address text alone.

Copy the chosen candidate's location fields into a trip write using the rules below. Agent research for
websites, hours and introductions uses the host's browsing tools; researched content can be saved through
the existing link and prose fields.

## Tool 5: create_trip

Scope: `travel:write`. Mutating, idempotent via receipt, non-destructive creation, closed-world.

| Argument | Required | Meaning |
| --- | --- | --- |
| `request_id` | yes | unique nonempty retry key, max 80 chars |
| `trip` | yes | metadata described below; name required by domain validation |
| `items` | no | up to 100 `{type, data, ref?}` records; IDs not accepted |
| `dry_run` | no | false; validate without saving |

All trips created through MCP are public. Defaults: draft, EUR, 2 people and duration 1 day.
Supply `start_date` and `end_date` together, or `duration`. A date range derives the inclusive duration;
a duration creates duration-only planning. Omitted scheduling fields use the one-day default.
Explicit metadata can override the other defaults. The application initializes its usual
food budget category. The trip and every supplied item either all persist or all roll back.

Trip metadata fields (all optional on a patch; name is required on creation):

| Field | Constraints |
| --- | --- |
| `name` | nonempty, max 200 characters |
| `status` | draft/planned/finished; finished requires known dates |
| `duration` | 1–30; selects duration-only planning |
| `start_date`, `end_date` | supply together; ISO dates with an inclusive duration of 1–30 days |
| `currency` | supported currency code, max 3 characters |
| `people_count` | 1–100 |

## Tool 6: update_trip

Scope: `travel:write`. Mutating, potentially destructive overwrite, idempotent via receipt, closed-world.

| Argument | Required | Meaning |
| --- | --- | --- |
| `request_id` | yes | unique retry key |
| `trip_id` | yes | editable trip UUID |
| `expected_revision` | yes | latest revision from read or successful write |
| `trip` | no | patch of the metadata above |
| `items` | no | up to 100 `{type, id?, data, ref?, text_edits?}` operations |
| `move_day` | no | `{from: zeroBasedDay, to: zeroBasedDay}` |
| `recalculate_budget` | no | false; acknowledge overwriting category estimates when finishing |
| `dry_run` | no | validate without saving |

An absent ID creates; a present ID patches that item. Omitted fields and unmentioned items are
preserved. There is no implicit replace-all or deletion. Metadata changes run first, then item
operations in array order, then an optional whole-day move. Each item ID must belong to this trip.
A day move shifts destinations, stays, transfers, activities, and day expenses together using the
existing application rules. Notes and bookmarks are trip-wide. Invalid final day bounds roll the batch back,
including attempted duration shortening. Implicit destination/stay clipping is rejected: explicitly
adjust affected ranges first, then shorten using the new revision. Supplying `duration`
clears calendar dates and selects duration-only planning. Supplying both dates restores dated planning.
Dates and duration are mutually exclusive write inputs. A single date is rejected. Omitted scheduling
fields preserve the existing schedule. Existing trip visibility is preserved by MCP updates.
Duration changes adjust food-budget settings and totals using application rules.
Finishing a trip can replace category estimates with actual totals; if it would change them, the
batch requires `recalculate_budget: true`. Explain these effects and obtain the user's intent.

Existing nonempty prose cannot be replaced or cleared through `data`. Read full detail and send
up to 20 `text_edits` on the existing item, each `{field, find, replace}`. `field` must be a supported
`text`, `description`, or `note` field, omitted from `data` (which can be `{}`). An empty `find`
appends; a nonempty `find` must match exactly once. Edits run sequentially; missing/repeated matches
roll back the entire batch. New or previously empty prose can still be supplied directly in `data`.
For bookmarked places, `description`, `find` and `replace` use literal plain text. An empty `find` appends a paragraph.
For editor prose, both `find` and `replace` use Markdown from the latest full read, including formatting markers and
checkbox state. Append adds Markdown blocks and leaves the existing HTML byte for byte intact.
Literal text edits preserve surrounding markup when possible; formatting edits convert only the
affected top-level blocks. Untouched blocks retain their exact HTML. If the Markdown projection
does not map independently to blocks (for example adjacent list groups), the containing region is
converted together. Attributes inside an edited region may normalize; prose, links and task state
are checked against the requested result. Unsafe link edits and unreconcilable excerpts fail atomically.
The resulting Markdown must fit 8,000 characters; an existing longer body may be edited without
growing. An unchanged Markdown echo preserves the original stored HTML and revision.

For example, append a reminder without resending the existing guide:

```json
{"type":"note","id":42,"data":{},"text_edits":[{"field":"text","find":"","replace":"- [ ] Bring water and snacks."}]}
```

## Shared item data for create/update

All listed fields are optional for a patch; fields marked required must be present on creation.
All types additionally accept an optional client `ref` outside `data`. Only update accepts item `id`.

| Type | Required on creation | Other accepted fields |
| --- | --- | --- |
| `destination` | city_id, start_day, end_day | — |
| `accommodation` | name, start_day, end_day | link, address, location, note, cost |
| `transfer` | transport_mode, departure_city_id, arrival_city_id, day_index, departure_time, arrival_time | note, vessel_number, carrier, departure_station, arrival_station, departure_location, arrival_location, cost |
| `activity` | name, day_index | priority, link, address, location, description, position, cost |
| `bookmarked_place` | name | address, location, description (plain text; hours, short comment and source URLs) |
| `note` | title | text, position |
| `day_expense` | name, day_index | link, position, cost |
| `expense` | cost | name |

Transfer transport modes: flight, train, bus, car, taxi, boat. Transfer times use local `HH:MM` clocks
at each endpoint, matching the web form. `day_index` supplies the trip day; MCP reads return the same
clock format. The MCP adapter handles input validation and read formatting through the existing
Planning APIs. Destination end day cannot precede start day. Hotel end day is the exclusive checkout
day and must follow check-in. All city IDs must exist. Costs update the parent's existing expense.
Standalone expense operations cannot target a linked expense or category expense; edit the parent cost instead. Category budgets, actual-spending management, and food settings are
outside v1's write surface.

### Optional location snapshots

Coordinates are strongly preferred for activities, bookmarked places, hotels and both transfer endpoints. Use
`search_places` to resolve them or supply known coordinates directly. Locations remain optional.
For example, an activity/hotel can use `location: {address: "Paris, France", lat: 48.86, lon: 2.33}`;
a transfer endpoint can use `departure_location: {lat: 48.86, lon: 2.33}`.
Activities/hotels can also save an address alone.

Activity/hotel `location` accepts `{address?, lat?, lon?}` or `null`.
Supply a complete coordinate pair, an address, or both. Latitude is -90..90 and longitude -180..180;
JSON numbers are required. Addresses retain their 500-character limit. The server manages persistence
metadata internally. Search results, saved-location reads and write inputs expose address/coordinates.

Transfer `departure_location` and `arrival_location` accept `{lat, lon}` or `null`.
Copy a selected result's name into `departure_station`/`arrival_station`, including the verified airport
code prefix. Addresses can help choose an endpoint during search; transfer inputs and display retain names.

All location fields are optional. Omission preserves a saved association. A supplied object replaces its
location fields and clears omitted old fields; `null` clears the association. Names, links and prose remain
independent. Legacy top-level `address` is still accepted for activities/hotels/bookmarks and retains stale-point
invalidation. Supplying both `address` and `location` for one item is rejected. Changing a transfer city,
station name or transport mode clears the affected saved endpoint unless that write supplies its replacement.

Writes save the supplied snapshot through the existing Planning associations without external requests.
No selection token or extra lookup is required. Existing authorization, revisions, atomic batches,
receipts and previews continue to apply. Internal metadata remains covered by trip revisions.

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

## Tool 7: delete_trip_items

Scope: `travel:write`. Mutating, destructive, idempotent via receipt, closed-world.

Required arguments: `request_id`, `trip_id`, `expected_revision`, and `items` containing 1–100
`{type, id, delete_cost?}` objects. Allowed types are the seven types above. Optional `dry_run` defaults to false.
Deleting a parent with a linked expense requires `delete_cost: true` on that item, acknowledging
that both the parent and cost will be removed. Without it, the entire batch fails without changes.
This flag records intent; it is not proof of human confirmation. Ask about ambiguous cleanup requests. Any
missing or foreign item causes the entire batch to roll back. Cannot delete a trip, change sharing,
or manage participants. Removing the trip itself is intentionally left to the existing website.

## Write receipts, revisions, previews, and errors

A successful write returns only:

```json
{"trip_id":"uuid","url":"https://YOUR_HOST/trips/trip-slug","revision":"sha256","results":[{"index":0,"type":"activity","id":42,"ref":"museum"}]}
```

`index` is the input operation's zero-based index. `ref` is null when absent. No full itinerary echo
or repeated generated prose. The URL uses the current slug after metadata changes.

`request_id` is unique per connected user across all write tools. A durable fingerprint binds
it to the tool and exact decoded arguments. Identical retries return the stored result before checking
the now-stale revision. Reusing the key with a different payload yields `idempotency_conflict`. Failed
writes and previews do not consume the key; reuse after a changed payload is nevertheless discouraged.
Receipt keys have no automatic expiry in v1. JSON object key order does not affect the fingerprint.
Photo upload fingerprints exclude temporary `download_url` values and bind each photo's stable `file_id`
and other metadata. A retry can refresh expired download URLs while keeping the remaining arguments identical.

The revision hashes the full serialized trip metadata, supported itinerary records, budget-category
metadata, food settings and entity photos, independent of read projections. Existing participant authorization is checked separately. MCP writes lock the
user for retry serialization and the target trip for the revision check and mutation. This serializes
competing MCP writers; browser writers retain existing locking behavior, so the revision is a
precondition scoped to MCP writes.

`dry_run: true` runs the same transaction, then rolls it back and suppresses notifications. It returns
the same receipt shape plus `dry_run: true`; its item/trip IDs and revision are temporary and must not
be used for subsequent edits. Save using a new request ID, the real trip ID, and the original real
revision for an existing trip. Numeric database sequences may advance during preview.

Domain error codes:

| Code | Recovery |
| --- | --- |
| invalid_arguments | Fix shape, bounds, city IDs, money, links, or day indices; error may identify a JSON path |
| validation_error | Fix domain fields; includes operation index when available and changeset field errors |
| not_found | Select an accessible trip/item; inaccessible private records use the same error |
| forbidden | Connected user can read but cannot edit the trip |
| insufficient_scope | Reconnect with the tool's required scope |
| revision_conflict | Read current data, reconcile, retry with a new request ID |
| idempotency_conflict | Use a new request ID for a different operation |
| text_edit_required | Read full prose and append or replace an exact excerpt via text_edits |
| text_edit_conflict | Reread full prose and choose an excerpt that matches exactly once |
| linked_cost_confirmation_required | Clarify removal intent; explicitly acknowledge the linked cost with delete_cost=true |
| budget_recalculation_required | Clarify whether finishing should overwrite estimates, then set recalculate_budget=true |
| photo_download_failed | Refresh the attachment's temporary download URL and retry with the same request ID and file ID |
| photo_upload_failed | Check the image contents and storage availability, then retry |
| photo_too_large | Use a photo of at most 25 MB |

## Illustrated travel journals

Open `/journals` from Trips. Each finished trip has an automatic volume for its author and listed
participants. A first edit creates its shared edition in PostgreSQL. Personal memories are stored
separately for each traveller. Photos follow the day of their activity, transfer or hotel check-in.

- Call `get_journal_skill` for the [authoring workflow](../priv/skills/hamster-travel-journal/SKILL.md).
- Read `get_journal` with the trip UUID for the document, named artwork URLs and journal revision.
  Set `include_memories` only for requested edits to the caller's own entries.
- Use `upload_journal_illustration` for a single attachment or base64 image. The server strips
  metadata, converts to WebP and stores the result in S3. Illustration URLs are public. Use the
  trip photo workflow for personal photographs.
- Use `save_journal` to update the cover, map, days, discovery spreads or personal entries.
  Supply complete records for the changed days and discoveries. Other records are preserved.
  Each write needs a fresh request ID and the current journal revision, including after an upload.
  Use `dry_run` to check a change before applying it. Re-read on a revision conflict.

The Seychelles migration reads `priv/repo/seychelles.json` once, validates each original illustration
against its SHA-256 digest and copies it into the target bucket. Existing editions are preserved.
The reader always uses the database and configured storage. Future editions use the MCP tools.

## upload_trip_photos

Scope: `travel:write`. Adds photos to an existing activity, transfer or hotel. The connected user must
be a current trip participant. Inputs use the usual `request_id`, `trip_id`, `expected_revision` and
optional `dry_run`, plus `entity_type` (`activity`, `transfer`, `accommodation`), `entity_id`, and `photos`.
An upload targets one entity and accepts 1–10 photos, each up to 25,000,000 bytes. Supported formats are
JPG/JPEG, PNG, WebP, HEIC and HEIF. Create the target first and use its returned ID.

The tool declares `_meta["openai/fileParams"] = ["photos"]` using the
[ChatGPT file-input contract](https://developers.openai.com/plugins/reference#file-apis). Each array entry has
required `download_url` and `file_id` strings, plus optional `mime_type` and `file_name`. The host supplies
these objects when files are attached. A generic MCP client supplies the same file-reference objects.
Photo bytes are downloaded separately, preserving the existing 1 MB JSON request limit.

Downloads use direct HTTPS URLs from `files.oaiusercontent.com` by default, with redirects disabled,
connection/read deadlines and a streaming size limit. Additional trusted file services can be configured
with `config :hamster_travel, :mcp_photo_download_hosts, ["files.oaiusercontent.com", "files.example.com"]`.
Use exact lowercase hostnames for services you control or trust. Temporary download URLs are filtered
from application request logs and omitted from stored receipts and photo records.

The batch uses the existing image conversion and storage pipeline. A failed batch rolls back all photo
records and removes its newly stored files. A dry run downloads and validates the images, then removes
the preview files. Temporary downloads are removed after success and failure. Successful writes notify
open trip pages, and photo changes participate in revision checks.

Returns `{trip_id, url, revision, photos: [{id, file_name, url, thumbnail_url, entity: {type, id, name}}]}`.
The outer URL links to the trip; each photo URL points to its processed display image. Read saved photos
using `get_trip` with `sections: ["photos"]`. Existing photos are preserved.

```json
{
  "request_id": "museum-photos-01",
  "trip_id": "TRIP_UUID",
  "expected_revision": "REVISION_FROM_GET_TRIP",
  "entity_type": "activity",
  "entity_id": 123,
  "photos": [{
    "download_url": "https://files.oaiusercontent.com/TEMPORARY_DOWNLOAD",
    "file_id": "file-museum-photo",
    "mime_type": "image/jpeg",
    "file_name": "museum.jpg"
  }]
}
```

## Example: create a whole itinerary

First resolve all required cities with `search_cities({"queries":["Kyoto"]})`. Use the real returned
ID for the request below.

```json
{
  "request_id": "kyoto-family-2027-01",
  "trip": {"name":"Kyoto with the family","start_date":"2027-04-04","end_date":"2027-04-06","people_count":4,"currency":"JPY"},
  "items": [
    {"type":"destination","data":{"city_id":123,"start_day":0,"end_day":2}},
    {"type":"activity","ref":"first-morning","data":{"name":"Nishiki Market","day_index":0,"priority":2,"description":"Food stalls and traditional Kyoto snacks."}},
    {"type":"note","data":{"title":"Planning assumptions","text":"**Family pace**\n\n- Public transport\n- An afternoon rest"}}
  ]
}
```

To add a cuisine note later, read with `get_trip({"trip_id":"...","sections":["destinations","notes"],"detail":"full"})`,
then pass its revision to `update_trip` with all note additions/patches in one `items` list.

## Server instructions and custom MCP connection

`HamsterTravel.Mcp.Guidance.instructions/0` owns the shared guidance. The transport uses the public
`Mcp.instructions/0` API to return it through `initialize.instructions`. Tool descriptions retain operation
purposes and field semantics; planning and writing preferences are maintained once in the shared guidance.

The initialization response includes shared planning guidance in `instructions`: efficient reads and
batched writes, family constraints, guide imports and source handling, Markdown prose and todos, day and
cost conventions, and bounded retry behavior. Activities are named places to visit; arrival, hotel
check-in, checkout and routine travel logistics belong with relevant hotel/transfer details. Hotel and
transfer notes contain laconic, essential specifics. Use actual names and omit candidate/estimate labels,
technical research caveats, generic airport buffers and repeated uncertainty boilerplate. Put useful
budget assumptions and material uncertainty once in a concise trip-wide note. Tool schemas carry
operation-specific details.
The custom MCP connection supplies the tools and instructions together; no separate skills, plugin
manifest, or packaging/build step is required.

Converter regression coverage includes six complete notes extracted from the development database:
task lists, bullet/numbered lists, emphasis, links and legacy line breaks. Fixed HTML→Markdown and
Markdown→HTML snapshots are paired with independent text/link/emphasis/task-state assertions.
See [fixture provenance](../test/fixtures/mcp_markdown/README.md).

1. Apply migrations with `mix ecto.migrate` in the target environment.
2. Set the normal production `PHX_HOST`/scheme/port so the canonical endpoint is its public HTTPS URL.
3. Create a custom MCP connection in ChatGPT using `https://YOUR_HOST/mcp`, OAuth, provided client
   ID `hamster-travel`, public token method `none`, and scopes `travel:read travel:write`.
4. Confirm the exact callback URI shown by ChatGPT matches the configured stable callback. If it differs,
   add that exact URI to `MCP_REDIRECT_URIS` and redeploy; never use wildcard callbacks.
   No wildcard callbacks, API keys, or website passwords are placed in the plugin.
5. Log into Hamster Travel in the OAuth flow and allow the requested access.
6. Install the custom plugin created by ChatGPT, then verify initialization (including server
   instructions), tool discovery, a read, and a disposable public-trip write in a real conversation.
   Refresh the connection's tools and server instructions after changing the MCP server.

Local automated tests cover protocol framing, discovery, consent, token exchange/rotation/revocation,
policy scoping, every item type, ordering, money, atomic rollback, previews, selective reads,
revisions, and retries. They do not prove live ChatGPT connectivity, custom plugin installation, or travel
recommendation quality. Verify account linking in ChatGPT after deployment.
Before deployment, run the repository's required `mix deploy.run` flow, which runs `scripts/check`.

## Deliberate v1 limits

No bookings/payments, arbitrary URL fetching, attachment ingestion, route optimization engine,
background jobs, packing operations, participant/sharing administration, trip deletion/restoration,
trip copying, cover uploads, category budget writes, exchange-rate aggregation, or global preferences.
Research quality and live facts depend on the host's available browsing tools. A 100-item batch may
be extended with subsequent updates using each returned revision. Upgrade MCP versions only after
client interoperability testing. Add a dedicated AI helper when an actual workflow needs generation
outside the ChatGPT conversation.

## Primary references consulted

- [OpenAI: Build an MCP server](https://developers.openai.com/plugins/build/mcp-server)
- [OpenAI: Authentication](https://developers.openai.com/plugins/build/auth)
- [OpenAI: Add a custom MCP server](https://developers.openai.com/api/docs/guides/custom-mcp-server)
- [MCP 2025-11-25 transport specification](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports)
- [MCP 2025-11-25 authorization specification](https://modelcontextprotocol.io/specification/2025-11-25/basic/authorization)

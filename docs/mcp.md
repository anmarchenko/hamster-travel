# Hamster Travel MCP v1

Implementation: authenticated MCP tools with shared server instructions and OAuth account linking.
The exact machine-readable `tools/list` payload is [mcp-tools.json](mcp-tools.json).
Regenerate it with `mix mcp.spec --output docs/mcp-tools.json` after changing the catalog.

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
and ordinary parsers. `HamsterTravel.Mcp` is a domain adapter calling the existing Planning and Geo
APIs. `Catalog` provides discovery and shared validation schemas; `Records` controls serialization.
OAuth uses the existing website login and consent, with separate hashed credentials. Successful
writes store compact durable receipts and emit one trip update after commit. Individual planning
notifications are suppressed during the batch; failed writes, previews, and receipt replays emit none.

Use the existing Phoenix, Plug, Jason, Ecto, and crypto stack. No additional MCP library is added.
V1 needs stateless JSON responses, discovery, and six tools; a client stack, SSE processes, resource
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
Values come from trusted application configuration, not the incoming Host header. Authorization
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
  unchanged optional fields. Empty strings can clear optional textual fields through Ecto casting.
- Trip IDs are UUID strings; item and city IDs are positive integers.
- Days are zero-based, from 0 to `duration - 1`; trip length is 1–30 days. Day ranges are inclusive.
- Dates use `YYYY-MM-DD`. Supplying `start_date` selects known-date mode; send both dates when
  changing an unknown-date trip. Known-date duration is derived from the inclusive date range.
- `status` is `draft`, `planned`, or `finished`; internal database prefixes are not exposed.
- Costs use `{ "amount": "12.50", "currency": "EUR" }`, in major currency units, not cents.
  Currency defaults to the trip's currency. Amounts are nonnegative decimal strings with at most
  12 integer digits and 4 fractional digits; supported currency validation is delegated to Money.
  Missing cost means unknown/unset and is not silently converted to a zero-price claim.
- Notes are trip-wide. Activity timing/duration belongs in `description`; no activity time fields exist.
- Priority: 1 high, 2 normal, 3 optional; default for new activities is 2.
- `position` is a zero-based ordered-list insertion position, 0–100; omitted means append for new
  items and for day moves. For ordinary patches without a day change, omitted position preserves order.
  `rank` in reads is an opaque ordering value, not an accepted write field.
- `text`, `description`, and `note` are sanitized to basic HTML. Links must use HTTP or HTTPS.
- Most text fields allow 8,000 characters; trip names, activity/stay names and note titles allow 200;
  activity/stay links allow 2,000 and their addresses 500. Exact bounds are in the JSON schema.
- Write item batches contain at most 100 operations; execution is sequential and atomic.
- An operation's optional `ref` (up to 80 characters) is an echoed client label, not a foreign-key reference.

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
as separators rather than unbounded wildcard expressions. `TripSummary` contains `id`, `name`,
`slug`, `status`, `dates_unknown`, `duration`, `currency`, `people_count`, `private`, and known dates.
Null and empty summary values are omitted.

## Tool 2: get_trip

Scope: `travel:read`. Read-only, idempotent, closed-world.

| Argument | Required | Default / bounds |
| --- | --- | --- |
| `trip_id` | yes | UUID |
| `sections` | no | destinations, accommodations, transfers, activities |
| `days` | no | all days; up to 30 zero-based indices |
| `detail` | no | `summary` or `full`; default `summary` |
| `limit` | no | 100; 1–100 per section |
| `offset` | no | 0; applied independently to each requested section |

Allowed sections: `destinations`, `accommodations`, `transfers`, `activities`, `notes`,
`day_expenses`, `expenses`. An empty sections list reads metadata and revision only. Day filtering
includes overlapping destination/stay ranges; notes and general expenses remain trip-wide.

Returns `{trip: TripSummary, revision, editable, ...requestedSections}`. Each section is
`{items: [...], total, next_offset}` after filtering. Summary detail omits `description`, `text`, and
`note`. Full detail includes them. Both include stable IDs, scalar record fields, costs when present,
and ordering rank for ordered records. Destination results include city name and country code.
Records are ordered by scheduled day and rank/time, or start day; notes by rank; expenses by ID.

`expenses` includes linked and category expenses; linked costs can also appear on their parent items.
Read the expense section only when budget details are needed. Do not sum parent costs and that
section together. V1 does not perform exchange-rate aggregation or expose budget category editing.

## Tool 3: search_cities

Scope: `travel:read`. Read-only, idempotent, closed-world.

Required argument: `queries`, a list of 1–20 city name prefixes, each at most 100 characters.
Uses the existing local Geo search, including Russian-name prefix matching; up to 10 candidates
per query. No web requests or attraction discovery.

Returns `{results: [{query, cities: [{id,name,name_ru,country,region,lat,lon}]}]}`. Nullable translated
or regional values may be null. Pick the appropriate country/region instead of inventing an ID.

## Tool 4: create_trip

Scope: `travel:write`. Mutating, idempotent via receipt, non-destructive creation, closed-world.

| Argument | Required | Meaning |
| --- | --- | --- |
| `request_id` | yes | unique nonempty retry key, max 80 chars |
| `trip` | yes | metadata described below; name required by domain validation |
| `items` | no | up to 100 `{type, data, ref?}` records; IDs not accepted |
| `dry_run` | no | false; validate without saving |

Defaults: private draft, EUR, 2 people, unknown dates, duration 1 day. Supplying a start date enables
known-date mode. Explicit metadata can override defaults. The application initializes its usual
food budget category. The trip and every supplied item either all persist or all roll back.

Trip metadata fields:

| Field | Constraints |
| --- | --- |
| `name` | nonempty, max 200 characters |
| `status` | draft/planned/finished; finished requires known dates |
| `dates_unknown` | boolean; send true to switch to duration-only planning |
| `duration` | 1–30 for unknown dates |
| `start_date`, `end_date` | ISO dates, inclusive, 1–30 days apart |
| `currency` | supported currency code, max 3 characters |
| `people_count` | 1–100 |
| `private` | boolean |

## Tool 5: update_trip

Scope: `travel:write`. Mutating, potentially destructive overwrite, idempotent via receipt, closed-world.

| Argument | Required | Meaning |
| --- | --- | --- |
| `request_id` | yes | unique retry key |
| `trip_id` | yes | editable trip UUID |
| `expected_revision` | yes | latest revision from read or successful write |
| `trip` | no | patch of the metadata above |
| `items` | no | up to 100 `{type, id?, data, ref?}` operations |
| `move_day` | no | `{from: zeroBasedDay, to: zeroBasedDay}` |
| `dry_run` | no | validate without saving |

An absent ID creates; a present ID patches that item. Omitted fields and unmentioned items are
preserved. There is no implicit replace-all or deletion. Metadata changes run first, then item
operations in array order, then an optional whole-day move. Each item ID must belong to this trip.
A day move shifts destinations, stays, transfers, activities, and day expenses together using the
existing application rules. Notes are not day-bound. Invalid final day bounds roll the batch back,
including attempted duration shortening; existing destination/stay clamping behavior is retained.

## Shared item data for create/update

All listed fields are optional for a patch; fields marked required must be present on creation.
All types additionally accept an optional client `ref` outside `data`. Only update accepts item `id`.

| Type | Required on creation | Other accepted fields |
| --- | --- | --- |
| `destination` | city_id, start_day, end_day | — |
| `accommodation` | name, start_day, end_day | link, address, note, cost |
| `transfer` | transport_mode, departure_city_id, arrival_city_id, day_index, departure_time, arrival_time | note, vessel_number, carrier, departure_station, arrival_station, cost |
| `activity` | name, day_index | priority, link, address, description, position, cost |
| `note` | title | text, position |
| `day_expense` | name, day_index | link, position, cost |
| `expense` | cost | name |

Transfer transport modes: flight, train, bus, car, taxi, boat. Times accept `HH:MM`, `HH:MM:SS`, or
ISO UTC datetimes. The underlying application anchors clock-only times; v1 does not infer time zones.
Use explicit UTC datetimes when an overnight arrival must be represented. End day cannot precede
start day. All city IDs must exist. Costs update the parent's existing expense instead of creating
a second one. Standalone expense operations cannot target a linked expense or category expense;
edit the parent cost instead. Category budgets, actual-spending management, and food settings are
outside v1's write surface.

## Tool 6: delete_trip_items

Scope: `travel:write`. Mutating, destructive, idempotent via receipt, closed-world.

Required arguments: `request_id`, `trip_id`, `expected_revision`, and `items` containing 1–100
`{type, id}` objects. Allowed types are the seven types above. Optional `dry_run` defaults to false.
Deletes selected records and applies existing database cascade behavior to linked expenses. Any
missing or foreign item causes the entire batch to roll back. Cannot delete a trip, change sharing,
or manage participants. Removing the trip itself is intentionally left to the existing website.

## Write receipts, revisions, previews, and errors

A successful write returns only:

```json
{"trip_id":"uuid","url":"https://YOUR_HOST/trips/trip-slug","revision":"sha256","results":[{"index":0,"type":"activity","id":42,"ref":"museum"}]}
```

`index` is the input operation's zero-based index. `ref` is null when absent. No full itinerary echo
or repeated generated prose. The URL uses the current slug after metadata changes.

`request_id` is unique per connected user across all three write tools. A durable fingerprint binds
it to the tool and exact decoded arguments. Identical retries return the stored result before checking
the now-stale revision. Reusing the key with a different payload yields `idempotency_conflict`. Failed
writes and previews do not consume the key; reuse after a changed payload is nevertheless discouraged.
Receipt keys have no automatic expiry in v1. JSON object key order does not affect the fingerprint.

The revision hashes the full serialized trip metadata and supported itinerary records, independent
of read projections. Existing participant authorization is checked separately. MCP writes lock the
user for retry serialization and the target trip for the revision check and mutation. This serializes
competing MCP writers; browser writers retain existing locking behavior, so the revision is a
precondition rather than a global collaboration lock across every legacy writer.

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

## Example: create a whole itinerary

First resolve all required cities with `search_cities({"queries":["Kyoto"]})`. Use the real returned
ID instead of the illustrative ID below.

```json
{
  "request_id": "kyoto-family-2027-01",
  "trip": {"name":"Kyoto with the family","start_date":"2027-04-04","end_date":"2027-04-06","people_count":4,"currency":"JPY"},
  "items": [
    {"type":"destination","data":{"city_id":123,"start_day":0,"end_day":2}},
    {"type":"activity","ref":"first-morning","data":{"name":"Explore the neighbourhood","day_index":0,"priority":2,"description":"A gentle arrival-day walk; allow breaks for the children."}},
    {"type":"note","data":{"title":"Planning assumptions","text":"<p>Relaxed pace, public transport, and an afternoon rest.</p>"}}
  ]
}
```

To add a cuisine note later, read with `get_trip({"trip_id":"...","sections":["destinations","notes"],"detail":"full"})`,
then pass its revision to `update_trip` with all note additions/patches in one `items` list.

## Server instructions and custom MCP connection

The initialization response includes shared planning guidance in `instructions`: efficient reads and
batched writes, family constraints, guide imports and source handling, trip-wide HTML notes, day and
cost conventions, and bounded retry behavior. Tool schemas carry operation-specific details.
The custom MCP connection supplies the tools and instructions together; no separate skills, plugin
manifest, or packaging/build step is required.

1. Apply migrations with `mix ecto.migrate` in the target environment.
2. Set the normal production `PHX_HOST`/scheme/port so the canonical endpoint is its public HTTPS URL.
3. Create a custom MCP connection in ChatGPT using `https://YOUR_HOST/mcp`, OAuth, provided client
   ID `hamster-travel`, public token method `none`, and scopes `travel:read travel:write`.
4. Confirm the exact callback URI shown by ChatGPT matches the configured stable callback. If it differs,
   add that exact URI to `MCP_REDIRECT_URIS` and redeploy; never use wildcard callbacks.
   No wildcard callbacks, API keys, or website passwords are placed in the plugin.
5. Log into Hamster Travel in the OAuth flow and allow the requested access.
6. Install the custom plugin created by ChatGPT, then verify initialization (including server
   instructions), tool discovery, a read, and a disposable private-trip write in a real conversation.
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
outside the ChatGPT conversation, rather than wrapping a second model call in a misleading MCP tool.

## Primary references consulted

- [OpenAI: Build an MCP server](https://developers.openai.com/plugins/build/mcp-server)
- [OpenAI: Authentication](https://developers.openai.com/plugins/build/auth)
- [OpenAI: Add a custom MCP server](https://developers.openai.com/api/docs/guides/custom-mcp-server)
- [MCP 2025-11-25 transport specification](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports)
- [MCP 2025-11-25 authorization specification](https://modelcontextprotocol.io/specification/2025-11-25/basic/authorization)

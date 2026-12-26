# Planning on a map

Status: implemented locally, 25 December 2026. The clickable mockup remains the design reference.
The Activities tab defaults to its existing list layout; Plan as map opens the map planner.

Mockup: [design/map-planning](../../design/map-planning/README.md).
Local preview: <http://localhost:4173/>.

## Product decisions

Activities has a **Plan as list / Plan as map** selector. The existing all-days list remains the app's
default and retains its exact layout, inline forms, details, priorities, costs, ordering and per-day add
controls. Opening map mode defaults to **All days**. The design prototype opens map mode directly for review.

The map takes most of the available screen. A left sidebar contains the activity list for one selected
day, with previous/next arrows and a day dropdown. The map has a separate scope selector at its top:
**All days**, **By city**, **One day**. Changing the sidebar day while viewing All days keeps the whole
trip visible. This lets a traveler plan one day with surrounding trip context.

Coordinates remain optional for activities, hotels and transfer endpoints. All existing freeform inputs
remain usable. Items with no coordinates stay in their ordinary lists and forms. A missing point never
blocks saving. Map placement can be added as part of this feature; manual-location checkboxes and
latitude/longitude form inputs are excluded from the UI.

Walking and driving are the initial routing modes. Public transport is optional future work.

## Map scopes and navigation

| Scope | Activities | Transfer stations | Hotels | Sidebar |
| --- | --- | --- | --- | --- |
| All days — default | All trip days, using a stable color per day | Located endpoints in trip destination cities, in one dedicated station color | All located trip hotels | One day, selected using arrows or dropdown |
| By city | All days assigned to the selected destination city | Endpoints associated with that city, in the same station color | Hotels corresponding to the city stay | Day picker contains that city's days |
| One day | Only the selected day's activities, retaining their day color | Hidden | Hotels relevant to the selected date | The sidebar day picker controls the map |

- City choices come from the trip's saved destinations. Group trip days using their destination ranges;
  avoid inferring cities from coordinates or parsing freeform addresses. Days can belong to multiple
  destination cities during travel between cities.
- Station pins require an endpoint city that belongs to a saved destination within the trip's dates.
  Apply this rule to airports, railway/bus stations, ports and freeform transfer endpoints. Home-side
  departure and return endpoints outside these destination cities stay outside the map. Destination-side
  airports retain their endpoint city's association even when their coordinates lie beyond the city center.
- By city shows destination cities as a row of tabs styled like the scope selector. Highlight the selected
  city. At narrow widths, place city tabs on their own row with horizontal scrolling for longer lists.
- When selecting a city, preserve the current sidebar day if it belongs to that city; otherwise select
  the first matching day. Empty activity days remain selectable when the trip includes that city/date.
- The sidebar's arrows stop at the first and last available day and become disabled there.
- One day uses the sidebar's day dropdown and arrows as its only day selector. Selecting One day keeps
  the current sidebar day; changing that day immediately updates the map.
- Changing the sidebar day in All days or By city keeps the map scope and camera, and changes the active
  day's highlighted activity and route. One day follows the selected day and fits its locations.
- Selecting an activity pin from another visible day switches the sidebar to that day and selects the
  activity. Selecting a sidebar activity highlights its marker. Activity cards keep one compact view;
  selection preserves their content and height. Descriptions stay outside map cards.
- Opening the map, changing scope/city or resizing automatically fits the visible activities and hotels.
  Transfer stations keep their pins and have no influence on automatic bounds or zoom. When activities
  and hotels have no coordinates, use destination city centers for the initial view.
- The explicit Fit button includes every visible pin, including transfer stations, so travelers can choose
  to see the full extent. Editing an expense or receiving a routing result preserves the user's camera.
- Edit, place/move pin and delete actions use icon buttons in a column on the card's right edge, in that
  order. Keep all three available without expanding or selecting the activity. Deletion asks for confirmation.
- Editable activities have compact filled triangle controls stacked below the stop number for reordering
  within their day. Keep these controls visible on every editable activity card. Show up when an earlier
  stop exists and down when a later stop exists; a sole activity has no ordering arrows.
- Keep day colors stable when changing scope, selecting a city, editing activities or reopening the view.
  Colors belong to trip day indices. They retain their meaning across all three scopes.

## Pins and map presentation

Activity pins use each day's color and the activity's saved order within that day. In overview modes,
show a short day/stop label such as `2.3`. In One day, show the ordinary stop number. The sidebar, legend,
accessible names and popup identify the day in text, so color carries an additional visual cue.

Hotels use a hotel icon and a dedicated rose color. Transfer stations use a station icon and a dedicated
slate color. These colors remain constant across days and cities. Different marker shapes help distinguish
activities from supporting locations. A compact legend identifies the visible days, hotels and stations.

Hotel day relevance includes check-in and same-city checkout dates, supporting arrival and luggage collection.
The map's date relevance is a presentation rule; existing inclusive hotel-night storage and nightly cost
calculation remain unchanged. In a city overview, use the hotel's stay/destination context and available
location metadata. A stay spanning a city change can appear in both relevant city contexts when its
association is ambiguous; preserve its point and dates.

A transfer station popup shows its name, city and relevant transfer information. Preserve the existing
name-only transfer UI: station addresses remain absent. Repeated station references with the same name and coordinates share a marker. Hotels retain their stay
identity and show check-in/checkout dates. Coincident points remain individually selectable: the renderer
offsets overlapping marker buttons and draws a short leader to each original coordinate. Stored coordinates
remain unchanged. Activity selection is also available from the sidebar; the Move pin action places a point
precisely when overlapping markers prevent dragging.

Hotels and transfers provide context on the map. Each active day's route starts at its hotel, follows the
ordered activities, and returns to the hotel. Hotel endpoints appear before and after the activity list
as hotel names and icons, with the usual walking/driving controls on their route legs. Walking is the
default; each hotel connection's mode is saved independently. They are derived route endpoints and keep activity numbering and
activity records intact. Transfer stations remain contextual pins.

Use the current night's hotel for both ends of the route, including hotel-change days. A checkout hotel
can frame a day when its destination continues into that day, or destination data is missing. When the
itinerary moves to a different city, exclude the previous hotel's checkout from the day/city pins and route.
Prefer a booked night over a checkout. If bookings overlap, use the most recently started stay, with
record ID as a deterministic tie breaker. Preserve optional locations: a hotel or activity without
coordinates produces a route gap. Empty activity days have no hotel-to-hotel route.
Days without a relevant hotel keep their ordinary activity route. Showing several routes for every visible day would clutter the overview, so render the active day's route. The selected
day's color identifies it; line style and the per-leg controls communicate transport mode.

## Existing data and application integration

The location prerequisites are already implemented:

| Entity | Existing location association | Map use |
| --- | --- | --- |
| Activity | `activity.location` | Optional address and coordinate pair |
| Hotel | `accommodation.location` | Optional hotel point and address |
| Transfer | `departure_location`, `arrival_location` | Optional station points, station names and endpoint city IDs |

`Planning.Location` owns the shared location schema. Place search/autocomplete already supports activity,
hotel and station entry. MCP also accepts optional location snapshots and can find places. Reuse these
inputs, associations and context APIs. This feature needs no new activity/hotel/transfer coordinate fields
and no geocoding backfill. Opening a map produces no automatic place-search requests for old freeform data.

The current `ShowTrip`, `DayProjection`, activity CRUD/order/move operations, normalized location
associations and PubSub events remain authoritative. List mode keeps its current component tree. Add a
separate map LiveComponent and lazy JavaScript hook with view-scoped form and DOM IDs. Activity creation
and editing replace the map panel with the full activity form while retaining the day sidebar. Use the
panel's available width to lay out fields and description. Save and Cancel restore the map's scope and
camera; preserve the mounted map instance while the form is open. Reuse the app's
Mapbox GL integration and theme. The prototype uses locally bundled map tiles for review.

A map projection should return all visible day groups, their colors and ordered activities, contextual
hotel/station pins, the active sidebar day and its directed route legs. Each marker carries a stable typed
identity and references to its owning records. Load location associations through the existing context
preloads. The view and hook consume a projection with the data needed for display.

Implementation modules and context surface:

- `Planning.ActivityMap`: map projection for scope, city and active day; routes derived from activity order.
- `Planning.ActivityRoutePreference`: optional saved mode for a directed activity pair.
- `HamsterTravelWeb.Planning.ActivityMap`: sidebar, filter state, forms and authorized map events.
- `assets/js/activity_map.js`: map canvas, camera, markers, selection, point placement and routing.

## Routes

Build legs from the complete saved sequence before checking coordinate availability. For `[A, B, C]`,
retain `A → B` and `B → C`. If B has no point, show those legs as missing a location. Marker numbering
continues to reflect the full order. Routing through `A → C` would discard an intended stop.

An optional preference records `(trip_id, from_activity_id, to_activity_id, mode)`. Missing preference
means walking. Retain the identity of the directed pair when activities are reordered or moved. Delete
its preferences when an endpoint is removed. Copy preferences by remapping activity IDs when copying a trip.
Route geometry, distance and duration are derived provider responses and stay outside entity records.

The map uses the existing public `MAPBOX_ACCESS_TOKEN` and Mapbox GL. Street maps use
`mapbox://styles/mapbox/streets-v12`; a `:mapbox, :planning_style_url` application setting can override it.
The browser requests Mapbox Directions v5 (`mapbox/walking` or `mapbox/driving`) for the active day's legs,
with at most three requests in flight and a ten-second timeout. Keep the public token's URL restrictions
configured for the deployed app. Base maps and Directions requests use the Mapbox account's quota.
Route geometry, distances and durations are cached only in the mounted browser hook's memory.

The additive migrations create `activity_route_preferences` and `hotel_route_preferences`. Existing activity, hotel, transfer and location
records retain their current structure. Trip copy and tombstone restore remap route endpoint IDs. The
development-data export/import scripts include route preferences and their reviewed schema lock.

Routing statuses cover loading, ready, missing location, unreachable and provider failure. Preserve pins,
forms and the activity list while routes load or fail. Treat disconnected/missing endpoints as gaps and
show concise messages beside affected legs. The prototype's schematic lines and times are illustrative.

Only route the active sidebar day. Request routes when map mode is connected and ready, with a small
concurrency limit. Reuse unchanged results where provider rules permit. Cancel obsolete work and reject
late results using scope/day/pair/input fingerprints. Changes to coordinates, mode or adjacency invalidate
the affected legs. Renames, descriptions and price edits preserve route results. Panning and selecting a
marker produce no routing requests.

## LiveView and browser state

URL state:

```text
/trips/:slug?tab=activities&view=map&scope=all&day=1
/trips/:slug?tab=activities&view=map&scope=city&city_id=123&day=2
/trips/:slug?tab=activities&view=map&scope=day&day=3
```

URL days are one-based; internal day indices are zero-based. Omitted map scope means All days. Invalid
scope/city/day values fall back to a valid state. Preserve return navigation parameters. Entering ordinary
Activities without `view=map` renders the existing list. View switching and URL changes preserve unsaved
form drafts through explicit Save/Cancel handling.

LiveView owns the controls, sidebar, forms and permissions. The hook owns an ignored map canvas and receives
an updated snapshot from the LiveComponent, including on reconnect. Update marker and route sources without reconstructing the
map. Resize it when its panel changes size. Follow the existing app theme and offline read-only behavior.
Remove listeners, popups, observers and the map instance when leaving the map component.

All location edits use existing authorized Planning writes. Recheck trip access and source IDs for every
mutation. Reuse existing notifications so list edits, MCP changes and other participants update the map.
Keep text-only saves available when providers fail. SDK/token/WebGL failures leave the list view usable.

At narrow widths, put the map above the day sidebar. All scope selectors, the city tabs, the sidebar day dropdown and
arrows, marker actions and equivalent list actions remain reachable by keyboard and touch. Provide focus
return for popups/forms, text alternatives for marker colors and readable long names. Review both themes.

## Implementation sequence

1. Build the scope/day projection from the existing location associations; test activities, hotel stay
   dates and transfer endpoint cities, including unlocated items and days shared by cities.
2. Add the map view, default All days, stable day colors, sidebar day navigation, city/day scopes, contextual
   hotel/station pins and linked selection. Preserve the existing list and shared forms.
3. Add optional point placement and movement through the existing location structure, with draft/save/cancel
   behavior and current permission checks.
4. Add walking/driving route preferences and asynchronous routing for the active sidebar day.
5. Verify existing list workflows, map scopes, read-only/offline behavior, collaboration and mobile layout,
   then enable the feature after configuration and provider checks.

The implementation is available in the development app. Commit, push and deployment are separate actions.
The existing deployment service applies the additive migration when this change is deployed.

## Acceptance checks

- Opening map view shows every located trip activity with its stable day color, plus located hotels and stations.
- Sidebar arrows and dropdown change its day while All days remains visible.
- By city shows the chosen city's day groups, hotels and station endpoints; changing cities updates the sidebar.
- One day synchronizes the map and sidebar and hides station pins; relevant hotel pins remain visible.
- Hotel check-in/checkout boundaries, repeated stations and coincident points are handled explicitly.
- Selecting another day's marker selects the corresponding sidebar activity without narrowing the overview.
- Add/edit/move/delete, freeform saves and missing coordinates retain existing behavior.
- Route gaps, mode changes, late results and provider failures never replace saved user data.
- The original list retains its exact layout and controls. Desktop/mobile, keyboard/touch, light/dark and
  long-name cases pass review.

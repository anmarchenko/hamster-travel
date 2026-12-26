# Planning on map — design reference

Restored from the saved reference and revised on 25 December 2026. The accepted Hamster Travel layout
remains the foundation: the original list view, a large map and an editable activity sidebar.

[Design and technical notes](../../docs/plans/map-planning.md).

From the repository root:

```bash
python3 -m http.server 4173 --bind 127.0.0.1 --directory design/map-planning
```

Open <http://localhost:4173/>. The HTML also works as a standalone local file.

The prototype opens **Plan as map → All days** for review. The production app's default list remains
unchanged. Try:

- All days: activity pins for every day have stable day colors and day/stop numbers. Hotel and station
  pins use distinct icons and constant colors.
- Sidebar arrows and day dropdown: edit one day while keeping the whole trip on the map.
- By city: choose Paris or Neuilly-sur-Seine to see that city's days, hotel and transfer stations.
- One day: select a day and see its activities and relevant hotel pins. Station pins are hidden.
- Select another day's activity marker to switch the sidebar to its day without narrowing the overview.
- Open hotel/station pins, add/edit activities, adjust individual route modes, or place/move a point.
- Switch to Plan as list to see the original all-days layout and inline editing.
- Pan, zoom, Fit, expand the planner, and toggle the theme.

Sample activities, hotels, transfers, prices, coordinates and routes are for design review. The Paris and
Neuilly-sur-Seine example demonstrates two city groups. The active sidebar day's route is shown; the overview
retains other days' pins. Walking and driving are the initial production modes; public transport remains
an optional future capability in the reference.

Edits stay in browser storage under `hamster-map-design-v2` and never reach the application database.
Use Design prototype → Reset sample trip to restore the seed. No Phoenix routes, production models or
real trip records are changed. There are no external runtime dependencies or routing/geocoding requests.

`reference.sha256` fingerprints the current HTML, CSS, JavaScript and bundled tiles. Verify from this
directory with `sha256sum --check reference.sha256`. The original reference remains preserved in the stash.

The locally bundled map tiles are from OpenStreetMap, © OpenStreetMap contributors, under ODbL:
<https://www.openstreetmap.org/copyright>. Attribution remains visible. This fixed map area supports the
design review; production uses the application's map integration.

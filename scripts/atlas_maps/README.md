# Discovery maps

Run from the repository root with Python 3.13, uv and curl. Phoenix serves the
finished maps from the release. All downloads happen during map generation.

```bash
cache="$(mktemp -d)"
uv run --python 3.13 scripts/atlas_maps/terrain.py "$cache"
```

Each code returned by `Geo.list_country_iso_codes/0` has a map and illustrated
landmark spreads. Keep the two sets in sync when the catalogue changes.
For editorial updates, work in groups of up to ten countries.

Use `--only AD AE` to redraw selected terrain plates. The command still
rebuilds the point index for every book. For label edits, keep that cache directory and append `--labels-only` to the
second command. Use a fresh cache when updating source data, camera settings or
map resolution. Inspect the result before committing changes. The script writes
`priv/atlas/discovery.json` and the WebP files in `priv/static/images/atlas/discovery/`.
The SVG vignettes are original drawings maintained separately.

## Cartography

Each map uses an azimuthal equidistant projection centered on the longitude
and latitude in `PLATES`. The 920 × 640 drawing is rendered at 3× resolution.
The first 33 projections are in `terrain.py`. For subsequent maps, edit
`plates.csv` (centre, kilometres per drawing unit, terrain zoom, minimum
peak elevation in metres and optional west/south/east/north bounds).
Keep the scale bar and bilingual labels in `priv/atlas/plates.json` in sync.
The scale width equals the distance in kilometres divided by kilometres per
drawing unit. Each label supplies English, Russian, x, y, angle and kind.
Japan shows the main islands and a separate Ryukyu inset at a different scale.
American Samoa shows Tutuila and Aunuʻu with a separately scaled Manuʻa inset.
The Caribbean Netherlands shows Bonaire and Klein Bonaire on the main plate.
Saba and Sint Eustatius each have an inset at 42 metres per drawing unit.
The three municipalities have separate seats, shown with city markers.
The Cook Islands, Chile, Ecuador and the United States use `INSETS` for
Aitutaki, Rapa Nui, the Galápagos, Alaska and Hawaii. Each inset has a
local projection and a matching bar in `Discovery.inset_scales/1`.
Several archipelagos focus on a region, for example Pohnpei in Micronesia,
Tarawa in Kiribati, Majuro in the Marshall Islands, Funafuti in Tuvalu,
the Society Islands in French Polynesia and Kerguelen in the French Southern
and Antarctic Lands.
The maps omit some remote outlying islands. Only the featured country has
terrain shading. Adjacent mainland areas on coastal plates use a lighter wash. Tree and mountain symbols generalize
the landscape at printed scale. Glaciated areas show approximate extents.

* [Natural Earth 1:10m](https://www.naturalearthdata.com/downloads/10m-physical-vectors/)
  supplies boundaries, selected rivers and lakes, and glaciated areas.
  The map units layer separates overseas territories. The disputed areas
  layer supplies the Crimea polygon for Ukraine's internationally recognised
  border. The populated places layer supplies coordinates and population
  for city IDs with the `ne:` prefix.
* [geoBoundaries gbOpen](https://www.geoboundaries.org/) supplies the more
  detailed ADM0 outlines for AD and AG (Wikimedia, public domain) and AI,
  AS, AW, BL, BM and BQ (Sentinel-2 land cover, CC BY 4.0). The generator pins the snapshot
  and reprojects and rasterizes these boundaries.
  AX uses Finland’s ADM1 FI-01 and BH uses Bahrain’s ADM0 (OpenStreetMap, Wambacher, ODbL). BB uses the
  [Barbados outline](https://commons.wikimedia.org/wiki/File:Barbados_parishes_blank.png)
  by Golbez via gbOpen ADM0 (CC BY 2.5). Check the source and
  licence in the gbOpen API response when updating the snapshot.
  Additional ADM0 outlines come from Sentinel-2 land cover for FO, GG, GI,
  GU, IM, JE, KY, MS and PM (CC BY 4.0), OpenStreetMap via Wambacher
  for GD, LI, MC and SM (ODbL), and Wikimedia Commons for LC, MT and VA
  (public domain).
* [GSHHG 2.3.7](https://www.soest.hawaii.edu/pwessel/gshhg/) supplies
  full-resolution island shorelines for the `ISLANDS` and `OFFSHORE`
  windows. [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)
  supply coastline detail for CC, NC and NF and the Vatican street and building
  plan. The [French administrative boundaries API](https://geo.api.gouv.fr/decoupage-administratif/communes)
  supplies Saint-Martin's outline and the common border with Sint Maarten.
* [Mapzen Terrain Tiles](https://registry.opendata.aws/terrain-tiles/) supply
  relief shading and local high points. See the [provider credits](https://github.com/tilezen/joerd/blob/master/docs/attribution.md).
* [ESA WorldCover 2021 v200](https://zenodo.org/records/7254221), CC BY 4.0,
  supplies tree-cover overviews. The BES boundary includes only Bonaire and
  Klein Bonaire, so the generator traces Saba and Sint Eustatius from native
  10 m land-cover windows, excluding water and pixels without data.
  The same method supplies detailed coastlines for small islands and atolls.
* [GeoNames country files](https://download.geonames.org/export/dump/), CC BY 4.0,
  supply coordinates and population for the IDs in `places.csv`. Cities are
  a selection of major centres and regional destinations. The three dot sizes
  use thresholds of 50,000 and 500,000 inhabitants.

For an additional settlement, use an `@` key shared by both CSV files.
For a landmark without an accurate GeoNames record, leave its ID blank in
`places.csv` and add a sourced coordinate to `coordinates.csv`, keyed by
country and artwork. Some pins refer to a viewpoint or a point inside a
larger feature. Check the geography against the visitor guide and confirm
the longitude sign and Google Maps destination. Mapcarta coordinates
include [OpenStreetMap data](https://www.openstreetmap.org/copyright).

Choose label positions separately from the point coordinates. Verify park
markers against the [Japanese park directory](https://www.japan.travel/national-parks/),
[Hohe Tauern](https://hohetauern.at/en/) and [Þingvellir](https://www.thingvellir.is/en/).
They identify a place within each park. Keep the sources panel current when
adding layers. Inspect each guide at `/atlas/<ISO>?page=discovery`
in English and Russian at book width and enlarged. Check for collisions and
for lines crossing unrelated names, especially around bays and urban clusters.

## Illustrated sights

The original three maps feature six editorial picks each. For new maps,
include all landmarks in the book and share their artwork and notes. The `art` column in `places.csv`
identifies an original 120 × 84 SVG in `priv/static/images/atlas/discovery/sights/`
and a bilingual entry in `priv/atlas/sights.json`. The latter includes a visitor
guide from a tourism board, park or attraction. Review both descriptions
against that link when changing a sight. Use the GeoNames ID for the place,
and set label_x and label_y to the centre and baseline of its caption.
The illustration occupies the 114 × 80 area 19 units above the caption.

The wildlife vignettes are decorative. They depict [red-crowned cranes](https://www.japan.travel/en/spot/1868/),
[Alpine ibex](https://hohetauern.at/en/nature/fauna.html), a whale and an
[Atlantic puffin](https://www.visiticeland.com/article/meet-the-peculiar-puffins-in-iceland/).

The first batch adds the [Pyrenean chamois](https://visitandorra.com/content/dam/visitandorra/en/assets/documents/cfs/itinerary/hiking-trail-cami-d-aixas/cami-aixas-eng.pdf),
[Arabian oryx](https://visitabudhabi.ae/where-to-go/islands/sir-bani-yas-island),
[snow leopard](https://cdn.wcs.org/2016/05/23/p3lna74wo_BigCats_Prog_Rpt1605.pdf#page=17),
[hawksbill turtle](https://www.jbhp.org/about),
[Zenaida dove](https://www.gov.ai/document/dyc/Culture_Policy_for_Anguilla.pdf),
[Dalmatian pelican](https://ppnea.org/),
[brown bear](https://support.wwf.am/hy/causes/brown-bear/),
[giant sable antelope](https://www.unep.org/news-and-stories/story/un-environment-helps-conservationists-protect-endangered-angolan-antelopes),
[guanaco](https://www.argentina.gob.ar/node/474517) and
[Samoan flying fox](https://www.nps.gov/npsa/learn/nature/fruit-bats.htm).

The second batch shows the [red kangaroo](https://australian.museum/learn/animals/mammals/red-kangaroo/),
[Aruban burrowing owl](https://www.aruba.com/us/our-island/island-facts/wildlife),
[white-tailed eagle](https://visitaland.com/en/practical-info/sustainability/ten-sustainable-activities/),
[Karabakh horse](https://azerbaijan.travel/azerbaycan-haqqinda-maraqli-faktlar),
[brown bear](https://tourismbih.com/location/drina-canyon/),
[flying fish](https://www.visitbarbados.org/whats-in-a-town-oistins),
[Bengal tiger](https://www.unesco.org/en/articles/sundarbans),
[red deer](https://visitwallonia.com/en-gb/generate/pdf?source=https%3A%2F%2Fvisitwallonia.com%2Fen-gb%2Fcible%2Fexport%2Fpdf%3Fnids%5B%5D%3D3713#page=1),
[African elephant](https://www.unesco.org/en/mab/arly),
[white stork](https://bspb.org/en/activities/conservation-of-species/white-stork/).

The third batch features the [Arabian oryx](https://www.bahrain.com/en/mohammed-bin-zayed-natural-reserve),
[hippopotamus](https://tourisme.gov.bi/parcs-et-reserves/),
[West African lion](https://www.africanparks.org/the-parks/pendjari),
[sea turtle](https://www.saintbarth-tourisme.com/wp-content/uploads/2024/04/Uniquely-St-Barth.pdf#page=14),
[white-tailed tropicbird](https://www.gotobermuda.com/plan/inspiration/list/4-bermudas-most-amazing-birds),
[proboscis monkey](https://www.bruneitourism.com/wp-content/uploads/2025/03/Mini-Guide-Brochure_English.pdf#page=1),
[llama](https://www.fao.org/fileadmin/templates/mountain_partnership/doc/TCP_Andes/Diagnostico_monta%C3%B1as_de_Bolivia_11_noviembre_2013_borrador.pdf#page=29),
[American flamingo](https://bonaireisland.com/experiences/sightseeing/sites/gotomeer/),
[toco toucan](https://www.feel.visitbrasil.com/en/birdwatching-no-pantanal-2/) and
[queen conch](https://www.bahamas.com/plan-your-trip/things-to-do/franklyn-jolly-conch-shell-souvenirs).

## Landmark pages

The ordered lists in `priv/atlas/landmarks.json` determine the spreads after
the map. Each entry has a matching `art` key in `priv/atlas/sights.json` and an
SVG in the sights directory. The reader pairs consecutive entries. An unpaired
entry uses both leaves, including when a country has just one landmark.
The Discovery bookmark opens the first landmark spread if there is no map.

Choose places with a strong association with the country, a distinctive
landscape or national historical significance. Check the national tourism
office, the site operator or the UNESCO World Heritage Centre. Describe a
specific feature a visitor can see and verify the English and Russian copy
against the source. Keep a working link to that page in `sights.json`.
Changes to a shared note also appear in its map popup.

Use a specific Google Maps search in `query`, including the locality and
country. For a viewpoint, name the actual terrace or trail described in the
text. Check the destination and both languages on desktop and a small phone.
Turn the pages from the map, then use the Discovery bookmark to return.

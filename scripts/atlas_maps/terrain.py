"""Generate the Discovery basemaps. Run from repository root with a local cache directory."""
# /// script
# requires-python = ">=3.12"
# dependencies = ["numpy", "scipy", "rasterio", "shapely", "pyproj", "pyshp", "pillow"]
# ///
import argparse
import csv
import json
import random
import subprocess
import zipfile
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
from pathlib import Path

import numpy as np
import rasterio
import rasterio.features
import shapefile
from PIL import Image, ImageDraw
from pyproj import Proj
from scipy import ndimage as ndi
from shapely.geometry import box, shape
from shapely.ops import polygonize, unary_union

CACHE: Path
OUT = Path("priv/static/images/atlas/discovery")
# Central longitude, latitude, km per drawing unit and terrain zoom level.
PLATES = {"JP": (137.5, 37.85, 3.17, 7), "AT": (13.35, 47.65, .735, 9),
          "IS": (-19.1, 64.95, .775, 8),
          "AD": (1.594, 42.54, .052, 12), "AE": (54.05, 24.36, .76, 9),
          "AF": (67.5, 33.94, 1.99, 7), "AG": (-61.86, 17.326, .176, 11),
          "AI": (-63.05, 18.215, .042, 12), "AL": (20.18, 41.15, .635, 9),
          "AM": (45.02, 40.09, .53, 9), "AO": (17.7, -11.2, 2.92, 7),
          "AR": (-64, -38.45, 6.72, 6), "AS": (-170.71, -14.3, .058, 12),
          "AU": (134, -26.9, 7.08, 6), "AW": (-69.97, 12.52, .046, 12),
          "AX": (20.18, 60.19, .145, 10), "AZ": (47.74, 40.18, .77, 9),
          "BA": (17.65, 43.94, .59, 9), "BB": (-59.54, 13.19, .065, 12),
          "BD": (90.36, 23.7, 1.24, 8), "BE": (4.45, 50.49, .448, 9),
          "BF": (-1.6, 12.24, 1.3, 8), "BG": (25.5, 42.73, .86, 9),
          "BH": (50.586, 25.966, .163, 11), "BI": (29.92, -3.382, .475, 10),
          "BJ": (2.31, 9.327, 1.33, 8), "BL": (-62.835, 17.906, .014, 14),
          "BM": (-64.77, 32.321, .036, 13), "BN": (114.7, 4.565, .239, 11),
          "BO": (-63.44, -16.3, 2.92, 7), "BQ": (-68.309, 12.17, .066, 12),
          "BR": (-52, -14.04, 8.53, 6), "BS": (-76.26, 23.97, 1.295, 9)}
PEAKS = {"AT": 1450, "IS": 780, "JP": 750, "AD": 2450, "AE": 800,
         "AF": 3500, "AG": 290, "AI": 100, "AL": 1550, "AM": 2400,
         "AO": 1800, "AR": 2600, "AS": 380,
         "AU": 1150, "AW": 145, "AX": 160, "AZ": 2200, "BA": 1550,
         "BB": 285, "BD": 560, "BE": 625, "BF": 515, "BG": 1650,
         "BH": 95, "BI": 2300, "BJ": 520, "BL": 175, "BM": 60,
         "BN": 675, "BO": 4700, "BQ": 170, "BR": 1180, "BS": 58}
DETAILED = {"AS": "ASM", "AG": "ATG", "AI": "AIA", "AD": "AND", "AW": "ABW", "BB": "BRB",
            "BH": "BHR", "BL": "BLM", "BM": "BMU", "BQ": "BES",
            "FO": "FRO", "GD": "GRD", "GG": "GGY", "GI": "GIB", "GU": "GUM",
            "IM": "IMN", "JE": "JEY", "MS": "MSR", "KY": "CYM", "PM": "SPM", "LC": "LCA", "MT": "MLT",
            "LI": "LIE", "MC": "MCO", "SM": "SMR", "VA": "VAT"}
# Separate map units distinguish overseas territories from metropolitan countries.
UNITS = {}
with Path(__file__).with_name("plates.csv").open() as source:
    for row in csv.DictReader(source):
        code = row["iso"]
        PLATES[code] = (float(row["lon"]), float(row["lat"]), float(row["km"]), int(row["zoom"]))
        PEAKS[code] = int(row["peak"])
        UNITS[code] = tuple(float(row[k]) for k in ("west", "south", "east", "north") if row[k])

SNAPSHOT = "1c423398df24ddf6e730b116567d2181c9782778d0459c3f3b76ca2f9f12b6bc"
S = 3
W, H = 920*S, 640*S


def download(url, filename):
    target = CACHE / filename
    if not target.exists():
        temp = target.with_suffix(".part")
        subprocess.run(["curl", "-fsSL", "--retry", "3", "--retry-all-errors", "--max-time", "75", "-o", temp, url], check=True)
        temp.replace(target)
    return target


def layer(name):
    folder = "cultural" if name.startswith("admin_0_") or name == "populated_places" else "physical"
    file = f"ne_10m_{name}.zip"
    return shapefile.Reader(str(download(f"https://naturalearth.s3.amazonaws.com/10m_{folder}/{file}", file)))


# Geographic bounds, local projection and page frame for remote island groups.
INSETS = {
    "US": [((-179, 50.1, -129, 72), (-154, 63.5, 19.5), (22, 412, 229, 556)),
           ((-161, 18, -154, 23), (-157.4, 20.75, 4.65), (731, 471, 899, 608))],
    "CK": [((-159.9, -19, -159.55, -18.75), (-159.747, -18.88, .079), (625, 190, 885, 425))],
    "CL": [((-110, -28, -109, -27), (-109.35, -27.12, .19), (65, 165, 235, 305))],
    "EC": [((-93, -2, -89, 2), (-90.7, -.5, 1.65), (45, 202, 247, 390))],
}


def location(iso, lng, lat, inverse=False):
    lon0, lat0, km, _ = PLATES[iso]
    if iso in INSETS:
        main = project(lng, lat, inverse, lon0, lat0, km)
        for bounds, projection, frame in INSETS[iso]:
            a, b, c, d = frame if inverse else bounds
            x, y = np.asarray(lng), np.asarray(lat)
            inside = (a <= x) & (x <= c) & (b <= y) & (y <= d)
            left, top, right, bottom = frame
            local = project(lng, lat, inverse, *projection, (left+right)/2, (top+bottom)/2)
            main = tuple(np.where(inside, s, m) for s, m in zip(local, main))
        return main
    if iso == "BQ":
        # Bonaire is about 800 km from the two northern islands.
        right = np.asarray(lng) > (558 if inverse else -65)
        north = np.asarray(lat) < 374 if inverse else np.asarray(lat) > 17.57
        bonaire = project(lng, lat, inverse, lon0, lat0, km, 305, 324)
        saba = project(lng, lat, inverse, -63.238, 17.635, .042, 674, 252)
        statia = project(lng, lat, inverse, -62.984, 17.492, .042, 686, 490)
        return tuple(np.where(right, np.where(north, a, b), c) for a, b, c in zip(saba, statia, bonaire))
    # The Manuʻa group is some 100 km east of Tutuila, outside the main plate.
    if iso == "AS":
        inset = (np.asarray(lat) > 445) & (np.asarray(lng) > 579) if inverse else np.asarray(lng) > -170
        main = project(lng, lat, inverse, lon0, lat0, km)
        manua = project(lng, lat, inverse, -169.55, -14.21, .12, 734, 521)
        return tuple(np.where(inset, small, full) for small, full in zip(manua, main))
    return project(lng, lat, inverse, lon0, lat0, km)


def project(lng, lat, inverse, lon0, lat0, km, cx=460, cy=320):
    proj = Proj(proj="aeqd", lon_0=lon0, lat_0=lat0, ellps="WGS84", units="km")
    if inverse:
        return proj((lng-cx)*km, (cy-lat)*km, inverse=True)
    x, y = proj(lng, lat)
    return cx+np.asarray(x)/km, cy-np.asarray(y)/km


def terrain_tile(key):
    z, x, y = key
    url = f"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
    tile = download(url, f"terrain-{z}-{x}-{y}.png")
    r, g, b = np.asarray(Image.open(tile), dtype=np.float32).transpose(2, 0, 1)
    return r*256 + g + b/256 - 32768


def worldcover(tile):
    return (f"https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/"
            f"ESA_WorldCover_10m_2021_v200_{tile}_Map.tif")


@lru_cache(maxsize=1)
def worldcover_index():
    url = "https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/esa_worldcover_grid.geojson"
    grid = json.loads(download(url, "grid.json").read_text())
    return {f["properties"]["ll_tile"] for f in grid["features"]}


def vegetation(key):
    x, y = key
    tile = f"{'S' if y < 0 else 'N'}{abs(y):02}{'W' if x < 0 else 'E'}{abs(x):03}"
    path = CACHE / f"trees-{tile}.npy"
    if not path.exists():
        if tile not in worldcover_index():
            # WorldCover omits some remote islands. Leave their tree symbols out.
            return np.zeros((1125, 1125), dtype="f")
        with rasterio.open(worldcover(tile)) as f:
            data = f.read(1, out_shape=(1125, 1125))
            np.save(path, ndi.gaussian_filter((data == 10).astype('f'), 3))
    return np.load(path)


def sample(iso, mask):
    """Sample terrain and tree cover only within national boundaries."""
    y, x = np.where(mask)
    lon, lat = location(iso, x/S, y/S, inverse=True)
    z = PLATES[iso][3]
    tx = (lon+180)/360 * 2**z
    ty = (1-np.arcsinh(np.tan(np.deg2rad(lat)))/np.pi)*2**(z-1)
    terrain = np.zeros_like(mask, dtype='f')
    trees = np.zeros_like(terrain)
    worldcover_index()
    with ThreadPoolExecutor(max_workers=5) as pool:
        # A zoom-15 row index can exceed 10,000 even at middle latitudes.
        stride = 2**z
        ids = np.floor(tx).astype(int)*stride + np.floor(ty).astype(int)
        tiles = [(z, i//stride, i%stride) for i in np.unique(ids)]
        for (_, a, b), data in zip(tiles, pool.map(terrain_tile, tiles)):
            idx = ids == a*stride+b
            coords = ((ty[idx]-b)*256-.5, (tx[idx]-a)*256-.5)
            terrain[y[idx], x[idx]] = ndi.map_coordinates(data, coords, order=1, mode='nearest')
        ids = np.floor(lon/3).astype(int)*10000 + (np.floor(lat/3).astype(int) + 100)
        tiles = [(3*(i//10000), 3*(i%10000-100)) for i in np.unique(ids)]
        for (a, b), data in zip(tiles, pool.map(vegetation, tiles)):
            idx = ids == (a//3)*10000+(b//3)+100
            coords = ((b+3-lat[idx])*375-.5, (lon[idx]-a)*375-.5)
            trees[y[idx], x[idx]] = ndi.map_coordinates(data, coords, order=1, mode='nearest')
    return terrain, trees


def islands(tile, bounds):
    """Trace land in a small WorldCover window at native resolution."""
    with rasterio.open(worldcover(tile)) as f:
        window = f.window(*bounds)
        cover = f.read(1, window=window)
        land_mask = (cover != 0) & (cover != 80)
        # Join the land classes before tracing the coast.
        regions = rasterio.features.shapes(land_mask.astype("uint8"), mask=land_mask,
                                           transform=f.window_transform(window))
        return [shape(poly) for poly, _ in regions]


def island(tile, bounds):
    return max(islands(tile, bounds), key=lambda geom: geom.area).simplify(.00012)


def shoreline(tile, bounds):
    pieces = islands(tile, bounds)
    return unary_union([p.buffer(0) for p in pieces if p.area > 0.0000008]).simplify(.00009)


def unit_code(record):
    if record.GU_A3 in {"NJM", "PMD", "PAZ", "KAB", "BRI"}:
        return None
    if record.GU_A3 in {"CYN", "CNM", "WSB", "ESB"}:
        return "CY"
    if record.GU_A3 == "SOL":
        return "SO"
    return record.ISO_A2_EH


# Small islands with incomplete shorelines at Natural Earth scale.
COASTS = {"CC": "96.805,-12.22,96.93,-12.07", "NF": "167.891,-29.085,167.995,-28.985"}

# Isolated islands only. GSHHG shorelines carry no political boundaries.
ISLANDS = {
    "WF": (-178.35, -14.45, -176.1, -13.1),
    "VG": (-64.79, 18.30, -64.23, 18.79),
    "TK": (-172.65, -9.6, -171, -8.4),
    "KI": (172.8, 1.27, 173.24, 1.68),
    "KN": (-62.9, 17.08, -62.49, 17.43),
    "IO": (72.25, -7.55, 72.59, -7.1),
    "CK": (-159.87, -21.30, -159.68, -21.17),
    "CX": (105.45, -10.6, 105.83, -10.3),
    "DM": (-61.6, 15.1, -61.2, 15.7),
    "FM": (157.85, 6.62, 158.43, 7.12),
}
OFFSHORE = {
    "DJ": (43.12, 11.67, 43.25, 11.8),
    "GF": (-52.62, 5.25, -52.55, 5.31),
    "GN": (-13.86, 9.4, -13.72, 9.56),
    "TH": (98.74, 7.64, 98.81, 7.71),
    "VC": (-61.42, 12.52, -61.31, 12.68),
    "VE": (-66.98, 11.74, -66.5, 12.02),
    "VI": (-64.65, 17.76, -64.58, 17.81),
}


def shorelines(iso):
    source = "https://www.soest.hawaii.edu/pwessel/gshhg/gshhg-shp-2.3.7.zip"
    stem = "GSHHS_shp/f/GSHHS_f_L1"
    if not (CACHE / (stem + ".shp")).exists():
        with zipfile.ZipFile(download(source, "gshhg.zip")) as archive:
            for ext in [".shp", ".shx", ".dbf"]:
                archive.extract(stem + ext, CACHE)
    areas = [OFFSHORE.get(iso) or ISLANDS[iso]] + [bounds for bounds, _, _ in INSETS.get(iso, [])]
    with shapefile.Reader(str(CACHE / (stem + ".shp"))) as layer:
        return unary_union([shape(record).buffer(0) for bounds in areas
                            for record in layer.iterShapes(bbox=bounds) if box(*bounds).contains(box(*record.bbox))])


def osm_ways(iso, bounds=None):
    url = "https://api.openstreetmap.org/api/0.6/map?bbox=" + (bounds or COASTS[iso])
    data = ET.parse(download(url, iso + ".osm"))
    nodes = {n.get("id"): (float(n.get("lon")), float(n.get("lat"))) for n in data.findall("node")}
    for way in data.findall("way"):
        yield ({t.get("k"): t.get("v") for t in way.findall("tag")},
               [nodes[n.get("ref")] for n in way.findall("nd")])


def coastline(iso, bounds=None):
    ways = [pts for tags, pts in osm_ways(iso, bounds) if tags.get("natural") == "coastline"]
    return unary_union(list(polygonize(ways)))


def vatican_plan(img, mask):
    plan = img.copy()
    pen = ImageDraw.Draw(plan, "RGBA")
    for tags, points in osm_ways("VA", "12.444,41.897,12.46,41.91"):
        if not ({"building", "highway", "leisure"} & tags.keys()):
            continue
        xy = [tuple(p) for p in np.column_stack(location("VA", *zip(*points))) * S]
        if tags.get("highway"):
            pen.line(xy, "#fff3c9be", width=2*S)
        elif points[0] == points[-1]:
            if "building" in tags:
                pen.polygon(xy, "#bc886c93", "#77432790", width=S)
            elif tags.get("leisure") in {"garden", "park"}:
                pen.polygon(xy, "#71945085")
    img.paste(plan, mask=Image.fromarray(mask))


@lru_cache(maxsize=8)
def land(iso):
    if iso == "YT":
        return shoreline("S15E045", (45.01, -13.04, 45.34, -12.59))
    if iso == "PW":
        return shoreline("N06E132", (134.05, 6.85, 134.75, 7.8))
    if iso == "SC":
        return shoreline("S06E054", (55.18, -4.85, 55.96, -4.12))
    if iso == "TV":
        return shoreline("S09E177", (178.95, -8.68, 179.31, -8.35))
    if iso == "TC":
        return shoreline("N21W075", (-72.55, 21.23, -72, 22.05)).union(
            shoreline("N21W072", (-72, 21.23, -71.07, 22.05)))
    if iso == "SG":
        return island("N00E102", (103.56, 1.21, 104.05, 1.49))
    if iso == "SH":
        return island("S18W006", (-5.85, -16.12, -5.58, -15.85))
    if iso == "NR":
        return island("S03E165", (166.88, -.57, 166.98, -.47))
    if iso == "NU":
        return island("S21W171", (-170, -19.3, -169.7, -18.9))
    if iso == "PN":
        return island("S27W132", (-130.13, -25.10, -130.07, -25.04))
    if iso == "MF":
        url = "https://geo.api.gouv.fr/communes/97801?format=geojson&geometry=contour"
        return shape(json.loads(download(url, "MF.geojson").read_text())["geometry"])
    if iso == "SX":
        # Follow the French boundary across the shared island and preserve the lagoon.
        coast = shoreline("N18W066", (-63.19, 18, -63, 18.14))
        south = coast.difference(land("MF"))
        return unary_union([p for p in south.geoms if p.centroid.y < 18.064])
    if iso == "MP":
        return shoreline("N15E144", (145.52, 15, 145.88, 15.32)).union(
            shoreline("N12E144", (145.52, 14.89, 145.72, 15)))
    if iso == "MQ":
        return shoreline("N12W063", (-61.3, 14.35, -60.75, 14.92))
    if iso == "MV":
        return shoreline("N03E072", (72.63, 3.42, 73.68, 4.45))
    if iso == "MH":
        return shoreline("N06E171", (171.01, 7.03, 171.41, 7.26))
    if iso in ISLANDS:
        return shorelines(iso)
    if iso in COASTS:
        return coastline(iso)
    if iso in {"EH", "MA"}:
        # Natural Earth splits Western Sahara at the berm. The atlas has a
        # separate book for the entire territory south of its northern limit.
        with layer("admin_0_map_units") as units:
            geom = unary_union([shape(r.shape) for r in units.iterShapeRecords()
                                if unit_code(r.record) in {"EH", "MA"}])
        return geom.intersection(box(*UNITS[iso]))
    if iso in UNITS and iso not in DETAILED:
        with layer("admin_0_map_units") as units:
            geom = unary_union([shape(r.shape) for r in units.iterShapeRecords() if unit_code(r.record) == iso])
        if iso in {"UA", "RU"}:
            # Use Ukraine's internationally recognised boundary on both plates.
            with layer("admin_0_disputed_areas") as disputed:
                crimea = next(shape(r.shape) for r in disputed.iterShapeRecords() if r.record.NAME == "Crimea")
            geom = geom.union(crimea) if iso == "UA" else geom.difference(crimea)
        if iso == "PA":
            geom = geom.union(shoreline("N09W081", (-78.95, 9.51, -78.8, 9.62)))
        if iso == "NC":
            geom = geom.union(coastline("NC", "166.462,-22.483,166.472,-22.471"))
        if iso in OFFSHORE:
            geom = geom.union(shorelines(iso))
        if not UNITS[iso]:
            return geom
        areas = [box(*UNITS[iso])] + [box(*bounds) for bounds, _, _ in INSETS.get(iso, [])]
        return geom.intersection(unary_union(areas))

    if iso == "AX":
        url = (f"https://www.geoboundaries.org/data/snapshots/{SNAPSHOT}/gbOpen/"
               "FIN/ADM1/geoBoundaries-FIN-ADM1.geojson")
        data = json.loads(download(url, "FIN.geojson").read_text())
        return next(shape(f["geometry"]) for f in data["features"] if f["properties"]["shapeISO"] == "FI-01")
    if iso in DETAILED:
        key = DETAILED[iso]
        url = (f"https://www.geoboundaries.org/data/snapshots/{SNAPSHOT}/gbOpen/"
               f"{key}/ADM0/geoBoundaries-{key}-ADM0.geojson")
        data = json.loads(download(url, key+".geojson").read_text())
        geom = shape(data["features"][0]["geometry"])
        if UNITS.get(iso):
            return geom.intersection(box(*UNITS[iso]))
        if iso == "BQ":
            # The gbOpen BES outline covers only Bonaire and Klein Bonaire.
            saba = island("N15W066", (-63.28, 17.60, -63.20, 17.66))
            statia = island("N15W063", (-63.0, 17.45, -62.93, 17.54))
            return geom.union(saba).union(statia)
        return geom
    with layer("admin_0_countries") as f:
        geom = next(shape(r.shape) for r in f.iterShapeRecords() if r.record.ISO_A2 == iso)
    if iso == "JP":
        return geom.intersection(box(128, 30, 147, 46))
    if iso == "BR":
        # Include Fernando de Noronha, excluding the remote Atlantic rock groups.
        return geom.intersection(box(-75, -35, -31, 6))
    if iso == "AU":
        return geom.intersection(box(111, -44, 154.5, -9))
    return geom


def raster(geom, iso, main_only=False):
    img = Image.new("L", (W, H))
    draw = ImageDraw.Draw(img)
    for poly in getattr(geom, 'geoms', [geom]):
        if poly.geom_type == "Polygon" and not poly.is_empty:
            for i, ring in enumerate([poly.exterior, *poly.interiors]):
                coords = project(*ring.xy, False, *PLATES[iso][:3]) if main_only else location(iso, *ring.xy)
                points = np.column_stack(coords)*S
                draw.polygon([tuple(pt) for pt in points], fill=255 if i == 0 else 0)
    return np.array(img) > 0


def prepare(iso):
    CACHE.mkdir(parents=True, exist_ok=True)
    mask = raster(land(iso), iso)
    path = CACHE / f"{iso}-terrain.npz"
    if not path.exists():
        h, trees = sample(iso, mask)
        np.savez_compressed(path, height=h, trees=trees)
    return mask, np.load(path)


def physical(iso, name):
    bounds = UNITS[iso] if iso in INSETS else land(iso).bounds
    clip = box(*bounds)
    with layer(name) as f:
        for record in f.iterShapeRecords(bbox=bounds):
            geom = shape(record.shape)
            if geom.intersects(clip):
                yield geom.intersection(clip)


def noise(rng, grid):
    grain = rng.standard_normal((H//grid, W//grid)).astype("f")
    if grid == 1:
        return grain
    return np.asarray(Image.fromarray(grain).resize((W, H), Image.Resampling.BICUBIC))


def paint(canvas, colour, strength):
    canvas += (np.array(colour, dtype='f')-canvas) * np.clip(strength, 0, 1)[:, :, None]


def neighbors(iso):
    if iso in {"MF", "SX"}:
        return raster(land("SX" if iso == "MF" else "MF"), iso)
    if iso == "MC":
        return raster(island("N42E006", (7.37, 43.70, 7.49, 43.78)), iso)
    # Clip before projection so distant continents cannot wrap into the picture.
    x = [0, 460, 920] * 2
    lng, lat = location(iso, np.array(x), np.repeat([0, 640], 3), inverse=True)
    clip = box(min(lng)-2, min(lat)-2, max(lng)+2, max(lat)+2)
    if iso == "RU":
        # The Arctic frame crosses the pole and includes every meridian.
        clip = box(-180, 5, 180, 90)
    result = np.zeros((H, W), dtype=bool)
    with layer("admin_0_map_units" if iso in UNITS else "admin_0_countries") as f:
        for record in f.iterShapeRecords(bbox=clip.bounds):
            code = unit_code(record.record) if iso in UNITS else record.record.ISO_A2
            if {code, iso} == {"UA", "RU"}:
                result |= raster(land(code).intersection(clip), iso)
            elif code != iso:
                result |= raster(shape(record.shape).intersection(clip), iso, main_only=True)
    for _, _, (left, top, right, bottom) in INSETS.get(iso, []):
        result[top*S:bottom*S, left*S:right*S] = False
    return result


LANDLOCKED = set("BT BW BY CF CH CZ ET HU KG KZ LA LI LS LU MK ML MN MW NE NP PY RS RW SK SM SS SZ TD TJ TM UG UZ VA ZM ZW".split())
OCEAN = set("CC CK CV CX DM FJ FM FO GD GS IO KI KM KY LC MH MP MU MV NC NF NR NU NZ PF PM PN PW RE SB SC SH SJ ST TC TF TK TO TV VU WF WS YT".split())


def base(iso, mask, h, trees, rng):
    distance = ndi.distance_transform_edt(~mask).astype("f")/S
    if iso in {"AT", "AD", "AF", "AM", "BF", "BO"} or iso in LANDLOCKED:
        paper, coast, wash = (242, 231, 205), (168, 139, 102), (216, 199, 157)
    elif iso in {"JP", "AI", "AG", "AS", "AW", "BB", "AU", "BD", "BH", "BL", "BM", "BQ", "BS", "BR", "BN"}:
        paper, coast, wash = (207, 228, 223), (69, 138, 146), (247, 248, 218)
    else:
        paper, coast, wash = (197, 221, 225), (74, 132, 157), (231, 244, 234)
    art = np.full((H, W, 3), paper, dtype='f')
    if (iso in UNITS and iso not in LANDLOCKED and iso not in OCEAN) or iso in {"AE", "AL", "AO", "AR", "BA", "BG", "BE", "BD", "AZ", "AU", "BN", "BJ", "BR", "BI", "BS", "BH"}:
        nearby = neighbors(iso)
        art[nearby] = [240, 230, 205]
        art[nearby & ~ndi.binary_erosion(nearby, iterations=2)] = [177, 163, 133]
    paint(art, wash, np.exp(-distance/40))
    paint(art, coast, .32*np.exp(-distance/4))
    # Three engraved coastlines, with diminishing strength offshore.
    for d, a in [(2.6, .48), (5.8, .35), (10, .25)]:
        paint(art, coast, np.maximum(0, 1-abs(distance-d)*1.6)*a)
    paint(art, (84, 82, 57), (distance < .8)*.9)

    rock = ndi.gaussian_filter(np.maximum(0, h), 2)
    terrain = np.full_like(art, (222, 214, 154) if iso != 'IS' else (202, 205, 155))
    if iso in {"BO", "TJ", "KG"}:
        # Keep the Altiplano ochre and reserve white for the highest peaks.
        rock = np.where(rock < 4000, rock * .4, 1600 + (rock - 4000) * .22)
    if iso == "AU":
        paint(terrain, (214, 146, 87), (rock-60)/400)
    paint(terrain, (94, 146, 104), ndi.gaussian_filter(trees, 4)*1.06)
    if iso == "IS":
        paint(terrain, (171, 159, 122), rock/650)
        paint(terrain, (123, 121, 106), (rock-500)/620)
    else:
        paint(terrain, (190, 160, 112), (rock-550)/1200)
        paint(terrain, (146, 119, 89), (rock-1350)/1050)
    paint(terrain, (255, 247, 219), (rock-1950)/880)
    # Simulate northwest illumination at two scales.
    for blur, amount in [(1.4, 36), (9, 20)]:
        dy, dx = np.gradient(ndi.gaussian_filter(h, blur))
        terrain += (np.tanh((dx+dy)/95)*amount)[:, :, None]
    art[mask] = terrain[mask]
    if iso in {"IS", "AR", "GL", "GS", "SJ", "TF", "RU", "NO", "NZ", "NP", "PK", "PE"}:
        ice = np.zeros_like(mask)
        for geom in physical(iso, "glaciated_areas"):
            ice |= raster(geom, iso)
        ice &= mask
        paint(art, (91, 144, 164), ndi.binary_dilation(ice, iterations=2).astype('f'))
        paint(art, (237, 248, 242), ice.astype('f'))
        art[ice] += (terrain[ice]-154)*.28
    else:
        ice = np.zeros_like(mask)
    for size, strength in [(156, 4), (38, 3), (9, 2)]:
        art += (noise(rng, size)*strength)[:, :, None]
    image = Image.fromarray(np.clip(art, 0, 255).astype('uint8'))
    return image, ice


def water(img, iso, mask):
    streams = Image.new("RGBA", (W, H))
    pen = ImageDraw.Draw(streams)
    for r in physical(iso, "rivers_lake_centerlines"):
        for segment in getattr(r, 'geoms', [r]):
            if segment.geom_type != "LineString":
                continue
            pts = [tuple(p) for p in np.column_stack(location(iso, *segment.xy))*S]
            pen.line(pts, fill="#ecf1ca", width=6, joint="curve")
            pen.line(pts, fill="#317f9d", width=4, joint="curve")
    img.paste(streams, mask=Image.fromarray(np.asarray(streams)[:, :, 3]*mask))
    if iso in {"BI", "BO"}:
        # Keep the whole shoreline of the shared lakes visible across the border.
        with layer("lakes") as lakes:
            for record in lakes.iterShapeRecords(bbox=land(iso).bounds):
                if record.record.name in {"Lake Tanganyika", "Lago Titicaca"}:
                    img.paste("#569bad", mask=Image.fromarray(raster(shape(record.shape), iso)))
        if iso == "BI":
            return
    for lake in physical(iso, "lakes"):
        inside = raster(lake, iso)
        img.paste("#569bad", mask=Image.fromarray(((inside & ndi.binary_dilation(mask, iterations=12))*255).astype('uint8')))


def symbols(img, h, trees, mask, ice, iso):
    # At page scale each tree represents a patch of canopy. Peaks follow local relief maxima.
    pen = ImageDraw.Draw(img, 'RGBA')
    rng = random.Random(iso)
    def poly(pts, color):
        pen.polygon([(round(x*S), round(y*S)) for x, y in pts], fill=color)

    broadleaf = iso in {"AG", "AI", "AO", "AS", "AU", "AW", "BB", "BD", "BF", "BI", "BJ", "BL", "BN", "BQ", "BR", "BS"}
    if iso in UNITS:
        broadleaf = abs(PLATES[iso][1]) < 36 and iso not in {"BT", "NP"}
    forest = ndi.gaussian_filter(trees, 6)[::S, ::S]
    for j in range(0, 636, 6):
        for i in range(0, 916, 5):
            x, y = i+rng.randrange(5), j+rng.randrange(5)
            if forest[y,x] < .48 or rng.random() > forest[y,x]*.68:
                continue
            d = rng.uniform(3.2, 7.3)
            if broadleaf:
                pen.line((x*S, (y-d/2)*S, x*S, y*S), "#584632", width=2)
                pen.ellipse(((x-.34*d)*S,(y-d)*S,(x+.34*d)*S,(y-.25*d)*S), "#27583ccc")
                pen.ellipse(((x-.32*d)*S,(y-d)*S,x*S,(y-.5*d)*S), "#91a453")
                continue
            poly([(x-.22*d,y), (x,y-d), (x+.27*d,y), (x,y-.08*d)], "#214f3ad9")
            poly([(x-.22*d,y), (x,y-d), (x-.04*d,y-.15*d)], "#85a26d")
            pen.line((x*S,y*S,x*S,y*S+3), "#584632", width=2)

    snowcaps = iso not in {"AE", "AG", "AO", "AS", "AW", "BB", "BD", "BE", "BF", "BH", "BI", "BJ", "BL",
                           "BM", "BN", "BQ", "BR", "BS"}
    if iso in UNITS and abs(PLATES[iso][1]) < 36:
        snowcaps = iso in {"BT", "CL", "CN", "CO", "EC", "IN", "KE", "NP", "PE", "PK", "TZ"}
    tops = ndi.gaussian_filter(h, 6)[::S, ::S]
    local = ndi.maximum_filter(tops, size=13)
    threshold = PEAKS[iso]
    for y, x in zip(*np.where((tops == local) & (tops > threshold))):
        x, y = int(x), int(y)
        if ice[y*S, x*S] or not mask[y*S, x*S]:
            continue
        d = min(23, tops[y,x]/threshold*rng.uniform(6, 11))
        w = d*rng.uniform(.8, 1.24)
        peak = (x, y-d*.8)
        l, r = (x-w,y+.25*d), (x+w,y+.25*d)
        foot = (x-.12*w, y+.1*d)
        poly([l,peak,r,foot], "#524738df")
        poly([(l[0]+1,l[1]-.3), (x,y-d*.72), foot], "#dcc59a")
        poly([peak, (x+.34*w,y-.14*d), (x+.63*w,y), r,foot,(x+.1*w,y-.34*d)], "#79634dba")
        for f in (.35,.52,.7):
            pen.line(((x+w*f)*S,(peak[1]+d*f)*S,(x+w*(f-.23))*S,(peak[1]+d*(f+.18))*S), "#493d32aa",width=2)
        if iso == "IS" or (d > 11 and snowcaps):
            poly([(x-w*.49,y-.26*d),peak,(x+w*.49,y-.26*d),(x+w*.19,y-.43*d),
                  (x+w*.14,y-.24*d),(x-.03*w,y-.39*d),(x-.25*w,y-.27*d),(x-w*.23,y-.45*d)], "#fff9e8")



def inset(lon, lat):
    return 769 + (np.asarray(lon)-127)*19, 541 - (np.asarray(lat)-26.8)*21


def ryukyu(img):
    pen = ImageDraw.Draw(img, 'RGBA')
    pen.rectangle((649*S, 462*S, 885*S, 607*S), fill="#ffffff38", outline="#456c72ad", width=3)
    with layer("admin_0_countries") as f:
        islands = next(shape(r.shape) for r in f.iterShapeRecords() if r.record.ISO_A2 == 'JP')
    for island in islands.intersection(box(122, 23.8, 132, 30)).geoms:
        pts = [tuple(p) for p in np.column_stack(inset(*island.exterior.xy))*S]
        pen.line(pts, fill="#e1edd3", width=13, joint='curve')
        pen.polygon(pts, fill="#79915e", outline="#3d654f", width=2)


def places():
    with Path(__file__).with_name("places.csv").open() as source:
        layout = list(csv.DictReader(source))
    with Path(__file__).with_name("coordinates.csv").open() as source:
        landmarks = {(r["iso"], r["art"]): r for r in csv.DictReader(source)}
    with layer("populated_places") as cities:
        settlements = {f"ne:{r.NE_ID}": (r.LONGITUDE, r.LATITUDE, r.POP_MAX) for r in cities.iterRecords()}
    result = {}
    for iso in PLATES:
        rows = [r for r in layout if r["iso"] == iso]
        wanted = {r["id"] for r in rows if r["id"].isdigit()}
        if wanted:
            url = f"https://download.geonames.org/export/dump/{iso}.zip"
            with zipfile.ZipFile(download(url, iso+".zip")) as f:
                for line in f.open(iso+".txt"):
                    cols = line.decode().split("\t")
                    if cols[0] in wanted:
                        if cols[8] != iso:
                            raise ValueError(f"{cols[1]} no longer belongs to {iso}")
                        settlements[cols[0]] = float(cols[5]), float(cols[4]), int(cols[14])
        result[iso] = []
        for r in rows:
            if r["id"] and not r["id"].startswith("@"):
                lon, lat, population = settlements[r["id"]]
            else:
                point = landmarks[iso, r["art"] or r["id"]]
                lon, lat, population = float(point["lon"]), float(point["lat"]), 0
            x, y = inset(lon, lat) if iso == "JP" and lat < 30 else location(iso, lon, lat)
            if not (0 < x < 920 and 0 < y < 640):
                raise ValueError(f"{r['en']} outside {iso} map")
            result[iso].append(dict(kind=r["kind"], art=r["art"] or None, en=r["en"], ru=r["ru"], lat=lat, lon=lon,
                                    x=round(float(x),1), y=round(float(y),1),
                                    tx=int(r["label_x"]), ty=int(r["label_y"]), align=r["align"],
                                    radius=5 if population >= 500000 else 4 if population >= 50000 else 3))
    with Path("priv/atlas/discovery.json").open("w") as f:
        json.dump(result, f, ensure_ascii=False, indent=2)
        f.write("\n")


def render(iso):
    mask, fields = prepare(iso)
    h, trees = fields['height'], fields['trees']
    rng = np.random.default_rng(42)
    img, ice = base(iso, mask, h, trees, rng)
    symbols(img, h, trees, mask, ice, iso)
    if iso == "VA":
        vatican_plan(img, mask)
    if iso not in OCEAN and iso not in {"AS", "AI", "AG", "AW", "AX", "BB", "BL", "BM", "BQ", "BS", "BH"}:
        water(img, iso, mask)
    if iso == "JP":
        ryukyu(img)
    if iso == "AS":
        pen = ImageDraw.Draw(img, 'RGBA')
        pen.rectangle((579*S, 445*S, 888*S, 602*S), outline="#456c72ad", width=3)
    if iso == "BQ":
        pen = ImageDraw.Draw(img, 'RGBA')
        for top, bottom in [(150, 363), (383, 606)]:
            pen.rectangle((560*S, top*S, 886*S, bottom*S), outline="#456c72ad", width=3)
    for _, _, frame in INSETS.get(iso, []):
        ImageDraw.Draw(img, 'RGBA').rectangle(tuple(v*S for v in frame), outline="#456c72ad", width=3)
    art = np.asarray(img).astype("f")
    art += (noise(rng, 1)*3)[:, :, None]
    img = Image.fromarray(np.clip(art, 0, 255).astype('uint8'))
    img.save(OUT / f'{iso.lower()}.webp', quality=82, method=5)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cache", type=Path, help="directory outside the repository")
    parser.add_argument("--labels-only", action="store_true", help="skip the terrain build")
    parser.add_argument("--only", nargs="+", choices=PLATES, help="render selected terrain plates")
    args = parser.parse_args()
    CACHE = args.cache
    OUT.mkdir(exist_ok=True, parents=True)
    CACHE.mkdir(parents=True, exist_ok=True)
    places()
    if not args.labels_only:
        for code in args.only or PLATES:
            render(code)

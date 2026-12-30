"""Compare the atlas's reviewed records to public source tables, without editing them."""

import argparse
import csv
import html
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile


ARCHIVE = "https://www.ncei.noaa.gov/data/oceans/archive/arc0216/0253808/"
VERSION = "6.6"
NORMALS = ARCHIVE + VERSION + "/data/0-data/data-composite-primary-parameters-min24/"
SOURCES = {
    "versions.html": ARCHIVE,
    "temp.csv": NORMALS + "wmo_normals_9120_TAVG_min24.csv",
    "precip.csv": NORMALS + "wmo_normals_9120_PRCP_min24.csv",
    "power.html": "https://www.worldstandards.eu/electricity/plug-voltage-by-country/",
    "directory.json": "https://data.international.gc.ca/travel-voyage/index-alpha-eng.json",
    "advice.html": "https://travel.gc.ca/travelling/advisories",
}


def fetch(directory):
    for name, url in SOURCES.items():
        subprocess.run(["curl", "--fail", "--silent", "--show-error", "--location",
                        "--max-time", "45", "--retry", "2", "--output", directory / name, url],
                       check=True)


def stations(path):
    with path.open(encoding="latin-1", newline="") as stream:
        rows = csv.reader(stream)
        header = [s.strip() for s in next(rows)]
        if header[9:21] != "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split():
            raise ValueError(f"{path}: month columns changed")
        result = {}
        for row in rows:
            if len(row) != 22:
                continue
            key = tuple(row[i].strip() for i in [2, 7, 8])
            if key in result:
                result[key] = None
                continue
            result[key] = [float(v) if re.fullmatch(r"-?\d+(\.\d+)?", v.strip()) else None
                           for v in row[9:21]]
        return result


def power_table(source):
    table = {}
    for row in re.findall(r"<tr\b[^>]*>(.*?)</tr>", source, re.S):
        cells = [" ".join(html.unescape(re.sub("<[^>]+>", "", cell)).split())
                 for cell in re.findall(r"<td[^>]*>(.*?)</td>", row, re.S)]
        if len(cells) == 4:
            name, plugs, volts, hz = cells
            if name in table:
                raise ValueError(f"Duplicate power row for {name}")
            table[name] = [plugs.split(" (")[0].replace(" / ", ", "), volts, hz]
    return table


def compare(directory):
    entries = json.loads(Path("priv/atlas/essentials.json").read_text())
    stations_by_field = {field: stations(directory / (field + ".csv")) for field in ("temp", "precip")}
    power = power_table((directory / "power.html").read_text())
    index = json.loads((directory / "directory.json").read_text())["data"]
    advice = (directory / "advice.html").read_text()
    versions = re.findall(r'href="(\d+\.\d+)/"', (directory / "versions.html").read_text())
    if not versions or len(power) < 200 or len(index) < 200 or advice.count('class="timestamp"') < 200:
        raise ValueError("Incomplete source tables")
    differences = []

    def check(code, field, saved, published):
        if saved != published:
            differences.append(dict(iso=code, field=field, atlas=saved, source=published))

    check("*", "WMO version", VERSION, max(versions, key=lambda x: tuple(map(int, x.split(".")))))
    for iso, item in entries.items():
        if climate := item.get("climate"):
            key = (climate["id"], climate["country"], climate["station"])
            for field, table in stations_by_field.items():
                check(iso, field, climate[field], table.get(key))
        if "power" in item:
            name, *value = item["power"]
            check(iso, "power", value, power.get(name))
        if slug := item.get("advice"):
            # Canada publishes a single joint destination for Israel and Palestine.
            entry = index.get("IL" if iso == "PS" else iso, {})
            check(iso, "advice", slug, entry.get("eng", {}).get("url-slug"))
            check(iso, "destination links", 1, advice.count(f'href="https://travel.gc.ca/destinations/{slug}"'))
    for difference in differences:
        print(json.dumps(difference, ensure_ascii=False))
    print(f"{len(entries)} entries checked, {len(differences)} differences", file=sys.stderr)
    return int(bool(differences))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from-dir", type=Path, help="replay local files named as in SOURCES")
    args = parser.parse_args()
    if args.from_dir:
        return compare(args.from_dir)
    with tempfile.TemporaryDirectory() as name:
        directory = Path(name)
        fetch(directory)
        return compare(directory)


if __name__ == "__main__":
    sys.exit(main())

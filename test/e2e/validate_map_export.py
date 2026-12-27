"""Validate actual browser downloads with independent standard-library parsers."""
import csv
import io
import json
import sys
import zipfile
import xml.etree.ElementTree as ET

namespace = {"k": "http://www.opengis.net/kml/2.2"}
with zipfile.ZipFile(sys.argv[1]) as archive:
    assert archive.testzip() is None
    assert archive.namelist() == ["doc.kml"]
    root = ET.fromstring(archive.read("doc.kml"))
assert len(root.findall("k:Document", namespace)) == 1
assert not root.findall(".//k:Folder", namespace)
places = root.findall("k:Document/k:Placemark", namespace)
styles = {"#" + style.attrib["id"] for style in root.findall("k:Document/k:Style", namespace)}
names, descriptions, colors, coordinates = [], [], [], []
for place in places:
    names.append(place.findtext("k:name", namespaces=namespace))
    descriptions.append(place.findtext("k:description", namespaces=namespace))
    color = place.findtext("k:styleUrl", namespaces=namespace)
    assert color in styles
    colors.append(color)
    lon, lat, altitude = map(float, place.findtext("k:Point/k:coordinates", namespaces=namespace).split(","))
    assert -180 <= lon <= 180 and -90 <= lat <= 90 and altitude == 0
    coordinates.append([lon, lat])
csv_names, missing_names = [], []
with zipfile.ZipFile(sys.argv[2]) as archive:
    assert archive.testzip() is None
    assert "README.txt" in archive.namelist()
    for filename in archive.namelist():
        if not filename.endswith(".csv"):
            continue
        rows = list(csv.DictReader(io.StringIO(archive.read(filename).decode("utf-8-sig"), newline="")))
        if filename == "missing-locations.csv":
            missing_names += [row["Name"] for row in rows]
            continue
        assert len(rows) <= 2000
        for row in rows:
            assert -180 <= float(row["Longitude"]) <= 180
            assert -90 <= float(row["Latitude"]) <= 90
            csv_names.append(row["Name"])
assert len(csv_names) == len(names)
print(json.dumps({"kml_names": names, "kml_descriptions": descriptions, "colors": colors,
                  "kml_coordinates": coordinates, "csv_names": csv_names, "missing_names": missing_names}, ensure_ascii=False))

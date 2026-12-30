"""Flag German Foreign Office entry guidance changes for human review."""

import argparse
import hashlib
import html
import json
from pathlib import Path
import re
import subprocess
import sys
import time


DIRECTORY = "https://www.auswaertiges-amt.de/opendata/travelwarning"


def fetch(folder, iso, identifier=""):
    if folder:
        body = (folder / f"{iso}.json").read_bytes()
    else:
        time.sleep(0.5)
        body = subprocess.check_output(
            ["curl", "-fsSL", "--max-time", "25", "--retry", "1",
             DIRECTORY + ("/" + identifier if identifier else "")]
        )
    return json.loads(body)["response"]


def entry_digest(record):
    # Include other entry conditions and notices above the visa subsection.
    content = re.sub(r"</?strong>", "", record["content"], flags=re.I)
    parts = re.split(r"<h2[^>]*>", content, flags=re.I)
    entry = [p for p in parts if re.match(r"Einreise und Zoll\s*</h2>", p, re.I)]
    if len(entry) != 1:
        return None
    content = " ".join(p for p in parts if p in entry or p.startswith("Aktuelles</h2>"))
    text = " ".join(html.unescape(re.sub("<[^>]+>", " ", content)).split())
    return hashlib.sha256(text.encode()).hexdigest()


def review(folder):
    rules = json.loads(Path("priv/atlas/visas.json").read_text())
    directory = fetch(folder, "de")
    for iso, row in rules.items():
        key = row.get("office")
        if not key:
            continue
        if directory.get(key, {}).get("countryCode") != iso:
            raise ValueError(f"{iso} has changed in the German directory. Check ID {key}.")
        if row.get("DE") in (None, "eu", "home"):
            continue
        guidance = fetch(folder, iso, key)[key]
        if guidance["countryCode"] != iso:
            raise ValueError(f"Unexpected destination for {key}")
        yield iso, {"office": key, "rule": row["DE"], "digest": entry_digest(guidance)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--previous", type=Path)
    parser.add_argument("--from-dir", type=Path, help="replay de.json and ISO-named country responses")
    args = parser.parse_args()
    previous = json.loads(args.previous.read_text()) if args.previous else {}
    if args.report.exists():
        parser.error("Choose a fresh report path")
    current = dict(review(args.from_dir))
    if not current:
        raise ValueError("No entry guidance found")
    for iso in sorted(set(previous) | set(current)):
        row = current.get(iso)
        if not row:
            print(iso, "removed")
        elif row != previous.get(iso) or not row["digest"]:
            print(iso, row["rule"], "https://www.auswaertiges-amt.de/" + row["office"])
    with args.report.open("x") as output:
        json.dump(current, output, indent=2, sort_keys=True)
    print(f"Checked {len(current)} German entry pages. Review Russian rules separately.", file=sys.stderr)


if __name__ == "__main__":
    main()

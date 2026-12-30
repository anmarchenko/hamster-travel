"""Stage a complete weekly snapshot of Canada's travel advisory table for review."""

import argparse
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
import html
import json
from pathlib import Path
import re
import subprocess
import tempfile

URL = "https://travel.gc.ca/travelling/advisories"
LEVELS = {
    "Exercise normal security precautions": "normal",
    "Exercise a high degree of caution": "caution",
    "Avoid non-essential travel": "avoid_nonessential",
    "Avoid all travel": "avoid",
}
REGIONAL = " (with regional advisories)"
ATLAS = Path("priv/atlas")


def fetch():
    with tempfile.TemporaryDirectory() as tmp:
        headers = Path(tmp) / "headers"
        body = Path(tmp) / "table"
        subprocess.run(["curl", "--fail", "--silent", "--show-error", "--max-time", "45",
                        "--retry", "3", "--dump-header", headers, "--output", body, URL],
                       check=True)
        return headers.read_text(), body.read_text()


def parse_table(source, expected, checked):
    rows = {}
    for row in re.findall(r"<tr\b[^>]*>(.*?)</tr>", source, re.S):
        links = re.findall(r'href="https://travel\.gc\.ca/destinations/([a-z0-9-]+)"', row)
        if not links:
            continue
        slug, = links
        if slug in rows:
            raise ValueError(f"Duplicate advisory for {slug}")
        _, advice, timestamp = re.findall(r"<td\b[^>]*>(.*?)</td>", row, re.S)
        label = " ".join(html.unescape(re.sub("<[^>]+>", "", advice)).split())
        level = LEVELS.get(label.removesuffix(REGIONAL))
        if not level:
            raise ValueError(f"Unknown level for {slug}: {label}")
        updated = datetime.strptime(re.sub("<[^>]+>", "", timestamp).strip(), "%Y-%m-%d %H:%M")
        if updated.date() > checked:
            raise ValueError(f"Future update for {slug}")
        rows[slug] = dict(level=level, regional=label.endswith(REGIONAL), updated=str(updated.date()))
    if missing := expected - rows.keys():
        raise ValueError(f"Missing destinations: {sorted(missing)}")
    return {slug: rows[slug] for slug in sorted(expected)}


def snapshot(headers, source, expected, previous, now):
    response = headers.strip().split("\n\n")[-1]
    if response.split()[1] != "200":
        raise ValueError("Expected HTTP 200")
    date, = re.findall(r"^date: (.+)$", response, re.I | re.M)
    checked = parsedate_to_datetime(date).astimezone(timezone.utc)
    if not 0 <= (now - checked).total_seconds() <= 3600 or str(checked.date()) < previous.get("checked", ""):
        raise ValueError("Stale or future response")
    reports = parse_table(source, expected, checked.date())
    for slug, report in reports.items():
        old = previous.get("reports", {}).get(slug)
        if old and report["updated"] < old["updated"]:
            raise ValueError(f"Source date moved backwards for {slug}")
    return dict(checked=str(checked.date()), reports=reports)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path, help="new file outside the repository")
    args = parser.parse_args()
    entries = json.loads((ATLAS / "essentials.json").read_text())
    expected = {entry["advice"] for entry in entries.values() if entry.get("advice")}
    if len(expected) < 200:
        raise ValueError("Incomplete destination mapping")
    previous = json.loads((ATLAS / "advisories.json").read_text())
    result = snapshot(*fetch(), expected, previous, datetime.now(timezone.utc))
    with args.candidate.open("x") as stream:
        json.dump(result, stream, indent=2)
        stream.write("\n")
    for slug in sorted(expected | previous["reports"].keys()):
        before, after = previous["reports"].get(slug), result["reports"].get(slug)
        if before != after:
            print(slug, before, "->", after)
    print(f'{len(expected)} destinations checked on {result["checked"]} UTC')


if __name__ == "__main__":
    main()

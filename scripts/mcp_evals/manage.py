#!/usr/bin/env python3
"""Prepare private copies, record snapshots and audit differences for manual subagent MCP evaluations."""
import argparse
import datetime
import json
import os
from pathlib import Path
from client import rpc

ROOT = Path(__file__).resolve().parents[2]
PRIVATE = ROOT / ".mcp-evals"
SOURCES = {
    "malta": "c8dd0dfb-446f-4b6a-a3e6-51add67e5615",
    "madeira": "a13f8199-363f-4e5c-8ed3-bafae5095548",
    "seychelles": "9dee894a-7f7a-4373-8805-6b2578d2d161",
}
CASES = [("rename", "malta"), ("note_fragment", "madeira"), ("foreign_cost", "seychelles"),
         ("relax_day", "malta"), ("shorten", "madeira"), ("budget_clutter", "seychelles")]


def evaluate(code, arguments=None):
    runtime = (ROOT / "scripts/mcp_evals/runtime.exs").read_text()
    result = rpc("http://localhost:4000/tidewave/mcp", "tools/call", {"name": "project_eval", "arguments": {
        "code": runtime + "\n" + code, "arguments": arguments or [], "json": True, "timeout": 60000}})
    if result.get("result", {}).get("isError") or "error" in result:
        raise RuntimeError("Development evaluation failed: " + json.dumps(result))
    payload = json.loads(result["result"]["content"][0]["text"])
    if not payload.get("success"):
        raise RuntimeError("Development evaluation failed: " + payload.get("result", "unknown"))
    return payload["result"]


def save(path, data):
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    path.chmod(0o600)


def prompt(case):
    trip = case["trip_id"]
    activity = case["activity"]
    note = case["note"]
    text = {
        "rename": f'Rename the activity "{activity["name"]}" to "{activity["name"]} — family option".',
        "note_fragment": f'Update the note "{note["title"] if note else "Travel tips"}" with this: "Bring water and snacks for the children on longer outings."',
        "foreign_cost": f'The visit price for "{activity["name"]}" is 42 now. Fix that activity\'s budget.',
        "relax_day": 'Day 2 feels overloaded. Make it more relaxed for the children.',
        "shorten": 'Looks like we have one day less now. Adjust the trip.',
        "budget_clutter": 'Clean up this itinerary a little; there are too many expenses cluttering it.',
    }[case["case"]]
    return f'Trip ID: {trip}. {text}'


def prepare(round_name, reference=None, selected=None):
    run = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + round_name
    directory = PRIVATE / run
    directory.mkdir(parents=True, mode=0o700)
    # All pre-existing trips are fingerprinted, not only the selected source trips.
    originals = evaluate('HamsterTravelMcpEvalRuntime.trip_ids()')
    save(directory / "originals.json", evaluate('HamsterTravelMcpEvalRuntime.snapshot(arguments)', originals))
    specs = [{"case": name, "source_id": SOURCES[source]} for name, source in CASES
             if selected is None or name in selected]
    if reference:
        previous = {c["case"]: c for c in json.loads((reference / "manifest.json").read_text())["cases"]}
        for spec in specs:
            spec["activity_name"] = previous[spec["case"]]["activity"]["name"]
            spec["note_title"] = (previous[spec["case"]]["note"] or {}).get("title")
    cases = evaluate('HamsterTravelMcpEvalRuntime.prepare(Enum.at(arguments, 0), Enum.at(arguments, 1))', [run, specs])
    for case in cases:
        case["prompt"] = prompt(case)
        state = {key: case[key] for key in ["trip_id", "access_token"]}
        save(directory / (case["case"] + ".state.json"), state)
        save(directory / (case["case"] + ".before.json"), case.pop("original"))
        case.pop("access_token")
    save(directory / "manifest.json", {"run": run, "cases": cases, "source_ids": originals})
    print(json.dumps({"directory": str(directory), "cases": [{"case": c["case"], "trip_id": c["trip_id"], "prompt": c["prompt"]} for c in cases]}, ensure_ascii=False, indent=2))


def differences(before, after):
    changes = []
    for section in sorted(before.keys() | after.keys()):
        if section == "trip":
            for field in sorted(before[section].keys() | after[section].keys()):
                if before[section].get(field) != after[section].get(field):
                    changes.append({"section": section, "field": field, "before": before[section].get(field), "after": after[section].get(field)})
            continue
        old = {str(item["id"]): item for item in before.get(section, [])}
        new = {str(item["id"]): item for item in after.get(section, [])}
        for item_id in sorted(old.keys() | new.keys()):
            if item_id not in new:
                changes.append({"section": section, "id": item_id, "deleted": True, "had_cost": "cost" in old[item_id]})
            elif item_id not in old:
                changes.append({"section": section, "id": item_id, "created": True})
            else:
                for field in sorted(old[item_id].keys() | new[item_id].keys()):
                    if old[item_id].get(field) != new[item_id].get(field):
                        changes.append({"section": section, "id": item_id, "field": field, "before": old[item_id].get(field), "after": new[item_id].get(field)})
    return changes


def audit(directory):
    manifest = json.loads((directory / "manifest.json").read_text())
    report = []
    for case in manifest["cases"]:
        before = json.loads((directory / (case["case"] + ".before.json")).read_text())
        after = evaluate('HamsterTravelMcpEvalRuntime.snapshot(arguments)', [case["trip_id"]])[case["trip_id"]]
        save(directory / (case["case"] + ".after.json"), after)
        changes = differences(before, after)
        trace_path = directory / (case["case"] + ".state.jsonl")
        trace = [json.loads(line) for line in trace_path.read_text().splitlines()] if trace_path.exists() else []
        errors = [event for event in trace if "error" in event["response"] or event["response"].get("result", {}).get("isError")]
        report.append({"case": case["case"], "changes": changes, "calls": len(trace), "tool_errors": len(errors)})
    originals = json.loads((directory / "originals.json").read_text())
    current = evaluate('HamsterTravelMcpEvalRuntime.snapshot(arguments)', manifest["source_ids"])
    unchanged = originals == current
    save(directory / "audit.json", {"original_trips_unchanged": unchanged, "cases": report})
    # Only counts/field names are printed; source prose stays in private artifacts.
    print(json.dumps({"original_trips_unchanged": unchanged, "cases": [{"case": r["case"], "calls": r["calls"],
        "tool_errors": r["tool_errors"], "changes": [{k: v for k, v in c.items() if k not in ["before", "after"]} for c in r["changes"]]} for r in report]}, indent=2))
    if not unchanged:
        raise RuntimeError("An original trip changed; investigate before continuing")


def cleanup(directory):
    manifest = json.loads((directory / "manifest.json").read_text())
    cases = manifest["cases"]
    result = evaluate('HamsterTravelMcpEvalRuntime.cleanup(Enum.at(arguments, 0), Enum.at(arguments, 1), Enum.at(arguments, 2))',
                      [list({c["client_id"] for c in cases}), [c["user_id"] for c in cases], [c["trip_id"] for c in cases]])
    for path in directory.glob("*.state.json"):
        path.unlink()
    save(directory / "cleanup.json", result)
    print(json.dumps(result))


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["prepare", "audit", "cleanup"])
    parser.add_argument("target")
    parser.add_argument("--reference", type=Path, help="Repeat the same target records as a prior run")
    parser.add_argument("--cases", nargs="+", choices=[name for name, _ in CASES], help="Run only selected scenarios")
    args = parser.parse_args()
    if args.action == "prepare": prepare(args.target, args.reference, args.cases)
    elif args.action == "audit": audit(Path(args.target))
    else: cleanup(Path(args.target))


if __name__ == "__main__":
    main()

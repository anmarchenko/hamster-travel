#!/usr/bin/env python3
"""Thin authenticated localhost MCP client. Keeps credentials out of prompts and journals."""
import argparse
import datetime
import json
from pathlib import Path
import sys
import urllib.error
import urllib.request

ENDPOINT = "http://localhost:4000/mcp"


def rpc(endpoint, method, params, token=None):
    headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream", "MCP-Protocol-Version": "2025-11-25"}
    if token:
        headers["Authorization"] = "Bearer " + token
    data = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
    try:
        response = urllib.request.urlopen(urllib.request.Request(endpoint, data=data, headers=headers), timeout=45)
    except urllib.error.HTTPError as error:
        response = error
    with response:
        raw = response.read()
        if "application/json" not in response.headers.get("Content-Type", ""):
            raise RuntimeError(f"HTTP {response.status}: non-JSON response (debug pages are not logged)")
        result = json.loads(raw)
        if response.status != 200:
            raise RuntimeError(f"HTTP {response.status}")
        return result


def call(state_path, method, params):
    state_path = Path(state_path)
    state = json.loads(state_path.read_text())
    if method == "tools/call" and params.get("name") in {"update_trip", "delete_trip_items"}:
        if params.get("arguments", {}).get("trip_id") != state["trip_id"]:
            raise ValueError("Evaluation writes are limited to the assigned disposable copy")
    if method == "tools/call" and params.get("name") == "create_trip":
        raise ValueError("This evaluation is scoped to an existing trip")
    result = rpc(ENDPOINT, method, params, state["access_token"])
    event = {"time": datetime.datetime.now(datetime.timezone.utc).isoformat(), "method": method, "params": params, "response": result}
    trace_path = state_path.with_suffix(".jsonl")
    with trace_path.open("a") as log:
        trace_path.chmod(0o600)
        log.write(json.dumps(event, ensure_ascii=False) + "\n")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--state", required=True)
    parser.add_argument("method", choices=["initialize", "tools/list", "tools/call"])
    parser.add_argument("params", nargs="?", default="{}", help="JSON params, or @/path/to/params.json")
    args = parser.parse_args()
    value = Path(args.params[1:]).read_text() if args.params.startswith("@") else args.params
    params = json.loads(value)
    if args.method == "initialize":
        params = {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "mcp-agent-eval", "version": "1"}}
    print(json.dumps(call(args.state, args.method, params), ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, ValueError, OSError) as error:
        print(json.dumps({"client_error": str(error)}))
        sys.exit(1)

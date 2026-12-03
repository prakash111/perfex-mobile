import json
import os
from pathlib import Path

events = Path(os.environ["RUNNER_TEMP"]) / "tests.jsonl"
coverage = Path("coverage/lcov.info")
rows = {}
hidden = set()
if events.exists():
    for line in events.read_text().splitlines():
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if isinstance(event, dict) and event.get("type") == "testDone":
            if event.get("hidden"):
                hidden.add(event["testID"])
            rows[event["testID"]] = "skipped" if event.get("skipped") else event["result"]
with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
    counts = [result for key, result in rows.items() if key not in hidden]
    print("Tests:", {k: counts.count(k) for k in set(counts)} if counts else "not reported", file=summary)
    hits = [int(line.split(",")[1]) for line in coverage.read_text().splitlines()
            if line.startswith("DA:")] if coverage.exists() else []
    print("Line coverage:", f"{sum(h > 0 for h in hits)}/{len(hits)} ({sum(h > 0 for h in hits)/len(hits):.1%})" if hits else "not reported", file=summary)

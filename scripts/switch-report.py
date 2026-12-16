"""Summarize local switch attempts without posting any information."""
import json
from collections import Counter
from pathlib import Path

folder = Path.home() / "Library/Logs/VS Code Project Switcher"
counts = Counter()
for name in ("switches.previous.jsonl", "switches.jsonl"):
    file = folder / name
    if not file.exists():
        continue
    with file.open() as records:
        for number, line in enumerate(records, start=1):
            try:
                row = json.loads(line)
                outcome = row["outcome"]
            except (ValueError, KeyError):
                print(f"Unreadable record in {name} line {number}")
                continue
            counts[outcome] += 1
            if outcome == "mismatch":
                print(row["time"], row["source"], row["route"], row["requested"],
                      "→", row.get("observed"), row["elapsedMS"], "ms")
print("Recorded requests:", sum(counts.values()))
for status, count in sorted(counts.items()):
    print(status, count)
observed = counts["confirmed"] + counts["mismatch"]
if observed:
    print(f"Confirmed among observed outcomes: {counts['confirmed']}/{observed} "
          f"({counts['confirmed']/observed:.1%})")

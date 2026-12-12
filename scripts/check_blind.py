"""Run Test it blind against an existing baseline without replacing it."""

from astrohunter import case, scorecard


def main() -> int:
    baseline = case._read(scorecard._folder() / "baseline.json")
    if not baseline:
        print("No saved baseline in", scorecard._folder())
        return 2
    record = scorecard.run()
    comparison = scorecard.compare(record, baseline)
    print(f"Run {record['run']} against baseline {baseline['run']}")
    for key in scorecard.METRICS:
        n, total = record["tally"][key]
        old = baseline.get("tally", {}).get(key)
        previous = f"{old[0]}/{old[1]}" if isinstance(old, list) and len(old) == 2 else "unavailable"
        print(f"{key} {n}/{total}   baseline {previous}")
    print(comparison["detail"])
    return {"passed": 0, "regressed": 1}.get(comparison["status"], 2)


if __name__ == "__main__":
    raise SystemExit(main())

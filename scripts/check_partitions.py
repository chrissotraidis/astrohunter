"""Read two public rows per IRSA partition, with a byte cap. Requires install-analysis.sh."""

import tempfile
from pathlib import Path

from astrohunter import science, verify
from astrohunter.project import Project


def main():
    controls = [
        (dict(survey="neowise", year=1, order=5, pixel=0), "source_id"),
        (dict(survey="ztf_objects", order=3, pixel=257), "oid"),
        (dict(survey="ztf_lc", order=3, pixel=385), "objectid"),
    ]
    with tempfile.TemporaryDirectory() as folder:
        p = Project.create(Path(folder) / "partitions", "Example", "Read archive samples")
        total = 0
        for inputs, key in controls:
            reply = science.run(p, "irsa_partition", dict(inputs, sample=2))
            if reply["status"] != "ok":
                raise RuntimeError(reply["error"])
            r = reply["result"]
            assert r["rows"] >= 2 and len(r["sample"]) == 2
            assert all(row[key] for row in r["sample"])
            assert 0 < r["bytes"] <= 64 * 1024**2
            total += r["bytes"]
            print(inputs["survey"], r["rows"], "rows in file,", r["bytes"], "bytes read", flush=True)
        assert verify.egress_summary(p)["total_bytes"] == total


if __name__ == "__main__":
    main()

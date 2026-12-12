"""Compare a project handed over with the original: the case record read back with its seals checked, every archive
file against the SHA-256 in observations.json, and the notes, reports and decisions."""
import hashlib, json, sys
from pathlib import Path
from astrohunter import case
from astrohunter.project import Project

original, received = (Path(a).expanduser() for a in sys.argv[1:3])

def digest(root, rel):
    f = root / rel
    return hashlib.sha256(f.read_bytes()).hexdigest() if f.exists() else None

a, b = case.load(Project(original)), case.load(Project(received))   # load checks every prediction against its seal
for key in ("target", "observations", "predictions", "reveals"):
    print(key, "same" if a[key] == b[key] else "DIFFERENT")
print("decisions", "same" if a["decisions"] == b["decisions"] else f"original {len(a['decisions'])}, received {len(b['decisions'])}")
bad = [o["id"] for o in b["observations"] if digest(received, f"data/archive/{o['product']}") != o["sha256"]]
print("archive files checked against their SHA-256:", len(b["observations"]), "mismatched:", bad or "none")
for rel in ["case/follow-up.json", "case/decisions.json", "case/checks.json", "case/opinions.json", "case/reasons.json", "RESEARCH.md", *sorted(str(p.relative_to(original)) for p in (original / "case" / "windows").rglob("*.json")),
            *sorted(str(p.relative_to(original)) for p in (original / "notes").glob("*.md")), *sorted(str(p.relative_to(original)) for p in (original / "reports").glob("*") if p.is_file())]:
    same = digest(original, rel) == digest(received, rel)
    if not same:
        print("differs:", rel)
print("files compared: windows, notes, reports, follow-up, decision history, checks, opinions, reasons, research record")

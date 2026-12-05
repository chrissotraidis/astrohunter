"""Make app/Sources/AstroHunter/TESSCoverage.swift: how many TESS sectors have looked at each 2-degree cell of the sky,
for the all-sky map in New project. Computed offline with tess-point (Burke et al. 2020), the TESS team's pointing tool,
through the latest sector MAST's TESScut serves, given as LAST_SECTOR.

    uv run --with tess-point python scripts/make_tess_coverage.py
"""

from pathlib import Path

import numpy as np
import tess_stars2px

LAST_SECTOR = 110   # the newest sector TESScut listed for TIC 1504460's field on 5 December 2026
CELL_DEG = 2
OUT = Path(__file__).resolve().parents[1] / "app" / "Sources" / "AstroHunter" / "TESSCoverage.swift"
DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"


def main() -> None:
    ras = np.arange(CELL_DEG / 2, 360, CELL_DEG)
    decs = np.arange(-90 + CELL_DEG / 2, 90, CELL_DEG)
    ra_grid, dec_grid = np.meshgrid(ras, decs)
    ra_flat, dec_flat = ra_grid.ravel(), dec_grid.ravel()
    ids = np.arange(ra_flat.size)
    found_id, *_, sector, _camera, _ccd, _col, _row, _scinfo = tess_stars2px.tess_stars2px_function_entry(ids, ra_flat, dec_flat)
    counts = np.zeros(ra_flat.size, dtype=int)
    seen = set()
    for i, s in zip(found_id, sector):
        if 0 < s <= LAST_SECTOR and (i, s) not in seen:
            seen.add((i, s))
            counts[i] += 1
    rows = ["".join(DIGITS[min(c, len(DIGITS) - 1)] for c in counts.reshape(decs.size, ras.size)[r]) for r in range(decs.size)]
    body = "\n".join(f'        "{row}",' for row in rows)
    OUT.write_text(f'''// Made by scripts/make_tess_coverage.py with tess-point. Do not edit by hand.

/// How many TESS sectors, through sector {LAST_SECTOR}, have looked at each {CELL_DEG}° cell of the sky: one row per
/// {CELL_DEG}° of Dec from the south pole up, one character per {CELL_DEG}° of RA from RA 0, counted 0-9 then a-z.
enum TESSCoverage {{
    static let lastSector = {LAST_SECTOR}
    static let cellDegrees = {CELL_DEG}.0
    static let rows: [String] = [
{body}
    ]

    /// How many sectors have looked at the cell holding a position.
    static func sectors(ra: Double, dec: Double) -> Int {{
        let row = min(max(Int((dec + 90) / cellDegrees), 0), rows.count - 1)
        let cells = Array(rows[row])
        let column = min(max(Int(ra.truncatingRemainder(dividingBy: 360) / cellDegrees), 0), cells.count - 1)
        return Array("0123456789abcdefghijklmnopqrstuvwxyz").firstIndex(of: cells[column]) ?? 0
    }}
}}
''')
    covered = (counts > 0).mean()
    print(f"{OUT.name}: {covered:.1%} of cells seen by TESS through sector {LAST_SECTOR}")


if __name__ == "__main__":
    main()

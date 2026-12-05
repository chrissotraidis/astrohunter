"""Cut a terrain into tiles and keep the coverage map: what has been looked at, and what could not be."""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from . import system
from . import terrain as T
from .project import Project
from .sources import project_bbox, to_lonlat

VERDICTS = ("nothing", "natural", "modern", "possible", "built")
MIN_PIXELS = 1000
PAD_M = 24  # context around a tile so filters behave at its edges


def make_tiles(p: Project, terrain_id: str, tile_m: float = 250, overlap_m: float = 25) -> dict:
    meta = p.load("terrains", {})[terrain_id]
    res = meta["res"]
    _, gap, outside = T.load_terrain(p.path(meta["file"]))
    blind = (gap > T.GAP_M) & ~outside
    rows, cols = gap.shape
    size, step = int(tile_m / res), int((tile_m - overlap_m) / res)
    tiles = p.load("tiles", {})
    new: dict[str, dict] = {}
    added = unreadable = 0
    for i, r in enumerate(range(0, max(rows - size // 4, 1), step)):
        for j, c in enumerate(range(0, max(cols - size // 4, 1), step)):
            tid = f"{terrain_id}-r{i:03d}c{j:03d}"
            if tid in tiles:
                continue
            window = blind[r:r + size, c:c + size]
            surveyed = int((~outside[r:r + size, c:c + size]).sum())
            if surveyed < 0.02 * window.size:
                continue  # outside the survey
            no_data = float(window.sum()) / surveyed
            bad = no_data > 0.5
            new[tid] = {"terrain": terrain_id, "window": [r, c, int(window.shape[0]), int(window.shape[1])],
                        "status": "unreadable" if bad else "unscreened",
                        "share_without_ground_data": round(no_data, 2)}
            added += 1
            unreadable += bad
    # Added under the lock, so verdicts recorded meanwhile by helpers on other tiles are kept.
    with p.change("tiles", {}) as tiles:
        for tid, t in new.items():
            tiles.setdefault(tid, t)
    for tid in new:
        cached_tile(p, tid)
    with p.change("tiles", {}):
        pass  # saved again so anything watching the project sees the finished images
    return {"tiles_added": added, "unreadable": int(unreadable)}


def save_find_picture(p: Project, cid: str, tile_id: str, at: tuple[float, float]) -> Path:
    """A find's picture for its record and card: its whole tile with the find ringed, 640 px as a JPEG (about 90 KB,
    against 600 KB as a 1000 px PNG; a sweep makes thousands, and each is kept in the project's history too)."""
    f = p.path("candidates", "img", f"{cid}-relief.jpg")
    f.parent.mkdir(parents=True, exist_ok=True)
    tile_image(p, tile_id, "composite", mark=at).resize((640, 640), Image.LANCZOS).convert("RGB").save(f, "JPEG", quality=85)
    return f


def tile_image(p: Project, tile_id: str, style: str = "composite", mark: tuple[float, float] | None = None) -> Image.Image:
    tile = p.load("tiles", {})[tile_id]
    meta = p.load("terrains", {})[tile["terrain"]]
    res = meta["res"]
    r, c, h, w = tile["window"]
    pad = int(PAD_M / res)
    r0, c0 = max(r - pad, 0), max(c - pad, 0)
    layers = T.load_terrain(p.path(meta["file"]), (r0, c0, h + (r - r0) + pad, w + (c - c0) + pad))
    img = T.render(*layers, res, style).crop((c - c0, r - r0, c - c0 + w, r - r0 + h))
    # A 1 m ground model gives a 250 m tile only 250 pixels, so a 6 m mound is 6 pixels: too small for a model to see.
    # Draw every tile at least 1000 pixels across. Positions on it are fractions, so nothing else changes.
    if max(img.size) < MIN_PIXELS:
        k = -(-MIN_PIXELS // max(img.size))
        img = img.resize((img.width * k, img.height * k), Image.LANCZOS)
        w, h = img.width, img.height
    if mark:
        img = img.convert("RGB")
        x, y, rad = mark[0] * w, mark[1] * h, max(w, h) * 0.035
        ImageDraw.Draw(img).ellipse([x - rad, y - rad, x + rad, y + rad], outline=(80, 160, 255), width=3)
    return img


def cached_tile(p: Project, tile_id: str, style: str = "composite") -> Path:
    f = p.path("data", "tiles", f"{tile_id}-{style}.png")
    if not f.exists():
        tile_image(p, tile_id, style).save(f)
    return f


# The views a person can switch between when deciding a find, in the order of the keys 1 to 6.
FIND_VIEWS = ("composite", "relief_small", "sky_view", "hillshade", "positive_openness", "negative_openness",
              "vat", "msrm", "local_dominance")


def find_views(p: Project, cid: str, metres: float = 60.0, size: int = 480, styles: tuple[str, ...] = FIND_VIEWS,
               suffix: str = "") -> dict:
    """Close views of one find, every one the same square of ground (metres across, the find in the middle and
    ringed as on its record), in each style. Kept under data/views, out of the project's history. Views already
    drawn are not drawn again."""
    loc = p.load("locations", {})[cid]
    tile = p.load("tiles", {})[loc["tile"]]
    meta = p.load("terrains", {})[tile["terrain"]]
    res = meta["res"]
    out_dir = p.path("data", "views")
    out_dir.mkdir(parents=True, exist_ok=True)
    files = {s: out_dir / f"{cid}-{s}{suffix}.png" for s in styles}
    todo = [s for s, f in files.items() if not f.exists()]
    if todo:
        import rasterio
        r, c, h, w = tile["window"]
        cy, cx = r + loc["y"] * h, c + loc["x"] * w
        half, pad = int(round(metres / 2 / res)), int(PAD_M / res)
        with rasterio.open(p.path(meta["file"])) as src:
            rows, cols = src.height, src.width
        r0, c0 = max(int(cy) - half - pad, 0), max(int(cx) - half - pad, 0)
        r1, c1 = min(int(cy) + half + pad, rows), min(int(cx) + half + pad, cols)
        layers = T.load_terrain(p.path(meta["file"]), (r0, c0, r1 - r0, c1 - c0))
        # The same ring as the record's picture: 3.5% of the tile's width, in metres, drawn at this scale.
        ring = 0.035 * w * res / metres * size
        box = (int(cx) - half - c0, int(cy) - half - r0, int(cx) + half - c0, int(cy) + half - r0)
        for s in todo:
            img = T.render(*layers, res, s).crop(box).resize((size, size), Image.LANCZOS).convert("RGB")
            ImageDraw.Draw(img).ellipse([size / 2 - ring, size / 2 - ring, size / 2 + ring, size / 2 + ring],
                                        outline=(80, 160, 255), width=3)
            img.save(files[s])
    out = {"metres": metres, "views": {s: p.rel(f) for s, f in files.items()}}
    if not suffix:
        out["surface"] = p.rel(find_surface(p, cid))
    return out


def find_surface(p: Project, cid: str, metres: float = 120.0, cells: int = 120) -> Path:
    """The bare ground around a find as a grid of heights for the 3D view: a square metres across, cells a side, in
    metres above its lowest point, row by row from the north. Kept under data/views; nothing in it says where it is."""
    f = p.path("data", "views", f"{cid}-surface.json")
    if f.exists():
        return f
    from scipy import ndimage
    loc = p.load("locations", {})[cid]
    tile = p.load("tiles", {})[loc["tile"]]
    meta = p.load("terrains", {})[tile["terrain"]]
    res = meta["res"]
    r, c, h, w = tile["window"]
    cy, cx = int(r + loc["y"] * h), int(c + loc["x"] * w)
    half = int(round(metres / 2 / res))
    import rasterio
    with rasterio.open(p.path(meta["file"])) as src:
        rows, cols = src.height, src.width
    r0, c0 = max(cy - half, 0), max(cx - half, 0)
    r1, c1 = min(cy + half, rows), min(cx + half, cols)
    dtm, _, _ = T.load_terrain(p.path(meta["file"]), (r0, c0, r1 - r0, c1 - c0))
    z = np.where(np.isfinite(dtm), dtm, np.nanmedian(dtm)).astype(np.float64)
    z = ndimage.zoom(z, (cells / z.shape[0], cells / z.shape[1]), order=1)
    z -= float(z.min())
    across = ((c1 - c0) * res, (r1 - r0) * res)
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(json.dumps({"width_m": round(across[0], 1), "height_m": round(across[1], 1), "cells": [int(z.shape[1]), int(z.shape[0])],
                             "find": [round((cx - c0) / max(c1 - c0, 1), 3), round((cy - r0) / max(r1 - r0, 1), 3)],
                             "z": [round(float(v), 2) for v in z.ravel()]}), encoding="utf-8", newline="\n")
    return f


def tile_xy(p: Project, tile_id: str, fx: float, fy: float) -> tuple[float, float, int]:
    """A point given as fractions of a tile image (0,0 top left; 1,1 bottom right) to projected metres."""
    tile = p.load("tiles", {})[tile_id]
    meta = p.load("terrains", {})[tile["terrain"]]
    r, c, h, w = tile["window"]
    x0, _, _, y1 = meta["box"]
    return x0 + (c + fx * w) * meta["res"], y1 - (r + fy * h) * meta["res"], meta["epsg"]


def tile_lonlat(p: Project, tile_id: str, fx: float, fy: float) -> tuple[float, float]:
    x, y, epsg = tile_xy(p, tile_id, fx, fy)
    lon, lat = to_lonlat(epsg, x, y)
    return float(lon), float(lat)


def place(p: Project, lon: float, lat: float) -> tuple[str, float, float] | None:
    """The tile a lon/lat point falls on, and the point as fractions of it, or None when it is off the project's ground."""
    terrains = p.load("terrains", {}) or {}
    for tile_id, tile in (p.load("tiles", {}) or {}).items():
        meta = terrains.get(tile["terrain"])
        if not meta:
            continue
        x, y = project_bbox([lon, lat, lon, lat], meta["epsg"])[:2]
        x0, _, _, y1 = meta["box"]
        col, row = (x - x0) / meta["res"], (y1 - y) / meta["res"]
        r, c, h, w = tile["window"]
        if r <= row < r + h and c <= col < c + w:
            return tile_id, (col - c) / w, (row - r) / h
    return None


SHADE_RGBA, SHORE_RGBA = (70, 150, 255, 110), (140, 200, 255, 235)


def shade_below(p: Project, height_m: float | None = None) -> dict:
    """Shade the ground below a height on every tile, to follow an old lake level or a flood line. Each tile gets a
    see-through picture beside its others ({tile}-below.png): blue below the height, a brighter edge where the ground
    crosses it, clear above. Returns the height, the range of the ground's heights (1st to 99th percentile) to choose
    from, and the share of the ground below. With no height, the ground's median is used, so half of it is shaded."""
    terrains = p.load("terrains", {}) or {}
    grids = {}
    for tid, meta in terrains.items():
        dtm, _, outside = T.load_terrain(p.path(meta["file"]))
        grids[tid] = (dtm, np.isfinite(dtm) & ~outside)
    if not grids:
        raise ValueError("The project has no ground yet.")
    ground = np.concatenate([dtm[ok] for dtm, ok in grids.values()])
    low, high = (float(v) for v in np.percentile(ground, [1, 99]))
    if height_m is None:
        height_m = float(np.median(ground))
    for tile_id, tile in (p.load("tiles", {}) or {}).items():
        dtm, ok = grids[tile["terrain"]]
        r, c, h, w = tile["window"]
        below = ok[r:r + h, c:c + w] & (dtm[r:r + h, c:c + w] < height_m)
        # The shore: cells below the height with a neighbour above it
        inner = below.copy()
        inner[1:, :] &= below[:-1, :]; inner[:-1, :] &= below[1:, :]
        inner[:, 1:] &= below[:, :-1]; inner[:, :-1] &= below[:, 1:]
        rgba = np.zeros((h, w, 4), np.uint8)
        rgba[below] = SHADE_RGBA
        rgba[below & ~inner] = SHORE_RGBA
        Image.fromarray(rgba, "RGBA").save(p.path("data", "tiles", f"{tile_id}-below.png"))
    return {"height_m": round(height_m, 2), "low_m": round(low, 2), "high_m": round(high, 2),
            "share_below": round(float((ground < height_m).mean()), 3)}


def next_unscreened(p: Project, n: int = 8) -> list[str]:
    return [tid for tid, t in p.load("tiles", {}).items() if t["status"] == "unscreened"][:n]


def record_verdict(p: Project, tile_id: str, verdict: str, note: str, model: str) -> dict:
    if verdict not in VERDICTS:
        raise ValueError(f"verdict must be one of {VERDICTS}")
    with p.change("tiles", {}) as tiles:
        tile = tiles[tile_id]
        if tile["status"] == "unreadable":
            raise ValueError("This tile has too little ground data to judge. It stays unreadable.")
        tile.update(status="screened", verdict=verdict, note=note, model=model)
    return tile


def coverage(p: Project) -> dict:
    tiles = p.load("tiles", {}).values()
    out = {"tiles": len(tiles)}
    for key in ("unscreened", "screened", "unreadable"):
        out[key] = sum(t["status"] == key for t in tiles)
    out["verdicts"] = {v: sum(t.get("verdict") == v for t in tiles) for v in VERDICTS}
    return out


def mound_spots(p: Project, tile_id: str, min_height_m: float = 0.3) -> tuple[list[dict], Image.Image]:
    """Round rises in a tile, measured from the ground model, and the tile in sky view with each one ringed and numbered.

    Positions are fractions of the tile, as flag_candidate takes them. A spot is a place to look, not a find."""
    from . import mounds
    tile = p.load("tiles", {})[tile_id]
    meta = p.load("terrains", {})[tile["terrain"]]
    res = meta["res"]
    r, c, h, w = tile["window"]
    pad = int((PAD_M + 40) / res)
    r0, c0 = max(r - pad, 0), max(c - pad, 0)
    dtm, gap, outside = T.load_terrain(p.path(meta["file"]), (r0, c0, h + (r - r0) + pad, w + (c - c0) + pad))
    valid = ~((gap > T.GAP_M) | outside.astype(bool))
    spots = []
    for b in mounds.bumps(dtm, res, min_h=min_height_m, valid=valid):
        y, x = b["row"] - (r - r0), b["col"] - (c - c0)
        if 0 <= y < h and 0 <= x < w:
            spots.append({"n": len(spots) + 1, "x": round((x + 0.5) / w, 3), "y": round((y + 0.5) / h, 3),
                          "diameter_m": b["diameter_m"], "height_m": b["height_m"], "roundness": b["roundness"]})
    font, small = system.font(26, system.HELVETICA), system.font(20, system.HELVETICA)
    img = tile_image(p, tile_id, "sky_view").convert("RGB")
    d = ImageDraw.Draw(img)
    for s in spots:
        cx, cy = s["x"] * img.width, s["y"] * img.height
        rad = max(s["diameter_m"] / res / w * img.width / 2 + 6, 14)
        d.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], outline=(255, 170, 40), width=3)
        d.text((cx + rad + 3, cy - rad - 4), str(s["n"]), fill=(255, 210, 90), font=font, stroke_width=3, stroke_fill=(0, 0, 0))
    # Below the tile, a close look at each spot (40 m across, hillshade), so a small rise can be judged.
    if spots:
        shade = tile_image(p, tile_id, "hillshade").convert("RGB")
        cell, per_row = 200, 5
        rows_n = -(-len(spots) // per_row)
        sheet = Image.new("RGB", (img.width, img.height + rows_n * (cell + 30)), (20, 18, 16))
        sheet.paste(img, (0, 0))
        dd = ImageDraw.Draw(sheet)
        span = 40 / res / w * shade.width
        for i, s in enumerate(spots):
            cx, cy = s["x"] * shade.width, s["y"] * shade.height
            crop = shade.crop((int(cx - span / 2), int(cy - span / 2), int(cx + span / 2), int(cy + span / 2))).resize((cell, cell))
            x, y = (i % per_row) * (img.width // per_row) + 6, img.height + (i // per_row) * (cell + 30) + 6
            sheet.paste(crop, (x, y))
            dd.text((x, y + cell + 2), f"{s['n']}: {s['diameter_m']:.0f} m, {s['height_m']:.1f} m high", fill=(230, 220, 205), font=small)
        img = sheet
    return spots, img

"""Optional checks use a separate interpreter. No worker can mark a gate passed."""

from __future__ import annotations

import hashlib
import json
import os
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from astropy.io import fits

from . import case, system
from .project import Project

ANALYSIS = {"irsa_partition", "photutils", "tls", "adam_core"}
METHODS = {
    "irsa_partition": {"url", "etag", "rows", "columns", "bytes", "queries", "sample"},
    "photutils": {"flux", "flux_error", "area_pixels"},
    "tls": {"period_days", "epoch_btjd", "duration_days", "fractional_depth", "SDE", "transits"},
    "adam_core": {"mjd_tdb", "states", "frame", "model"},
    "kbmod": {"tracks"},
    "heliolinc": {"tracklets", "links", "members", "geocentric"},
    "leo": {"transits", "MES", "depth", "false_alarm", "false_positive"},
    "triceratops": {"FPP", "NFPP", "draws", "scenarios"},
}


def interpreter(environment: str = "science") -> Path:
    default = system.support_dir() / environment / ("Scripts/python.exe" if system.WINDOWS else "bin/python")
    return Path(os.environ.get(f"ASTROHUNTER_{environment.upper()}_PYTHON") or default)


def _aperture(p: Project, data: dict) -> dict:
    oid = data["pixel_observation"]
    if not case.openable(p, oid):
        raise ValueError("Choose an opened target pixel file.")
    obs = next(o for o in case.observations(p) if o["id"] == oid)
    if obs["reduction"] != "SPOC target pixels":
        raise ValueError("Supply SPOC target pixels.")
    path = p.path("data", "archive", obs["product"]).resolve()
    if path.parent != p.path("data", "archive").resolve() or path.parent.parent.parent != p.root.resolve():
        raise ValueError("Invalid archive path.")
    with path.open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != obs["sha256"]:
            raise ValueError("Target pixel checksum changed.")
    tic = int(case.target(p)["ids"]["TIC"])
    with fits.open(path) as hdus:
        if int(hdus[0].header["TICID"]) != tic or int(hdus[0].header["SECTOR"]) != int(obs["sector"]):
            raise ValueError("The TESS image belongs to another target or sector.")
        aperture = hdus["APERTURE"]
        y, x = np.nonzero(aperture.data.astype(int) & 2)
        if not len(x):
            raise ValueError("No SPOC aperture recorded.")
        pixels = np.column_stack([x + aperture.header["CRVAL1P"], y + aperture.header["CRVAL2P"]])
    return dict(data, tic=tic, sector=int(obs["sector"]), aperture=pixels.tolist(), pixel_sha256=obs["sha256"])


def run(p: Project, method: str, inputs: dict) -> dict:
    if method not in METHODS or not isinstance(inputs, dict):
        raise ValueError("Choose a supported method and supply a JSON object. See docs/SCIENCE.md.")
    python = interpreter("analysis" if method in ANALYSIS else "science")
    if not python.is_absolute() or not python.is_file():
        return {"status": "could_not_check", "error": "Optional science environment missing. See docs/SCIENCE.md."}
    if method == "triceratops":
        inputs = _aperture(p, inputs)
    encoded = json.dumps(inputs, sort_keys=True, allow_nan=False).encode()
    if len(encoded) > 32_000_000:
        raise ValueError("Limit each science check to 32 MB.")
    worker = Path(__file__).with_name("science_worker.py")
    receipt = {"method": method, "input_sha256": hashlib.sha256(encoded).hexdigest(),
               "worker_sha256": hashlib.sha256(worker.read_bytes()).hexdigest(), "seed": 42}
    env = {k: os.environ[k] for k in ("HOME", "PATH", "USERPROFILE", "SYSTEMROOT", "TEMP", "TMP", "LOCALAPPDATA") if k in os.environ}
    env.update(OMP_NUM_THREADS="1", MPLBACKEND="Agg")
    try:
        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run([str(python), "-I", str(worker), method], input=encoded, cwd=tmp, env=env,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300, check=True, **system.QUIET)
            reply = json.loads(Path(tmp, "result.json").read_text())
        if not isinstance(reply, dict) or not isinstance(reply.get("result"), dict) or not reply.get("version"):
            message = reply.get("error") if isinstance(reply, dict) else None
            raise ValueError(message or "Incomplete science result")
        result = reply["result"]
        if not METHODS[method] <= result.keys() or any(result[k] is None for k in METHODS[method]):
            raise ValueError("Incomplete science result")
        json.dumps(reply, allow_nan=False)
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        return {**receipt, "status": "could_not_check", "error": str(exc), "untrusted": True}
    if method == "irsa_partition":
        from . import verify
        verify.record_egress(p, "irsa-partition", result["bytes"], queries=result["queries"])
    return {**receipt, "status": "ok", "version": reply["version"], "result": reply["result"], "untrusted": True}

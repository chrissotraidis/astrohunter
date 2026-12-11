"""Measure real official API token usage and dollar cost for a sky second opinion (SAFE_LOOP S10).

Builds a small synthetic revealed transit case (TIC 1504460 shape, zero external archive downloads), renders its
evidence packet, and runs one direct official API second opinion under a tight spend cap (default $0.25).

Usage:
    uv run python scripts/measure_api_cost.py --dry-run
    OPENAI_API_KEY=sk-... uv run python scripts/measure_api_cost.py --model openai/gpt-6-luna
    ANTHROPIC_API_KEY=sk-ant-... uv run python scripts/measure_api_cost.py --model anthropic/claude-haiku-5-5
"""

from __future__ import annotations

import argparse
import os
import tempfile
from pathlib import Path

from astrohunter import case, sky_review, spend
from astrohunter.project import Project


def _make_synthetic_case(root: Path) -> Project:
    """Build a synthetic revealed transit case with one held-back TESS window (zero downloads)."""
    p = Project.create(root, "TIC 1504460 (cost check)", "Does a later TESS sector show a dip?")
    case.set_target(p, "TIC 1504460", 123.4567, -45.6789, {"TIC": "1504460"})
    case.add_observation(
        p,
        {
            "id": "TESS-S0062-SPOC",
            "instrument": "TESS",
            "product": "synthetic-lc",
            "url": "https://mast.stsci.edu/synthetic/tic1504460",
            "sha256": "a" * 64,
            "time_system": "BTJD",
            "held_back": True,
            "sector": "62",
            "reduction": "SPOC",
        },
    )
    saved = case.save_prediction(
        p,
        "transit_windows",
        {"duration_hours": 3.5},
        [{"observation_ids": ["TESS-S0062-SPOC"], "center": 3001.25, "time_system": "BTJD"}],
        by="Cost Check Predictor",
    )
    case.reveal(p, saved["id"], by="Cost Check Reviewer")
    case.record_results(
        p,
        saved["id"],
        [{
            "observation_id": "TESS-S0062-SPOC",
            "sector": "62",
            "reduction": "SPOC",
            "center": 3001.25,
            "offset_hours": 0.0,
            "coverage": "adequate",
            "depth_ppt": 2.4,
            "depth_err_ppt": 0.2,
            "snr": 12.0,
        }],
        method="synthetic",
    )
    case.save_window_states(p, saved["id"])
    points = [[round(-12.0 + 0.5 * i, 2), -2.4 if abs(-12.0 + 0.5 * i) <= 1.5 else 0.05 * ((i % 3) - 1)] for i in range(49)]
    case._write(
        p.path("case", "windows", saved["id"], "TESS-S0062-SPOC.json"),
        {"sector": "62", "reduction": "SPOC", "center": 3001.25, "points": points},
    )
    return p


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Measure real official API cost for a sky second opinion.")
    parser.add_argument("--model", default="openai/gpt-6-luna", help="Official API model id (low-cost models only).")
    parser.add_argument("--cap", type=float, default=0.25, help="Hard USD spend cap for this check (default $0.25).")
    parser.add_argument("--dry-run", action="store_true", help="Build the synthetic case and evidence packet without calling an API.")
    args = parser.parse_args(argv)

    if "opus" in args.model.lower():
        raise SystemExit("Refusing Opus for a cost check (use a low-cost model).")

    os.environ["ASTROHUNTER_SPEND_CAP_USD"] = f"{args.cap:.4f}"
    spend.reset_session()

    with tempfile.TemporaryDirectory(prefix="astrohunter-cost-") as tmp:
        p = _make_synthetic_case(Path(tmp) / "cost-check")
        images, question, shown = sky_review.evidence(p)
        if args.dry_run:
            in_rate, out_rate = spend.price_for(args.model)
            print(
                f"Dry run ready: synthetic TIC 1504460 case with {len(images)} picture(s) and "
                f"{len(question)} prompt chars for {args.model} (${in_rate}/1M in, ${out_rate}/1M out, cap ${args.cap:.2f})."
            )
            return 0

        res = sky_review.second_opinion(str(p.root), [(args.model, args.model)])
        summary = spend.summary(p)
        print(f"Model:          {args.model}")
        print(f"Answered:       {bool(res.get('opinion'))}")
        print(f"Tokens:         {summary['input_tokens']} in / {summary['output_tokens']} out")
        print(f"Second opinion: ${summary['usd']:.4f} (cap ${args.cap:.2f})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

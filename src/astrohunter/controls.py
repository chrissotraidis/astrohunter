"""Deterministic statistical controls and vetting suite (G2/G3/G4, Apache-2.0 clean, WAVE_LOOP W3).

Implements the statistical failure-mode guards distilled from the Dec 2026 discovery wave:
- Inverted light-curve null + odd/even & phase-0.5 secondary eclipse checks (TESS / Kepler / Roman transits)
- Multi-night episode collapsing + season-preserving permutation null + out-of-sample period test
- Decoy-path / shifted-stack empirical noise calibration (catching correlated-noise overestimates)
- Time-shuffled epoch null for moving-object tracklets
- Synthetic transit dip injection–recovery (completeness and parameter bias)
- Transparent blend / false-positive probability (FPP) heuristic with optional MIT `triceratops` hook"""

from __future__ import annotations

import math
from typing import Sequence

import numpy as np


def _box_depth_and_snr(time: np.ndarray, flux: np.ndarray, period: float, epoch: float, duration_days: float) -> tuple[float, float, int]:
    """Measure box dip depth (ppt) and S/N around phase 0 of (period, epoch)."""
    phase = ((time - epoch + 0.5 * period) % period) - 0.5 * period
    in_tr = np.abs(phase) <= 0.5 * duration_days
    out_tr = (np.abs(phase) > 1.0 * duration_days) & (np.abs(phase) <= 4.0 * duration_days)
    if out_tr.sum() < 10:
        out_tr = ~in_tr
    n_in = int(in_tr.sum())
    if n_in < 3 or int(out_tr.sum()) < 5:
        return 0.0, 0.0, n_in
    base = float(np.nanmedian(flux[out_tr]))
    if not np.isfinite(base) or base == 0:
        return 0.0, 0.0, n_in
    in_med = float(np.nanmedian(flux[in_tr]))
    depth_ppt = (base - in_med) / abs(base) * 1000.0
    mad = float(np.nanmedian(np.abs(flux[out_tr] - base)))
    sigma_pt = 1.4826 * mad / abs(base) * 1000.0
    if sigma_pt <= 0:
        sigma_pt = float(np.nanstd(flux[out_tr])) / abs(base) * 1000.0
    err = sigma_pt / math.sqrt(max(1, n_in)) if sigma_pt > 0 else 0.0
    snr = depth_ppt / err if err > 0 else 0.0
    return round(depth_ppt, 4), round(snr, 3), n_in


def inverted_light_curve_null(
    time: Sequence[float],
    flux: Sequence[float],
    period_days: float,
    epoch: float,
    duration_hours: float,
) -> dict:
    """G3 transit null + EB checks: compare real transit dip against the inverted light curve,
    odd vs. even transit depths, and a phase-0.5 secondary eclipse."""
    t = np.asarray(time, dtype=float)
    f = np.asarray(flux, dtype=float)
    good = np.isfinite(t) & np.isfinite(f)
    t, f = t[good], f[good]
    if len(t) < 20 or period_days <= 0 or duration_hours <= 0:
        return {"status": "untested", "reason": "Too few valid cadences or invalid period/duration."}

    dur_days = duration_hours / 24.0
    depth, snr, n_in = _box_depth_and_snr(t, f, period_days, epoch, dur_days)
    med = float(np.nanmedian(f))
    inv_depth, inv_snr, _ = _box_depth_and_snr(t, 2.0 * med - f, period_days, epoch, dur_days)

    # Secondary eclipse at phase 0.5
    sec_depth, sec_snr, _ = _box_depth_and_snr(t, f, period_days, epoch + 0.5 * period_days, dur_days)

    # Odd vs even transits
    cycle = np.floor((t - epoch + 0.5 * period_days) / period_days).astype(int)
    odd_mask = (cycle % 2) != 0
    even_mask = (cycle % 2) == 0
    odd_depth, odd_snr, n_odd = _box_depth_and_snr(t[odd_mask], f[odd_mask], period_days, epoch, dur_days) if odd_mask.sum() >= 10 else (0.0, 0.0, 0)
    even_depth, even_snr, n_even = _box_depth_and_snr(t[even_mask], f[even_mask], period_days, epoch, dur_days) if even_mask.sum() >= 10 else (0.0, 0.0, 0)
    odd_even_diff_ppt = abs(odd_depth - even_depth) if (n_odd >= 3 and n_even >= 3) else None
    odd_even_sigma = None
    if odd_even_diff_ppt is not None and (odd_snr > 0 and even_snr > 0):
        odd_err = abs(odd_depth / odd_snr)
        even_err = abs(even_depth / even_snr)
        comb = math.hypot(odd_err, even_err)
        odd_even_sigma = round(odd_even_diff_ppt / comb, 2) if comb > 0 else 0.0

    flags = []
    if inv_snr >= max(3.0, 0.75 * max(snr, 0.0)):
        flags.append(f"inverted light curve yields comparable S/N ({inv_snr:.1f} vs {snr:.1f})")
    if sec_snr >= 3.0 and sec_depth > 0:
        flags.append(f"phase-0.5 secondary dip detected (depth {sec_depth:.2f} ppt, S/N {sec_snr:.1f})")
    if odd_even_sigma is not None and odd_even_sigma >= 3.0:
        flags.append(f"odd/even transit depth mismatch ({odd_even_sigma:.1f} sigma)")

    status = "passed" if (snr >= 3.0 and not flags) else "failed"
    return {
        "status": status,
        "measured": {
            "depth_ppt": depth,
            "snr": snr,
            "in_transit_points": n_in,
            "inverted_depth_ppt": inv_depth,
            "inverted_snr": inv_snr,
            "secondary_depth_ppt": sec_depth,
            "secondary_snr": sec_snr,
            "odd_depth_ppt": odd_depth,
            "even_depth_ppt": even_depth,
            "odd_even_sigma": odd_even_sigma,
        },
        "flags": flags,
    }


def collapse_episodes_and_test_period(
    times: Sequence[float],
    dip_flags: Sequence[bool],
    period_days: float,
    *,
    merge_gap_days: float = 10.0,
    n_permutations: int = 200,
    seed: int = 42,
) -> dict:
    """Collapse multi-night dips into independent episodes, compute Rayleigh concentration on episodes,
    run a season-preserving permutation null, and check out-of-sample phase consistency (Sec. 3E)."""
    t = np.asarray(times, dtype=float)
    d = np.asarray(dip_flags, dtype=bool)
    order = np.argsort(t)
    t, d = t[order], d[order]
    if len(t) < 6 or period_days <= 0:
        return {"status": "untested", "reason": "Too few observations or invalid period."}

    def _collapse(ts: np.ndarray, flags: np.ndarray) -> np.ndarray:
        dip_t = ts[flags]
        if len(dip_t) == 0:
            return np.array([], dtype=float)
        episodes = []
        cluster = [dip_t[0]]
        for x in dip_t[1:]:
            if x - cluster[-1] <= merge_gap_days:
                cluster.append(x)
            else:
                episodes.append(float(np.median(cluster)))
                cluster = [x]
        episodes.append(float(np.median(cluster)))
        return np.asarray(episodes, dtype=float)

    def _rayleigh(ep: np.ndarray) -> float:
        if len(ep) < 2:
            return 0.0
        ang = 2.0 * math.pi * ((ep % period_days) / period_days)
        return float(math.hypot(float(np.mean(np.cos(ang))), float(np.mean(np.sin(ang)))))

    episodes = _collapse(t, d)
    n_ep = len(episodes)
    if n_ep < 4:
        return {
            "status": "untested",
            "reason": f"Only {n_ep} independent episode(s) after collapsing {int(d.sum())} dip night(s) (need >=4).",
            "measured": {"dip_nights": int(d.sum()), "independent_episodes": n_ep},
        }

    r_obs = _rayleigh(episodes)
    rng = np.random.default_rng(seed)
    # Season-preserving permutation null: permute dip labels across the actual observed timestamps
    # and re-collapse into episodes each trial so seasonal windowing is preserved identically.
    r_null = []
    for _ in range(n_permutations):
        perm = rng.permutation(d)
        ep_null = _collapse(t, perm)
        r_null.append(_rayleigh(ep_null))
    r_null_arr = np.asarray(r_null, dtype=float)
    p_perm = float((np.sum(r_null_arr >= r_obs) + 1) / (n_permutations + 1))

    # Out-of-sample split: fit mean phase on first half, measure fraction of second half within +-0.25 cycle
    mid = n_ep // 2
    first_ang = 2.0 * math.pi * ((episodes[:mid] % period_days) / period_days)
    mean_ang = math.atan2(float(np.mean(np.sin(first_ang))), float(np.mean(np.cos(first_ang))))
    second_ang = 2.0 * math.pi * ((episodes[mid:] % period_days) / period_days)
    delta = np.abs(np.angle(np.exp(1j * (second_ang - mean_ang)))) / (2.0 * math.pi)
    oos_in_half = float(np.mean(delta <= 0.25))

    status = "passed" if (p_perm <= 0.05 and oos_in_half >= 0.6) else "failed"
    return {
        "status": status,
        "measured": {
            "dip_nights": int(d.sum()),
            "independent_episodes": n_ep,
            "period_days": round(float(period_days), 5),
            "rayleigh_r": round(r_obs, 4),
            "season_preserving_p": round(p_perm, 4),
            "out_of_sample_window_fraction": round(oos_in_half, 3),
        },
    }


def decoy_path_noise_check(
    frames: Sequence[np.ndarray],
    target_positions: Sequence[tuple[float, float]],
    decoy_offsets: Sequence[tuple[float, float]],
    *,
    aperture_radius: float = 2.0,
) -> dict:
    """Measure stacked flux along a claimed track vs. shifted decoy paths (Sec. 3C PSDN01 audit lesson).

    Returns both formal pixel noise and empirical decoy-path noise plus `noise_inflation_ratio`,
    so correlated background structure cannot masquerade as a high-sigma stacked precovery."""
    imgs = [np.asarray(im, dtype=float) for im in frames]
    if not imgs or len(imgs) != len(target_positions) or not decoy_offsets:
        return {"status": "untested", "reason": "Need frames, matching target_positions, and decoy_offsets."}

    h, w = imgs[0].shape
    yy, xx = np.mgrid[0:h, 0:w]

    def _stack_flux(dx: float, dy: float) -> float | None:
        vals = []
        for im, (x0, y0) in zip(imgs, target_positions):
            cx, cy = x0 + dx, y0 + dy
            if cx < aperture_radius or cx >= w - aperture_radius or cy < aperture_radius or cy >= h - aperture_radius:
                return None
            ap = (xx - cx) ** 2 + (yy - cy) ** 2 <= aperture_radius ** 2
            ann = ((xx - cx) ** 2 + (yy - cy) ** 2 >= (aperture_radius + 2.0) ** 2) & (
                (xx - cx) ** 2 + (yy - cy) ** 2 <= (aperture_radius + 5.0) ** 2
            )
            bg = float(np.nanmedian(im[ann])) if ann.any() else float(np.nanmedian(im))
            vals.append(float(np.nansum(im[ap] - bg)))
        return float(np.mean(vals))

    target_flux = _stack_flux(0.0, 0.0)
    if target_flux is None:
        return {"status": "untested", "reason": "Target track falls too close to image edge."}

    decoy_fluxes = [v for dx, dy in decoy_offsets if (v := _stack_flux(dx, dy)) is not None]
    if len(decoy_fluxes) < 4:
        return {"status": "untested", "reason": f"Only {len(decoy_fluxes)} valid decoy path(s) fit inside frames (need >=4)."}

    dec_arr = np.asarray(decoy_fluxes, dtype=float)
    sigma_decoy = float(np.std(dec_arr, ddof=1))
    # Formal pixel-level RMS expectation for aperture mean across N frames
    n_ap = int(np.sum((xx - w / 2.0) ** 2 + (yy - h / 2.0) ** 2 <= aperture_radius ** 2))
    pix_stds = [float(np.nanstd(im)) for im in imgs]
    sigma_pixel = float(np.mean(pix_stds)) * math.sqrt(max(1, n_ap)) / math.sqrt(len(imgs))
    inflation = round(sigma_decoy / sigma_pixel, 3) if sigma_pixel > 0 else None
    snr_empirical = round((target_flux - float(np.mean(dec_arr))) / sigma_decoy, 3) if sigma_decoy > 0 else 0.0
    snr_formal = round(target_flux / sigma_pixel, 3) if sigma_pixel > 0 else 0.0

    return {
        "status": "passed" if snr_empirical >= 3.0 else "failed",
        "measured": {
            "target_flux": round(target_flux, 4),
            "decoy_count": len(decoy_fluxes),
            "decoy_mean": round(float(np.mean(dec_arr)), 4),
            "sigma_decoy": round(sigma_decoy, 4),
            "sigma_pixel": round(sigma_pixel, 4),
            "noise_inflation_ratio": inflation,
            "snr_empirical": snr_empirical,
            "snr_formal": snr_formal,
        },
    }


def shuffled_tracklet_null(
    epochs_mjd: Sequence[float],
    detections_per_epoch: Sequence[Sequence[tuple[float, float]]],
    *,
    max_residual_px: float = 1.5,
    max_rate_px_per_day: float = 200.0,
    n_shuffles: int = 20,
    seed: int = 42,
) -> dict:
    """G3 moving-object null: count linear tracklets linking one detection per epoch on true timestamps
    vs. time-shuffled epochs (as in Pinho 1083 and Roman 1020)."""
    ep = np.asarray(epochs_mjd, dtype=float)
    n_ep = len(ep)
    if n_ep < 3 or len(detections_per_epoch) != n_ep:
        return {"status": "untested", "reason": "Need at least 3 epochs with per-epoch detections."}

    def _count_linear(ts: np.ndarray) -> int:
        order = np.argsort(ts)
        ts_s = ts[order]
        dets_s = [list(detections_per_epoch[i]) for i in order]
        dt_total = float(ts_s[-1] - ts_s[0])
        if dt_total <= 0:
            return 0
        found = 0
        t0 = ts_s[0]
        for x0, y0 in dets_s[0]:
            for x1, y1 in dets_s[-1]:
                vx = (x1 - x0) / dt_total
                vy = (y1 - y0) / dt_total
                if math.hypot(vx, vy) > max_rate_px_per_day:
                    continue
                ok = True
                for k in range(1, n_ep - 1):
                    px = x0 + vx * (ts_s[k] - t0)
                    py = y0 + vy * (ts_s[k] - t0)
                    if not any(math.hypot(dx - px, dy - py) <= max_residual_px for dx, dy in dets_s[k]):
                        ok = False
                        break
                if ok:
                    found += 1
        return found

    real_tracks = _count_linear(ep)
    rng = np.random.default_rng(seed)
    false_tracks = 0
    for _ in range(n_shuffles):
        perm = ep.copy()
        # Ensure permutation actually changes time ordering
        for _ in range(5):
            rng.shuffle(perm)
            if not np.allclose(perm, ep):
                break
        false_tracks += _count_linear(perm)

    mean_false = false_tracks / max(1, n_shuffles)
    fpr = round(mean_false / max(1, real_tracks), 4) if real_tracks > 0 else 0.0
    return {
        "status": "passed" if (real_tracks > 0 and mean_false < 0.25 * real_tracks) else "failed",
        "measured": {
            "real_tracks": real_tracks,
            "shuffles": n_shuffles,
            "total_shuffled_false_tracks": false_tracks,
            "mean_false_tracks_per_shuffle": round(mean_false, 4),
            "false_positive_rate": fpr,
        },
    }


def injection_recovery_transit(
    time: Sequence[float],
    flux: Sequence[float],
    period_days: float,
    duration_hours: float,
    depth_ppt: float,
    *,
    n_trials: int = 20,
    snr_threshold: float = 3.0,
    seed: int = 42,
) -> dict:
    """G4 injection–recovery: inject synthetic box transits at random epochs into real light curve noise
    and measure recovery completeness and fractional depth bias."""
    t = np.asarray(time, dtype=float)
    f = np.asarray(flux, dtype=float)
    good = np.isfinite(t) & np.isfinite(f)
    t, f = t[good], f[good]
    if len(t) < 20 or period_days <= 0 or duration_hours <= 0 or depth_ppt <= 0:
        return {"status": "untested", "reason": "Invalid light curve or injection parameters."}

    dur_days = duration_hours / 24.0
    base = float(np.nanmedian(f))
    rng = np.random.default_rng(seed)
    t_min, t_max = float(t.min()), float(t.max())
    recovered = 0
    biases = []
    valid_trials = 0
    for _ in range(n_trials):
        ep = float(rng.uniform(t_min, t_min + min(period_days, max(0.1, t_max - t_min))))
        phase = ((t - ep + 0.5 * period_days) % period_days) - 0.5 * period_days
        in_tr = np.abs(phase) <= 0.5 * dur_days
        if int(in_tr.sum()) < 3:
            continue
        valid_trials += 1
        injected = f.copy()
        injected[in_tr] -= base * (depth_ppt / 1000.0)
        meas_depth, snr, _ = _box_depth_and_snr(t, injected, period_days, ep, dur_days)
        if snr >= snr_threshold and meas_depth > 0:
            recovered += 1
            biases.append((meas_depth - depth_ppt) / depth_ppt)

    if valid_trials == 0:
        return {"status": "untested", "reason": "No injected trial had >=3 in-transit cadences."}
    completeness = round(recovered / valid_trials, 3)
    mean_bias = round(float(np.mean(biases)), 4) if biases else None
    return {
        "status": "passed" if completeness >= 0.7 else "failed",
        "measured": {
            "injected_depth_ppt": round(float(depth_ppt), 4),
            "valid_trials": valid_trials,
            "recovered": recovered,
            "completeness": completeness,
            "mean_fractional_depth_bias": mean_bias,
            "snr_threshold": snr_threshold,
        },
    }


def estimate_blend_fpp(
    depth_ppt: float,
    *,
    odd_even_sigma: float | None = None,
    secondary_sigma: float | None = None,
    centroid_offset_px: float | None = None,
    neighbours: Sequence[dict] | None = None,
    target_gmag: float | None = None,
) -> dict:
    """Transparent Apache-2.0 blend / false-positive risk estimate combining centroid shift, odd/even
    mismatch, secondary eclipse, and bright Gaia neighbours within 2 TESS pixels (42 arcsec).

    Note: this is a deterministic vetting heuristic, not a full astrophysical population synthesis
    like TRICERATOPS; results are clearly labeled as screening FPP estimates."""
    risk = 0.02  # conservative prior for unvalidated transit candidate
    factors = []

    if centroid_offset_px is not None:
        if centroid_offset_px > 1.0:
            risk = max(risk, 0.85)
            factors.append(f"centroid shift {centroid_offset_px:.2f} px (>1 TESS pixel)")
        elif centroid_offset_px > 0.5:
            risk = max(risk, 0.35)
            factors.append(f"moderate centroid shift {centroid_offset_px:.2f} px")

    if secondary_sigma is not None and secondary_sigma >= 3.0:
        risk = max(risk, 0.90)
        factors.append(f"secondary eclipse detected ({secondary_sigma:.1f} sigma)")

    if odd_even_sigma is not None and odd_even_sigma >= 3.0:
        risk = max(risk, 0.90)
        factors.append(f"odd/even depth mismatch ({odd_even_sigma:.1f} sigma)")

    if depth_ppt > 50.0:
        risk = max(risk, 0.75)
        factors.append(f"very deep dip ({depth_ppt:.1f} ppt, consistent with stellar eclipsing binary)")

    bright_close = []
    for n in neighbours or []:
        sep = n.get("arcsec")
        g = n.get("g")
        if sep is not None and sep <= 42.0:
            if target_gmag is not None and g is not None:
                # Could a neighbour's 100% eclipse explain the observed dip?
                flux_ratio = 10.0 ** (-0.4 * (g - target_gmag))
                if flux_ratio * 1000.0 >= depth_ppt:
                    bright_close.append(n)
            else:
                bright_close.append(n)
    if bright_close:
        risk = max(risk, min(0.80, 0.15 + 0.12 * len(bright_close)))
        factors.append(f"{len(bright_close)} Gaia neighbour(s) within 42″ bright enough to mimic a {depth_ppt:.2f} ppt dip")

    verdict = "low_risk_candidate" if risk < 0.05 else ("elevated_blend_risk" if risk < 0.5 else "likely_false_positive")
    return {
        "status": "passed" if risk < 0.05 else "failed",
        "inferred": {
            "screening_fpp": round(min(1.0, risk), 3),
            "verdict": verdict,
            "method": "deterministic_blend_vetter",
        },
        "measured": {
            "depth_ppt": round(float(depth_ppt), 4),
            "capable_neighbours_42arcsec": len(bright_close),
            "centroid_offset_px": centroid_offset_px,
            "odd_even_sigma": odd_even_sigma,
            "secondary_sigma": secondary_sigma,
        },
        "factors": factors,
    }

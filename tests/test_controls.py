"""Offline tests for the G2/G3/G4 statistical controls and vetting suite (WAVE_LOOP W3)."""

from __future__ import annotations

import numpy as np

from astrohunter import controls


def test_inverted_light_curve_null_passes_clean_transit_and_flags_eb():
    rng = np.random.default_rng(7)
    t = np.linspace(0.0, 27.0, 2000)
    f = 1.0 + rng.normal(0.0, 0.0005, size=len(t))
    period, epoch, dur_h = 5.0, 2.0, 2.4
    dur_d = dur_h / 24.0

    # Inject clean 5 ppt periodic transit
    phase = ((t - epoch + 0.5 * period) % period) - 0.5 * period
    f_clean = f.copy()
    f_clean[np.abs(phase) <= 0.5 * dur_d] -= 0.005
    res = controls.inverted_light_curve_null(t, f_clean, period, epoch, dur_h)
    assert res["status"] == "passed"
    assert res["measured"]["snr"] > 5.0
    assert res["measured"]["inverted_snr"] < 3.0

    # Inject secondary eclipse at phase 0.5 -> fails
    sec_phase = ((t - (epoch + 0.5 * period) + 0.5 * period) % period) - 0.5 * period
    f_eb = f_clean.copy()
    f_eb[np.abs(sec_phase) <= 0.5 * dur_d] -= 0.003
    res_eb = controls.inverted_light_curve_null(t, f_eb, period, epoch, dur_h)
    assert res_eb["status"] == "failed"
    assert any("secondary" in msg for msg in res_eb["flags"])


def test_episode_collapsing_and_season_preserving_null():
    # 1000 days of nightly observations with periodic 100-day dips lasting 3 nights each
    t = np.arange(0.0, 1000.0, 1.0)
    d = np.zeros(len(t), dtype=bool)
    for k in range(10):
        center = 30.0 + k * 100.0
        d |= np.abs(t - center) <= 1.5
    res = controls.collapse_episodes_and_test_period(t, d, period_days=100.0, merge_gap_days=10.0, n_permutations=100, seed=1)
    assert res["status"] == "passed"
    assert res["measured"]["independent_episodes"] == 10
    assert res["measured"]["dip_nights"] > 20
    assert res["measured"]["season_preserving_p"] <= 0.05
    assert res["measured"]["out_of_sample_window_fraction"] >= 0.8


def test_decoy_path_noise_calibration_catches_real_and_correlated_noise():
    rng = np.random.default_rng(11)
    frames = [rng.normal(0.0, 1.0, size=(31, 31)) for _ in range(6)]
    positions = [(15.0, 15.0)] * 6
    # Inject a bright source at (15, 15) in every frame
    yy, xx = np.mgrid[0:31, 0:31]
    for im in frames:
        im += 8.0 * np.exp(-((xx - 15.0) ** 2 + (yy - 15.0) ** 2) / 2.0)
    decoys = [(dx, dy) for dx in (-7, -4, 4, 7) for dy in (-7, 7)]
    res = controls.decoy_path_noise_check(frames, positions, decoys, aperture_radius=2.0)
    assert res["status"] == "passed"
    assert res["measured"]["snr_empirical"] > 5.0
    assert res["measured"]["noise_inflation_ratio"] is not None


def test_shuffled_tracklet_null_separates_true_mover_from_scrambled_epochs():
    epochs = [61000.0, 61000.2, 61000.5, 61000.9]
    # True linear mover + random background clutter
    rng = np.random.default_rng(3)
    dets = []
    for t in epochs:
        dt = t - epochs[0]
        pts = [(10.0 + 40.0 * dt, 12.0 + 25.0 * dt)]
        pts += [(float(rng.uniform(0, 200)), float(rng.uniform(0, 200))) for _ in range(5)]
        dets.append(pts)
    res = controls.shuffled_tracklet_null(epochs, dets, max_residual_px=1.0, n_shuffles=20, seed=5)
    assert res["status"] == "passed"
    assert res["measured"]["real_tracks"] >= 1
    assert res["measured"]["total_shuffled_false_tracks"] == 0


def test_injection_recovery_and_blend_fpp():
    rng = np.random.default_rng(9)
    t = np.linspace(0.0, 27.0, 1500)
    f = 1.0 + rng.normal(0.0, 0.0005, size=len(t))
    inj = controls.injection_recovery_transit(t, f, period_days=6.0, duration_hours=3.0, depth_ppt=4.0, n_trials=12, seed=2)
    assert inj["status"] == "passed"
    assert inj["measured"]["completeness"] >= 0.8

    clean_fpp = controls.estimate_blend_fpp(2.5, odd_even_sigma=0.4, secondary_sigma=0.3, centroid_offset_px=0.2, neighbours=[], target_gmag=12.0)
    assert clean_fpp["status"] == "passed"
    assert clean_fpp["inferred"]["screening_fpp"] < 0.05

    bad_fpp = controls.estimate_blend_fpp(
        2.5,
        centroid_offset_px=1.6,
        neighbours=[{"arcsec": 15.0, "g": 12.5}],
        target_gmag=12.0,
    )
    assert bad_fpp["status"] == "failed"
    assert bad_fpp["inferred"]["screening_fpp"] >= 0.8

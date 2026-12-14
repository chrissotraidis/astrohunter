import AppKit
import SwiftUI
import XCTest
@testable import AstroHunter

/// Offscreen visual snapshot tests for AstroHunter's interactive views (H4).
/// Set `VISUAL_RENDER_DIR=/path/to/dir` to emit 2× PNGs for visual inspection without opening any foreground window.
@MainActor
final class VisualRenderTests: XCTestCase {

    private func render<V: View>(_ view: V, width: CGFloat, to file: URL) throws {
        let framed = view
            .frame(width: width)
            .padding(20)
            .background(Theme.bg)
            .preferredColorScheme(.dark)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: framed)
        renderer.scale = 2.0
        let tiff = try XCTUnwrap(renderer.nsImage?.tiffRepresentation, "Failed to render \(file.lastPathComponent)")
        let png = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        try png.write(to: file)
    }

    func testRenderAllNewViews() throws {
        guard let dirPath = ProcessInfo.processInfo.environment["VISUAL_RENDER_DIR"], !dirPath.isEmpty else {
            throw XCTSkip("Set VISUAL_RENDER_DIR to render visual inspection PNGs.")
        }
        let outDir = URL(fileURLWithPath: dirPath)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let app = AppState(startEngine: false)

        // 1. SuggestedStarsSection (TIC 25194908 + TIC 349091983)
        let card1 = try XCTUnwrap(SuggestedStarCard.parse([
            "tic": "25194908",
            "name": "TIC 25194908",
            "dips_btjd": [1388.356, 2063.345],
            "sectors": [3, 28],
            "depth_ppt": 11.4,
            "duration_hours": 5.2,
            "possible_orbits_count": 2,
            "testable_orbits_count": 1,
            "testable_sectors": [65, 90],
            "reveal_worth": "Flat data at the predicted times would rule out 1 of 2 possible orbits.",
            "gaia_neighbours_42arcsec": 2,
            "archives_checked": true,
            "pipeline_search_done": true,
            "pipeline_sectors_searched": ["S1–S96"],
            "spoiler_risk": "high",
            "known_statuses": ["toi": "no_match"],
            "known_counts": ["exofop_entries": 3, "ctois": 2, "papers": 0],
            "what_youd_contribute": "2 CTOIs and SPOC/QLP DV (S1–S96) and 3 ExoFOP follow-up entries already exist; an independent blind reveal would still test 1 of 2 surviving orbits (S65, S90) with 2 Gaia neighbours within 42″.",
            "local_null_summary": "",
        ]))
        let card2 = try XCTUnwrap(SuggestedStarCard.parse([
            "tic": "349091983",
            "name": "TIC 349091983",
            "dips_btjd": [1603.112, 2152.177],
            "sectors": [11, 31],
            "depth_ppt": 7.8,
            "duration_hours": 4.1,
            "possible_orbits_count": 1,
            "testable_orbits_count": 0,
            "testable_sectors": [],
            "reveal_worth": "Flat data at the predicted times would rule out 0 of 1 possible orbit.",
            "gaia_neighbours_42arcsec": 1,
            "archives_checked": true,
            "pipeline_search_done": false,
            "pipeline_sectors_searched": [],
            "spoiler_risk": "low",
            "known_statuses": ["toi": "no_match"],
            "known_counts": ["exofop_entries": 0, "ctois": 1, "papers": 0],
            "what_youd_contribute": "The 1 surviving orbit misses current later TESS sectors; wait for future sectors rather than revealing now.",
            "local_null_summary": "Already tested locally in 1 project: 1 null result (337.5 d).",
        ]))
        try render(
            SuggestedStarsSection(initialCards: [card1, card2]).withApp(app),
            width: 960,
            to: outDir.appendingPathComponent("01-suggested-stars.png")
        )

        // 2. DipPreviewStrip (synthetic published dip + 11×11 pixel cutout)
        var lcPoints: [[Double]] = []
        for i in -30...30 {
            let h = Double(i) * 0.4
            let dip = abs(h) < 2.2 ? -10.5 * cos((h / 2.2) * (.pi / 2.0)) : 0.0
            lcPoints.append([h, dip + sin(Double(i) * 1.7) * 0.45])
        }
        var grid11: [[Double]] = []
        for r in 0..<11 {
            var row: [Double] = []
            for c in 0..<11 {
                let d2 = pow(Double(r - 5), 2) + pow(Double(c - 5), 2)
                row.append(max(0.0, 12.0 * exp(-d2 / 2.2)))
            }
            grid11.append(row)
        }
        let sampleDip: JSON = [
            "sector": 28,
            "dip_btjd": 2063.345,
            "duration_hours": 5.2,
            "light_curve": [
                "status": "found",
                "reduction": "SPOC",
                "measured_depth_ppt": 10.62,
                "points": lcPoints,
            ],
            "pixels": [
                "status": "found",
                "offset_pixels": 0.34,
                "target_xy": [5.1, 5.2],
                "peak_xy": [5.0, 5.0],
                "diff_grid": grid11,
                "neighbours_xy": [[7.2, 6.4]],
            ],
        ]
        try render(
            DipPreviewStrip(tic: "25194908", initialDips: [sampleDip]).withApp(app),
            width: 720,
            to: outDir.appendingPathComponent("02-dip-previews.png")
        )

        // 3. OrbitTimelineView
        let tlData = try XCTUnwrap(OrbitTimelineData.parse([
            "time_range_btjd": [1350.0, 3950.0],
            "sectors": [
                ["sector": 3, "start_btjd": 1381.0, "stop_btjd": 1408.0, "role": "existing"],
                ["sector": 28, "start_btjd": 2061.0, "stop_btjd": 2088.0, "role": "existing"],
                ["sector": 65, "start_btjd": 3068.0, "stop_btjd": 3096.0, "role": "later"],
                ["sector": 90, "start_btjd": 3743.0, "stop_btjd": 3770.0, "role": "later"],
            ],
            "rows": [
                [
                    "cycles": 2,
                    "period_days": 337.4945,
                    "state": "testable_now",
                    "reason": "Predicted dip in S65 and S90",
                    "dots": [
                        ["time_btjd": 1388.356, "sector": 3, "state": "known_dip", "openable": true],
                        ["time_btjd": 2063.345, "sector": 28, "state": "known_dip", "openable": true],
                        ["time_btjd": 3075.83, "sector": 65, "state": "testable_now", "openable": true],
                        ["time_btjd": 3750.82, "sector": 90, "state": "testable_now", "openable": false],
                    ],
                ],
                [
                    "cycles": 1,
                    "period_days": 674.989,
                    "state": "not_testable_yet",
                    "reason": "Next transit falls outside current sectors",
                    "dots": [
                        ["time_btjd": 1388.356, "sector": 3, "state": "known_dip", "openable": true],
                        ["time_btjd": 2063.345, "sector": 28, "state": "known_dip", "openable": true],
                        ["time_btjd": 3413.32, "sector": nil, "state": "not_testable_yet", "openable": false],
                    ],
                ],
                [
                    "cycles": 3,
                    "period_days": 224.996,
                    "state": "ruled_out",
                    "reason": "Ruled out by clean S12 coverage",
                    "dots": [
                        ["time_btjd": 1388.356, "sector": 3, "state": "known_dip", "openable": true],
                        ["time_btjd": 1613.35, "sector": 12, "state": "ruled_out", "openable": false],
                        ["time_btjd": 2063.345, "sector": 28, "state": "known_dip", "openable": true],
                    ],
                ],
            ],
            "counts": ["testable_now": 1, "not_testable_yet": 1, "ruled_out": 65],
        ]))
        try render(
            OrbitTimelineView(projectPath: "", tic: "25194908", initialData: tlData, showRuledOut: true, onSelectWindow: { _ in }).withApp(app),
            width: 920,
            to: outDir.appendingPathComponent("03-orbit-timeline.png")
        )

        // 4. NearbyStarsSkyView
        let skyData = try XCTUnwrap(NearbySkyData.parse([
            "fov_arcsec": 126.0,
            "tess_pixel_arcsec": 21.0,
            "sky_image": ["status": "no_match", "image_path": ""],
            "gaia": [
                "status": "matched",
                "detail": "2 Gaia DR3 neighbours within 42″ (21″ TESS pixel grid).",
                "stars": [
                    ["source": "4671645511099043456", "ra": 63.903, "dec": -66.352, "g": 11.82, "arcsec": 0.1, "u": 0.5, "v": 0.5, "is_target": true, "within_1_tess_px": true, "within_2_tess_px": true],
                    ["source": "4671645511099043584", "ra": 63.909, "dec": -66.350, "g": 14.95, "delta_g": 3.13, "arcsec": 9.9, "u": 0.42, "v": 0.44, "is_target": false, "within_1_tess_px": true, "within_2_tess_px": true],
                    ["source": "4671645511099043712", "ra": 63.888, "dec": -66.358, "g": 16.40, "delta_g": 4.58, "arcsec": 29.4, "u": 0.68, "v": 0.67, "is_target": false, "within_1_tess_px": false, "within_2_tess_px": true],
                ],
            ],
        ]))
        try render(
            NearbyStarsSkyView(query: "TIC 25194908", ra: 63.903, dec: -66.352, compact: false, initialData: skyData).withApp(app),
            width: 820,
            to: outDir.appendingPathComponent("04-nearby-stars-sky.png")
        )

        // 5. ProjectProgressView (create a small synthetic project on disk)
        let tmpProj = FileManager.default.temporaryDirectory.appendingPathComponent("ah-visual-proj-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpProj.appendingPathComponent("case"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpProj) }
        try """
        {"name":"TIC 25194908","ra_deg":63.903,"dec_deg":-66.352,"ids":{"TIC":"25194908"}}
        """.write(to: tmpProj.appendingPathComponent("case/target.json"), atomically: true, encoding: .utf8)
        try """
        [{"id":"TESS-S0065-SPOC","instrument":"TESS","sector":65,"held_back":true}]
        """.write(to: tmpProj.appendingPathComponent("case/observations.json"), atomically: true, encoding: .utf8)
        try """
        [{"id":"P1","kind":"transit_windows","recorded":"2026-12-13T00:00:00Z","by":"Test","windows":[{"observation_ids":["TESS-S0065-SPOC"],"center":3075.83}]}]
        """.write(to: tmpProj.appendingPathComponent("case/predictions.json"), atomically: true, encoding: .utf8)
        try """
        {"gates":{"G1":{"status":"passed","summary":"Calibration locked"},"G2":{"status":"passed","summary":"Window provenance verified"},"G3":{"status":"untested","summary":"Pending reveal"},"G4":{"status":"untested","summary":"Pending reveal"},"G5":{"status":"passed","summary":"SIMBAD/VSX paired controls passed"},"G6":{"status":"untested","summary":"Pending reveal"},"G7":{"status":"passed","summary":"Prior-art sweep clear"},"G8":{"status":"untested","summary":"Pending verification report"}}}
        """.write(to: tmpProj.appendingPathComponent("case/verification.json"), atomically: true, encoding: .utf8)
        let sky = try XCTUnwrap(SkyCase.read(tmpProj.path))
        try render(
            ProjectProgressView(root: tmpProj.path, sky: sky).withApp(app),
            width: 820,
            to: outDir.appendingPathComponent("05-project-progress.png")
        )

        // 6. ArchiveStatusBanner (expanded 2-archive warning banner)
        app.archiveIssues = [
            AppState.ArchiveIssue(name: "Lasair LSST", reason: "Set ASTROHUNTER_LASAIR_TOKEN for Lasair", degraded: true),
            AppState.ArchiveIssue(name: "IRSA NEOWISE TAP", reason: "Read timed out after 40s", degraded: true),
        ]
        try render(
            ArchiveStatusBanner(initialExpanded: true).withApp(app),
            width: 960,
            to: outDir.appendingPathComponent("06-archive-status-banner.png")
        )

        // 7. Chat paused with "Jump to latest" overlay
        let pausedChatPreview = ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Checked TIC 25194908 across MAST, ExoFOP, SIMBAD, VSX, and Gaia DR3.")
                    .font(.system(size: 13.5 * Theme.scale))
                    .foregroundStyle(Theme.text)
                Text("65 of 67 candidate periods are ruled out by existing TESS coverage. Period 337.4945 d (n = 2) remains testable in Sectors 65 and 90; flat data at the predicted times would rule out 1 of 2 possible orbits.")
                    .font(.system(size: 13.5 * Theme.scale))
                    .foregroundStyle(Theme.dim)
                Spacer(minLength: 48)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
            .background(Theme.bg)
            JumpToLatestButton(action: {})
        }
        try render(
            pausedChatPreview.withApp(app),
            width: 760,
            to: outDir.appendingPathComponent("07-chat-jump-to-latest.png")
        )
    }
}

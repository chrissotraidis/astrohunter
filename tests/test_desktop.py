import csv
import os
import subprocess
import sys
from pathlib import Path
import time

import pytest

from astrohunter import case, review
from astrohunter.project import Project

pytest.importorskip("tkinter")
from astrohunter import desktop


def test_only_opened_curves_and_sorted_export(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "case", "Test", "Test")
    rows = [dict(id=str(i), instrument="TESS", reduction=r, flux_field="FLUX", held_back=i == 0)
            for i, r in enumerate(["QLP", "SPOC target pixels", "SPOC"])]
    monkeypatch.setattr(case, "observations", lambda _: rows)
    assert desktop.opened(p) == ["2"]
    path = tmp_path / "points.csv"
    curve = {"time": [5, 1], "ppt": [-2, 4]}
    desktop.export(path, curve)
    with path.open(newline="") as f:
        assert list(csv.reader(f)) == [["time_btjd", "ppt"], ["1", "4"], ["5", "-2"]]
    with pytest.raises(FileExistsError):
        desktop.export(path, curve)
    with pytest.raises(ValueError):
        desktop.export(tmp_path / "bad.csv", {"time": [1], "ppt": []})


def test_chat_stays_local_and_requires_configuration(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "case", "Test", "Test")
    monkeypatch.setenv("ASTROHUNTER_LOCAL_MODEL", "test")
    monkeypatch.setenv("ASTROHUNTER_LOCAL_URL", "https://example.com")
    with pytest.raises(RuntimeError, match="loopback"):
        desktop.ask(p, "Explain")
    monkeypatch.setenv("ASTROHUNTER_LOCAL_URL", "http://localhost:8000/v1")
    def answer(model, images, question, project):
        assert model == "local/test" and not images and project == p.root
        assert "Explain" in question and "G8" in question and "untested" in question
        return "Test answer"
    monkeypatch.setattr(review, "ask_raw", answer)
    assert desktop.ask(p, "Explain") == "Test answer"


@pytest.mark.skipif(os.environ.get("ASTROHUNTER_UI_TEST") != "1", reason="Requires a desktop session")
def test_desktop_workflow(tmp_path):
    # A later worker thread must never collect the Tcl interpreter after this window closes.
    subprocess.run([sys.executable, __file__, str(tmp_path)], check=True, timeout=45)


def exercise_desktop(tmp_path, monkeypatch):
    monkeypatch.setenv("ASTROHUNTER_PROJECTS_HOME", str(tmp_path))
    p, other = [Project.create(tmp_path / name, name, "Test") for name in ("one", "two")]
    root = desktop.tk.Tk()
    errors = []
    try:
        ui = desktop.Desktop(root)
        root.report_callback_exception = lambda _, e, tb: errors.append(e)
        def wait():
            limit = time.monotonic() + 5
            while ui.busy and time.monotonic() < limit:
                root.update()
                time.sleep(.01)
            root.update()
            assert not ui.busy and not errors
        assert ui.projects.size() == 2
        monkeypatch.setattr(desktop.server, "start_target", lambda q, question: {"project": str(p.root)})
        ui.start()
        wait()
        assert ui.project.root == p.root
        monkeypatch.setattr(desktop.server, "list_observations", lambda path: {
            "status": "found", "observations": [{"id": "A"}]})
        fetched = []
        monkeypatch.setattr(desktop.server, "fetch_observation", lambda *args: fetched.append(args))
        ui.list_tess()
        wait()
        def press():
            next(w for w in ui.body.winfo_children() if isinstance(w, desktop.ttk.Button)).invoke()
            wait()
        press()
        assert fetched == [(str(p.root), "A", True)]
        monkeypatch.setattr(desktop, "opened", lambda p: ["B"])
        monkeypatch.setattr(desktop.server, "light_curve", lambda *args: {
            "time": [1, 2], "ppt": [0, 1], "observation_id": "B"})
        ui.sky()
        press()
        assert ui.curve["observation_id"] == "B"
        monkeypatch.setattr(desktop.filedialog, "asksaveasfilename", lambda **kw: str(tmp_path / "test.csv"))
        ui.save()
        assert (tmp_path / "test.csv").read_text().splitlines()[-1] == "2,1"
        monkeypatch.setattr(desktop, "ask", lambda p, q: "Test answer")
        ui.question.insert(0, "Explain")
        ui.send()
        wait()
        assert "Test answer" in ui.chat.get("1.0", "end")
        from test_decision_review import WHO, example
        sample, pid = example(tmp_path)
        ui.open(sample.root)
        ui.show_review()
        assert not any(isinstance(w, desktop.ttk.Button) for w in ui.body.winfo_children())
        case.reveal(sample, pid, WHO)
        case.record_results(sample, pid, [{"observation_id": "A"}], "test")
        ui.show_review()
        def fields():
            return [w for w in ui.body.winfo_children() if isinstance(w, desktop.ttk.Entry)]
        signer, reason = fields()
        assert not signer.get() and not reason.get()
        press()
        assert not case.decision_history(sample)
        assert "Enter your name" in ui.status["text"]
        signer.insert(0, WHO)
        reason.insert(0, "Checked the catalogue.")
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
        press()
        assert not case.decision_history(sample)
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
        press()
        assert case.decisions(sample)[0]["by"] == WHO
        signer, = fields()
        assert not signer.get()
        signer.insert(0, WHO)
        press()
        assert not case.decisions(sample)
        assert case.decision_history(sample)[0]["undone_by"] == WHO
        assert "Undone" in next(w for w in ui.body.winfo_children()
                                if isinstance(w, desktop.tk.Text)).get("1.0", "end")
        ui.open(other.root)
        assert ui.curve is None and not ui.chat.get("1.0", "end").strip()
        import hashlib
        import numpy as np
        from astropy.io import fits
        t = np.arange(2, 4, 1 / 720)
        flux = np.where(abs(t - 3) < .05, .99, 1.)
        data = fits.BinTableHDU.from_columns([
            fits.Column(name="TIME", array=t, format="D"),
            fits.Column(name="QUALITY", array=np.zeros(len(t)), format="J"),
            fits.Column(name="FLUX", array=flux, format="D")])
        data.header["TSTART"], data.header["TSTOP"] = 2.0, 4.0
        file = other.path("data", "archive", "test.fits")
        file.parent.mkdir(parents=True, exist_ok=True)
        data.writeto(file)
        case.add_observation(other, dict(id="TESS-A", instrument="TESS", product=file.name, url="test",
            time_system="BTJD", held_back=True, sector="01", reduction="SPOC", flux_field="FLUX",
            sha256=hashlib.sha256(file.read_bytes()).hexdigest()))
        ui.predictions()
        fields()[0].insert(0, WHO)
        rows = [w for w in ui.body.winfo_children() if isinstance(w, desktop.tk.Frame)]
        for row, value in zip(rows, ("-1", "1", "1", "2.4"), strict=True):
            next(w for w in row.winfo_children() if isinstance(w, desktop.ttk.Entry)).insert(0, value)
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
        press()
        assert not case.predictions(other)
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
        press()
        assert len(case.predictions(other)) == 1 and not case.openable(other, "TESS-A")
        fields()[0].insert(0, WHO)
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
        press()
        assert not case.reveals(other)
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
        press()
        assert case.openable(other, "TESS-A")
        reveal = case.reveals(other)[0]
        assert reveal["revealed_by"] == WHO
        assert [row["depth_ppt"] for row in reveal["results"] if row["offset_hours"] == 0] == [10.]
        assert "Revealed" in next(w for w in ui.body.winfo_children()
                                  if isinstance(w, desktop.tk.Text)).get("1.0", "end")
        case.add_observation(other, dict(id="motion", instrument="NEOWISE", product="test", url="test",
                                         time_system="MJD", held_back=True, sha256="a"*64))
        case.set_target(other, "WISE test", 10., -2., {})
        ui.motion()
        def motion_fields():
            return [w for f in ui.body.winfo_children() for w in f.winfo_children()]
        monkeypatch.setattr(desktop.server, "list_observations", lambda *args: {
            "status": "found", "detail": "Four seasons", "observations": [{"season": i} for i in range(4)]})
        next(w for w in motion_fields() if isinstance(w, desktop.ttk.Button)).invoke()
        wait()
        fields()[0].insert(0, WHO)
        choices = [w for w in motion_fields() if isinstance(w, desktop.ttk.Combobox)]
        assert len(choices) == 4
        for i, w in enumerate(choices):
            w.current(i)
        calls = []
        def predict(*args):
            calls.append(args)
            return case.save_prediction(other, "motion_track", {"training_seasons": args[1], "held_back_season": args[2]},
                                        [{"observation_ids": ["motion"], "time_system": "MJD"}], args[-1])
        monkeypatch.setattr(desktop.server, "save_motion_prediction", predict)
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
        press()
        assert not calls
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
        press()
        assert calls == [(str(other.root), [0, 1, 2], 3, 10., -2., WHO)]
        assert not case.openable(other, "motion")
        fields()[0].insert(0, WHO)
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
        press()
        assert not case.openable(other, "motion")
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
        monkeypatch.setattr(desktop.server, "reveal_prediction", lambda path, pid, name: case.reveal(other, pid, name))
        press()
        assert case.openable(other, "motion") and case.reveals(other)[-1]["revealed_by"] == WHO
        monkeypatch.setattr(desktop.server, "blink_stacks", lambda *a: {
            "prediction_id": "P-002", "shape": [2, 2], "seasons": [0, 6, 12],
            "stacks": [[None, 2, 3, n] for n in [4, 5, 6]]})
        ui.blink()
        wait()
        bar = next(w for w in ui.body.winfo_children() if isinstance(w, desktop.tk.Frame))
        buttons = {w["text"]: w for w in bar.winfo_children()}
        buttons["Previous"].invoke()
        assert any("Season 12" in str(w["text"]) for w in ui.body.winfo_children() if isinstance(w, desktop.tk.Label))
        buttons["Play"].invoke()
        assert ui.blink_timer is not None
        buttons["Play"].invoke()
        assert ui.blink_timer is None
        buttons["Play"].invoke()
        ui.open(p.root)
        assert ui.blink_timer is None
        # Both eligible at display time. Evidence changes on one before confirmation.
        batch, pid = example(tmp_path / "nested")
        case.reveal(batch, pid, WHO)
        case.record_results(batch, pid, [{"observation_id": "A"}], "test")
        ui.open(batch.root)
        ui.review_projects()
        wait()
        box = next(w for w in ui.body.winfo_children() if isinstance(w, desktop.tk.Listbox))
        assert box.size() == 2 and not box.curselection()
        box.selection_set(0, "end")
        signer, reason = fields()
        signer.insert(0, WHO)
        reason.insert(0, "Checked both catalogue matches.")
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
        press()
        assert not case.decisions(sample) and not case.decisions(batch)
        case.add_checks(batch, [dict(check="new", about="target", status="empty", source="Test", words="Updated")])
        monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
        press()
        assert case.decisions(sample)[0]["by"] == WHO and not case.decisions(batch)
        summary = next(w for w in ui.body.winfo_children() if isinstance(w, desktop.tk.Text)).get("1.0", "end")
        assert "Saved 1 of 2" in summary and "case changed" in summary
        exercise_workspace(ui, wait, monkeypatch, p)
        exercise_blind(ui, wait, monkeypatch, WHO)
    finally:
        root.destroy()


def exercise_workspace(ui, wait, monkeypatch, p):
    import json
    from astrohunter import ledger

    def press(parent, title):
        next(w for f in parent.winfo_children() for w in [f, *f.winfo_children()]
             if isinstance(w, desktop.ttk.Button) and w["text"] == title).invoke()
        wait()

    def text(parent):
        return next(w for w in parent.winfo_children() if isinstance(w, desktop.tk.Text))

    ui.open(p.root)
    ledger.log_source(p, "Test paper", "could_not_open", "Retry")
    ledger.log_source(p, "Test paper", "read", "Latest finding")
    ui.sources()
    assert text(ui.body).get("1.0", "end").startswith("Test paper   ·   read\nLatest finding")
    ui.notes()
    assert "PROJECT.md" in next(w for w in ui.body.winfo_children() if isinstance(w, desktop.ttk.Combobox))["values"]
    press(ui.body, "New run summary…")
    draft = next(w for w in ui.root.winfo_children() if isinstance(w, desktop.tk.Toplevel))
    text(draft).insert("1.0", "Measured a test window.")
    monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
    press(draft, "Save summary…")
    assert not list(p.path("notes").glob("*-run-*.md"))
    monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
    press(draft, "Save summary…")
    assert "Measured a test window." in text(ui.body).get("1.0", "end")
    ui.open(p.root)
    ui.data()
    monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
    press(ui.body, "Findings CSV + JSON…")
    assert not p.path("reports", "findings-table.csv").exists()
    monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
    press(ui.body, "Findings CSV + JSON…")
    assert p.path("reports", "findings-table.csv").is_file()
    assert len(json.loads(p.path("reports", "findings-table.json").read_text())["rows"]) == 1
    ui.data()
    press(ui.body, "Verification report…")
    assert "Verification report" in text(ui.body).get("1.0", "end")
    assert p.path("reports", "verification-report.md").is_file()


def exercise_blind(ui, wait, monkeypatch, who):
    from astrohunter import scorecard

    def press_named(title):
        button = next(w for frame in ui.body.winfo_children() for w in [frame, *frame.winfo_children()]
                      if isinstance(w, desktop.ttk.Button) and w["text"] == title)
        button.invoke()
        wait()

    def answers():
        return next(w for w in ui.body.winfo_children() if isinstance(w, desktop.tk.Text)).get("1.0", "end")

    def fake_case(cid):
        if cid == "inject-500":
            return {"outcome": "promoted", "window": {"points": [[-2, 1], [0, -1], [2, 0]], "duration_hours": 3}}
        return {"outcome": "rejected"}

    monkeypatch.setattr(scorecard, "_run_case", fake_case)
    monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
    ui.blind()
    press_named("Run twelve cases…")
    assert not scorecard.runs()["runs"]
    monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
    press_named("Run twelve cases…")
    current = scorecard.runs()["runs"][0]
    assert not current["reviews"] and ui.curve is None
    assert not any(isinstance(w, desktop.tk.Text) for w in ui.body.winfo_children())
    assert all("500 ppm" not in w["text"] for w in ui.body.winfo_children() if isinstance(w, desktop.tk.Label))
    press_named("Show the score now")
    assert "500 ppm" in answers() and not scorecard.runs()["runs"][0]["reviews"]
    ui.blind()
    next(w for w in ui.body.winfo_children() if type(w) == desktop.ttk.Entry).insert(0, who)
    press_named("Worth a closer look")
    assert "Reviewed   1/1" in answers()
    assert scorecard.runs()["runs"][0]["reviews"]["inject-500"]["by"] == who
    ui.blind()
    assert "Reviewed   1/1" in answers()
    monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: False)
    press_named("Keep as baseline…")
    assert scorecard.runs()["baseline"] is None
    monkeypatch.setattr(desktop.messagebox, "askyesno", lambda *a, **kw: True)
    press_named("Keep as baseline…")
    assert scorecard.runs()["baseline"]["run"] == current["run"]
    assert "met or improved" in answers()


if __name__ == "__main__":
    with pytest.MonkeyPatch.context() as patches:
        exercise_desktop(Path(sys.argv[1]), patches)

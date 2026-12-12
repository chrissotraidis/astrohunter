"""Windows desktop entry point. Keep the case, archive and measurement rules in the shared tools."""

import csv
import random
import threading
import time
import tkinter as tk
from concurrent.futures import Future
from pathlib import Path
from tkinter import filedialog, messagebox, ttk

from . import case, ledger, review, server, verify
from .project import Project, projects_home

INK, PANEL, TEXT, MUTED, BLUE = "#101622", "#1c2637", "#edf3fc", "#afbed4", "#89c6ff"


def opened(p):
    return [o["id"] for o in case.observations(p) if o.get("instrument") == "TESS"
            and o.get("flux_field") and o.get("reduction") != "SPOC target pixels" and case.openable(p, o["id"])]


def records(p):
    gates = verify.evaluate_case(p)["gates"]
    return "\n\n".join(f"{key}   {g['title']}   ·   {g['status']}\n{g['summary']}" for key, g in gates.items())


def export(path, curve):
    rows = sorted(zip(curve["time"], curve["ppt"], strict=True))
    if not rows:
        raise ValueError("There are no good samples to export.")
    with Path(path).open("x", encoding="utf-8", newline="") as f:
        writer = csv.writer(f)
        writer.writerow(["time_btjd", "ppt"])
        writer.writerows(rows)


def ask(p, question):
    model = review.local_model_name()
    if not model or not review.local_base_url():
        raise ValueError("Set ASTROHUNTER_LOCAL_URL and ASTROHUNTER_LOCAL_MODEL before launch.")
    return review.ask_raw("local/" + model, [], question + "\n\n" + records(p), project=p.root)


def label(parent, title, size=12, color=TEXT):
    return tk.Label(parent, text=title, fg=color, bg=parent["bg"], font=("Segoe UI", size, "bold"), anchor="w")


def button(parent, title, action):
    return ttk.Button(parent, text=title, command=action)


class Desktop:
    def __init__(self, root):
        self.root = root
        root.title("AstroHunter")
        root.protocol("WM_DELETE_WINDOW", self.close)
        root.geometry("1220x780")
        root.minsize(990, 640)
        root.configure(bg=INK)
        root.report_callback_exception = lambda _, error, tb: messagebox.showerror("AstroHunter", str(error))
        self.busy = False
        self.project = self.curve = self.blink_timer = None
        sidebar = tk.Frame(root, bg=PANEL, padx=16, pady=22)
        sidebar.pack(side="left", fill="y")
        label(sidebar, "AstroHunter", 18).pack(fill="x")
        label(sidebar, "TARGET", 10, MUTED).pack(fill="x", pady=(28, 6))
        self.query = ttk.Entry(sidebar, width=21)
        self.query.pack(fill="x")
        self.query.insert(0, "TIC 1504460")
        button(sidebar, "Quick look", self.lookup).pack(fill="x", pady=6)
        button(sidebar, "Start project", self.start).pack(fill="x")
        label(sidebar, "PROJECTS", 10, MUTED).pack(fill="x", pady=(25, 6))
        self.projects = tk.Listbox(sidebar, bg=PANEL, fg=TEXT, selectbackground="#365677",
                                   relief="flat", exportselection=False, height=2, width=22, highlightthickness=0)
        self.projects.pack(fill="both", expand=True)
        self.projects.bind("<<ListboxSelect>>", self.select)
        button(sidebar, "Test it blind", self.blind).pack(fill="x", pady=(0, 6))
        button(sidebar, "Transit predictions", self.predictions).pack(fill="x")
        button(sidebar, "Motion predictions", self.motion).pack(fill="x", pady=(6, 0))
        button(sidebar, "Blink seasons", self.blink).pack(fill="x", pady=(6, 0))
        button(sidebar, "Review projects", self.review_projects).pack(fill="x", pady=(6, 0))
        button(sidebar, "Review decision", self.show_review).pack(fill="x", pady=6)
        button(sidebar, "Open folder…", self.folder).pack(fill="x")
        button(sidebar, "Refresh projects", self.refresh).pack(fill="x", pady=6)
        self.status = label(root, "Ready", 10, MUTED)
        self.status.pack(side="bottom", fill="x", padx=20, pady=10)
        right = tk.Frame(root, bg=PANEL, padx=14, pady=22)
        right.pack(side="right", fill="y")
        label(right, "Local chat", 15).pack(fill="x")
        label(right, "Sends your question and\nthe eight gate summaries.", 10, MUTED).pack(fill="x", pady=12)
        self.chat = self.text(right, 29)
        self.question = ttk.Entry(right)
        self.question.pack(fill="x", pady=8)
        self.question.bind("<Return>", self.send)
        button(right, "Ask local model", self.send).pack(fill="x")
        main = tk.Frame(root, bg=INK, padx=18, pady=22)
        main.pack(fill="both", expand=True)
        self.title = label(main, "Explore a target", 18)
        self.title.pack(fill="x", pady=(0, 12))
        for group in [
            [("Records", self.show_records), ("Notes", self.notes), ("Sources", self.sources), ("Data", self.data)],
            [("Sky", self.sky), ("List TESS", self.list_tess), ("Export curve CSV…", self.save)],
        ]:
            tabs = tk.Frame(main, bg=INK)
            tabs.pack(fill="x", pady=2)
            for title, action in group:
                button(tabs, title, action).pack(side="left", padx=(0, 4))
        self.body = tk.Frame(main, bg=INK)
        self.body.pack(fill="both", expand=True, pady=12)
        self.refresh()
        self.show("Enter a TIC number, star name or coordinates for a quick look.\n\n"
                  "Start a project to keep observations, or open an existing project to inspect its records.")
        root.bind("<Control-o>", lambda _: self.folder())

    @staticmethod
    def text(parent, width):
        field = tk.Text(parent, width=width, height=5, wrap="word", bg=parent["bg"], fg=TEXT,
                        relief="flat", font=("Segoe UI", 11), state="disabled", highlightthickness=0)
        field.pack(fill="both", expand=True)
        return field

    @staticmethod
    def write(field, value, append=False):
        field.configure(state="normal")
        if not append:
            field.delete("1.0", "end")
        field.insert("end", value)
        field.see("end" if append else "1.0")
        field.configure(state="disabled")

    def clear(self):
        self.title.config(text=self.project.root.name if self.project else "Explore a target")
        self.stop_blink()
        self.curve = None
        for child in self.body.winfo_children():
            child.destroy()

    def show(self, value):
        self.clear()
        self.write(self.text(self.body, 1), value)

    def run(self, task, done):
        if self.busy:
            return
        self.busy = True
        self.status.config(text="Working…")
        future = Future()

        def work():
            try:
                future.set_result(task())
            except Exception as exc:
                future.set_exception(exc)

        def finish():
            if not future.done():
                self.root.after(50, finish)
                return
            self.busy = False
            self.status.config(text="Ready")
            done(future.result())

        threading.Thread(target=work, daemon=True).start()
        finish()

    def close(self):
        if self.busy:
            self.status.config(text="Wait for the current operation to finish before closing.")
        else:
            self.root.destroy()

    def refresh(self):
        self.projects.delete(0, "end")
        for path in sorted(projects_home().glob("*/PROJECT.md")):
            self.projects.insert("end", path.parent.name)

    def select(self, event):
        if self.busy:
            self.projects.selection_clear(0, "end")
        elif self.projects.curselection():
            self.open(projects_home() / self.projects.get(self.projects.curselection()[0]))

    def folder(self):
        if not self.busy and (folder := filedialog.askdirectory()):
            self.open(folder)

    def open(self, folder):
        project = Project(folder).check()
        self.clear()
        self.project = project
        self.write(self.chat, "")
        self.question.delete(0, "end")
        self.refresh()
        self.show_records()

    def require(self):
        if not self.project:
            raise ValueError("Open or start a project first.")
        return str(self.project.root)

    def lookup(self):
        q = self.query.get().strip()

        def display(r):
            if r["status"] != "found":
                self.show(f"{q} · {r['status']}\n{r.get('detail', '')}")
                return
            t, a, b = r["target"], r["tess"], r["neowise"]
            self.show(f"Quick look   /   {t['name']}\n{t['ra_deg']}°, {t['dec_deg']}°\n\n"
                      f"TESS   ·   {a['status']}\n{a['detail']}\nSectors   {a['sectors']}\n\n"
                      f"NEOWISE   ·   {b['status']}\n{b['detail']}\n{b['exposures']} exposures in {b['seasons']} seasons")

        if q:
            self.run(lambda: server.target_coverage(q), display)

    def start(self):
        q = self.query.get().strip()

        def created(r):
            if "project" not in r:
                raise ValueError(r.get("detail") or r["status"])
            self.open(r["project"])

        if q:
            self.run(lambda: server.start_target(q, ""), created)

    def show_records(self):
        if not self.busy:
            self.require()
            self.show(records(self.project))

    def notes(self, selected=None):
        if self.busy:
            return
        self.require()
        p = self.project
        files = [p.path(name) for name in ("RESEARCH.md", "PROJECT.md", "METHODOLOGY.md")]
        for folder in ("notes", "reports"):
            files.extend(sorted(p.path(folder).glob("*.md"), reverse=True))
        paths = {p.rel(f): f for f in files if f.is_file() and not f.is_symlink()}
        if not paths:
            self.show("No project documents yet.")
            return
        self.clear()
        picker = ttk.Combobox(self.body, values=list(paths), state="readonly")
        picker.set(selected if selected in paths else next(iter(paths)))
        picker.pack(fill="x", pady=(0, 8))
        page = self.text(self.body, 1)

        def read(event=None):
            path = paths[picker.get()]
            p.rel(path)
            self.write(page, path.read_text(encoding="utf-8"))

        picker.bind("<<ComboboxSelected>>", read)
        read()
        button(self.body, "New run summary…", self.new_summary).pack(anchor="w", pady=6)

    def new_summary(self):
        if self.busy:
            return
        path = self.require()
        draft = tk.Toplevel(self.root, bg=INK, padx=16, pady=16)
        draft.title(f"Run summary · {self.project.root.name}")
        draft.geometry("540x380")
        draft.transient(self.root)
        draft.grab_set()
        label(draft, "Run summary   ·   Markdown", 12, BLUE).pack(fill="x")
        editor = self.text(draft, 1)
        editor.config(state="normal", undo=True)
        editor.focus_set()

        def close():
            if not self.busy and (not editor.get("1.0", "end").strip() or messagebox.askyesno(
                    "Discard summary", "Discard the unsaved summary?", parent=draft, default="no")):
                draft.destroy()

        def saved(result, submitted):
            if editor.get("1.0", "end").strip() != submitted:
                self.status.config(text="Saved the earlier text. The latest edits are still in the draft.")
                return
            draft.destroy()
            self.notes(result["written"])

        def save():
            if self.busy:
                return
            text = editor.get("1.0", "end").strip()
            if not any(line.strip() and not line.startswith("# ") for line in text.splitlines()):
                messagebox.showerror("Empty summary", "Enter a summary below the heading.", parent=draft)
                return
            if messagebox.askyesno("Save summary", f"Save in {self.project.root.name} and update its research record?",
                                   parent=draft, default="no"):
                self.run(lambda: server.write_summary(path, text), lambda result: saved(result, text))

        draft.protocol("WM_DELETE_WINDOW", close)
        button(draft, "Save summary…", save).pack(side="left", pady=6)
        button(draft, "Cancel", close).pack(side="left", padx=6)

    def sources(self):
        if self.busy:
            return
        self.require()
        entries = ledger.project_sources(self.project)
        for check in case.checks(self.project):
            title = check.get("source")
            if title and check["check"] not in ("pixels", "quality"):
                entries.setdefault(title, {"status": check["status"], "finding": check.get("words", ""),
                                           "link": ((check.get("papers") or [{}])[0]).get("link", "")})
        lines = []
        for title, entry in sorted(entries.items()):
            lines.extend([f"{title}   ·   {entry['status'].replace('_', ' ')}", entry["finding"]])
            if entry.get("link"):
                lines.append(entry["link"])
            lines.append("")
        history = self.project.path("sources", "read-log.md")
        if history.is_file():
            self.project.rel(history)
            lines.extend(["Source history", history.read_text(encoding="utf-8")])
        self.show("\n".join(lines) or "No sources or catalogue checks recorded yet.")

    def data(self):
        if self.busy:
            return
        path = self.require()
        rows = case.observations(self.project)
        opened_ids = {oid for r in case.reveals(self.project) for oid in r["opened"]}
        lines = [f"Observations   ·   {len(rows)}", "Files and checksums from the case record."]
        for row in rows:
            state = "Held back" if row.get("held_back") and row["id"] not in opened_ids else "Open"
            lines.extend(["", f"{row['id']}   ·   {state}"])
            if row.get("warning"):
                lines.append(row["warning"])
            lines.extend([row.get("reduction") or row["instrument"], row["product"], f"SHA-256   {row['sha256']}"])
        self.show("\n".join(lines))

        def write(report):
            if self.busy:
                return
            files = "verification-report.md" if report else "findings-table.csv and findings-table.json"
            if not messagebox.askyesno("Write local files", f"Write {files} in {self.project.root.name}/reports? "
                                       "Existing exports with these names will be replaced. Nothing will be sent.",
                                       parent=self.root, default="no"):
                return
            if report:
                self.run(lambda: server.write_verification_report(path), lambda result: self.notes(result["written"]))
            else:
                self.run(lambda: server.export_findings_table(path),
                         lambda r: self.show(f"Saved {r['row_count']} row(s) in {path}\n\n{r['csv']}\n{r['json']}"))

        bar = tk.Frame(self.body, bg=INK)
        bar.pack(fill="x", pady=6)
        button(bar, "Verification report…", lambda: write(True)).pack(side="left")
        button(bar, "Findings CSV + JSON…", lambda: write(False)).pack(side="left", padx=4)

    def prediction_controls(self, path, pending, refresh):
        label(self.body, "Your name", 10, MUTED).pack(fill="x")
        signer = ttk.Entry(self.body)
        signer.pack(fill="x", pady=(3, 8))

        if pending:
            def reveal():
                if self.busy:
                    return
                name, pid = signer.get().strip(), choice.get()
                if not name:
                    raise ValueError("Enter your name first.")
                if messagebox.askyesno("Reveal observations", f"Open and measure {pid} in {self.project.root.name} as {name}? "
                                      "This cannot be undone. Save any other predictions for these files first.",
                                      parent=self.root, default="no"):
                    self.run(lambda: server.reveal_prediction(path, pid, name), lambda _: refresh())
            choice = ttk.Combobox(self.body, values=pending, state="readonly")
            choice.current(0)
            choice.pack(fill="x")
            button(self.body, "Reveal selected prediction…", reveal).pack(anchor="w", pady=6)

        return signer

    def motion(self, center=None, listing=None):
        if self.busy:
            return
        path = self.require()
        target = case.target(self.project)
        if not target:
            raise ValueError("Set a target before listing NEOWISE seasons.")
        ra, dec = center or (target["ra_deg"], target["dec_deg"])
        done = {r["prediction"]: r for r in case.reveals(self.project)}
        lines = ["NEOWISE   ·   W2", "List seasons at the target or enter its earlier position in degrees.",
                 "Choose three training seasons in order and hold back a fourth.", ""]
        pending = []
        for item in case.predictions(self.project):
            if item["kind"] != "motion_track":
                continue
            pid, basis = item["id"], item["basis"]
            state = "Revealed" if pid in done else "Sealed"
            lines.append(f"{pid}   ·   {state}   ·   {basis['training_seasons']} → {basis['held_back_season']}"
                         f"   ·   Tracks {len(item['windows'])}   ·   {item['saved_by']}")
            if pid not in done:
                pending.append(pid)
                continue
            for i, result in enumerate(done[pid]["results"], 1):
                offset = result.get("offset_pixels")
                distance = "No peak" if offset is None else f"{offset:.3f} pixels"
                lines.append(f"    Track {i}   ·   {distance}   ·   "
                             f"{'Matched' if result.get('lands') else 'No match'}")
            if not done[pid]["results"]:
                lines.append("No measurements recorded. Check the archive files.")
        if listing:
            lines.extend(["", listing["detail"]])
        self.show("\n".join(lines))
        signer = self.prediction_controls(path, pending, lambda: self.motion((ra, dec)))
        bar = tk.Frame(self.body, bg=INK)
        bar.pack(fill="x", pady=6)
        coords = []
        for title, value in (("RA", ra), ("Dec", dec)):
            label(bar, title, 10, MUTED).pack(side="left")
            entry = ttk.Entry(bar, width=13)
            entry.insert(0, str(value))
            entry.pack(side="left", padx=5)
            coords.append(entry)

        def query():
            if self.busy:
                return
            a, b = (float(e.get()) for e in coords)
            if not (0 <= a < 360 and -90 <= b <= 90):
                raise ValueError("Use RA from 0 to below 360 and Dec from −90 to 90 degrees.")
            self.motion((a, b))
            self.run(lambda: server.list_observations(path, "wise", a, b), lambda r: self.motion((a, b), r))

        button(bar, "List seasons", query).pack(side="left")
        if not listing or listing["status"] != "found":
            return
        rows = listing["observations"]
        seasons = sorted({o["season"] for o in rows})
        if len(seasons) < 4:
            label(self.body, "Fewer than four seasons available.", 10, MUTED).pack(fill="x")
            return
        picks = []
        row = tk.Frame(self.body, bg=INK)
        row.pack(fill="x")
        for i in range(4):
            label(row, "Hold back" if i == 3 else f"Train {i+1}", 10, MUTED).pack(side="left")
            choice = ttk.Combobox(row, values=seasons, width=4, state="readonly")
            choice.pack(side="left", padx=4)
            picks.append(choice)

        def seal():
            if self.busy:
                return
            name = signer.get().strip()
            if not name:
                raise ValueError("Enter your name first.")
            if [e.get() for e in coords] != [str(ra), str(dec)]:
                raise ValueError("List seasons again for the changed position.")
            selected = [int(c.get()) for c in picks if c.get()]
            if len(selected) != 4 or selected != sorted(set(selected)):
                raise ValueError("Choose four distinct seasons, oldest first.")
            count = sum(o["season"] in selected for o in rows)
            if messagebox.askyesno("Seal motion prediction",
                                   f"Fetch {count} exposures for {self.project.root.name} and save tracks as {name}? "
                                   f"Season {selected[-1]} will stay closed. Saved predictions are final.",
                                   parent=self.root, default="no"):
                self.run(lambda: server.save_motion_prediction(path, selected[:3], selected[3], ra, dec, name),
                         lambda r: self.motion((ra, dec), listing if "id" in r else {**listing, "detail": r["detail"]}))

        button(self.body, "Seal motion prediction…", seal).pack(anchor="w", pady=6)

    def predictions(self):
        if self.busy:
            return
        path = self.require()
        saved = case.predictions(self.project)
        done = {r["prediction"]: r for r in case.reveals(self.project)}
        lines = []
        pending = []
        for item in saved:
            pid = item["id"]
            if item["kind"] != "transit_windows":
                continue
            basis = item["basis"]
            status = "Revealed" if pid in done else "Sealed"
            lines.append(f"{pid}   ·   {status}   ·   {basis['period_days']:.6f} days   ·   {item['saved_by']}")
            if pid not in done:
                pending.append(pid)
                lines.extend(f"{w['center']:.5f} BTJD   ·   {', '.join(w['observation_ids'])}" for w in item["windows"])
            else:
                measured = done[pid].get("windows", [])
                for w in measured:
                    lines.append(f"Sector {w['sector']}   ·   {w['center']:.5f} BTJD   ·   {w['words']}")
                    for reduction, depth in w["reductions"].items():
                        value = "Too little data" if depth is None else f"{depth:+.3f} ppt"
                        lines.append(f"    {reduction}   {value}")
                if not measured:
                    lines.append("No measurements recorded. Check the archive files.")
            lines.append("")
        if not lines:
            lines = ["Predict before opening later observations", "",
                     "Enter two earlier dip times in BTJD. The cycle count is the number of orbits between them. "
                     "Use hours for the full duration of one dip.", "",
                     "Sealing reads file headers only. Save every orbit you want to test before revealing any data.", "",
                     "Held-back TESS light curves"]
            available = [o["id"] for o in case.observations(self.project) if o["instrument"] == "TESS"
                         and o.get("flux_field") and o.get("reduction") != "SPOC target pixels"
                         and not case.openable(self.project, o["id"])]
            lines.extend(available or ["None yet. Use List TESS to fetch a later sector with Hold back selected."])
        self.show("\n".join(lines))
        signer = self.prediction_controls(path, pending, self.predictions)

        def save():
            if self.busy:
                return
            name = signer.get().strip()
            if not name:
                raise ValueError("Enter your name first.")
            try:
                first, second, count, hours = [field.get().strip() for field in entries]
                args = float(first), float(second), int(count), float(hours)
            except ValueError:
                raise ValueError("Enter two dip times, a whole cycle count and a duration in hours.") from None
            server.validate_transit(*args)
            period = (args[1] - args[0]) / args[2]
            if messagebox.askyesno("Seal prediction", f"Save a final prediction for {self.project.root.name} as {name}?\n"
                                  f"Period {period:.6f} days, duration {args[3]:g} hours. No flux is opened.",
                                  parent=self.root, default="no"):
                self.run(lambda: server.save_transit_prediction(path, *args, by=name), lambda _: self.predictions())

        label(self.body, "New transit prediction", 12, BLUE).pack(fill="x", pady=(4, 2))
        entries = []
        for caption in ("First dip (BTJD)", "Second dip (BTJD)", "Cycles between dips", "Duration (hours)"):
            row = tk.Frame(self.body, bg=INK)
            row.pack(fill="x", pady=2)
            label(row, caption, 10, MUTED).pack(side="left")
            field = ttk.Entry(row, width=15)
            field.pack(side="right")
            entries.append(field)
        button(self.body, "Seal prediction…", save).pack(anchor="w", pady=8)

    def blink(self):
        if self.busy:
            return
        path = self.require()
        choices = [s["id"] for s in case.predictions(self.project) if s["kind"] == "motion_track"]
        if not choices:
            self.show("No motion predictions. Open a project with a saved NEOWISE track.")
            return

        def load(pid):
            self.run(lambda: server.blink_stacks(path, pid), self.show_blink)
        if len(choices) == 1:
            load(choices[0])
        else:
            self.chooser(choices, "View seasons", load)

    def show_blink(self, data):
        import numpy as np
        from PIL import ImageTk
        from . import images

        self.clear()
        frames = [images.stretched(np.asarray(row, dtype=float).reshape(data["shape"])) for row in data["stacks"]]
        title = label(self.body, "", 12, BLUE)
        title.pack(fill="x")
        label(self.body, "NEOWISE W2   ·   North up, east left", 10, MUTED).pack(fill="x", pady=4)
        bar = tk.Frame(self.body, bg=INK)
        bar.pack(side="bottom", fill="x", pady=8)
        view = tk.Label(self.body, bg=INK, width=1, height=1)
        view.pack(fill="both", expand=True)
        index = 0

        def render(event=None):
            frame = frames[index]
            scale = min(view.winfo_width()/frame.width, view.winfo_height()/frame.height)
            size = (max(1, int(frame.width*scale)), max(1, int(frame.height*scale)))
            view.image = ImageTk.PhotoImage(frame.resize(size))
            view.config(image=view.image)
            title.config(text=f"{data['prediction_id']}   ·   Season {data['seasons'][index]}   ·   {index+1}/{len(frames)}")

        def advance(step):
            nonlocal index
            index = (index + step) % len(frames)
            render()

        def tick():
            advance(1)
            self.blink_timer = self.root.after(650, tick)

        def toggle():
            if self.blink_timer is None:
                play.config(text="Pause")
                tick()
            else:
                self.stop_blink()
                play.config(text="Play")

        view.bind("<Configure>", render)
        button(bar, "Previous", lambda: advance(-1)).pack(side="left")
        play = button(bar, "Play", toggle)
        play.pack(side="left", padx=6)
        button(bar, "Next", lambda: advance(1)).pack(side="left")

    def stop_blink(self):
        if self.blink_timer is not None:
            self.root.after_cancel(self.blink_timer)
            self.blink_timer = None

    def review_projects(self, note=""):
        if self.busy:
            return
        paths = sorted({f.parent.resolve() for f in projects_home().glob("*/PROJECT.md")})
        if self.project and self.project.root not in paths:
            paths.append(self.project.root)

        def title(path):
            return path.name if path.parent == projects_home().resolve() else str(path)

        def load():
            cards, failures = {}, []
            for path in paths:
                try:
                    cards[path] = server.review_target(str(path))
                except Exception as exc:
                    failures.append(f"{title(path)}   ·   {exc}")
            return cards, failures

        def display(result):
            cards, failures = result
            eligible = [p for p, card in cards.items() if card["suggestion"]]
            lines = [note, f"{len(eligible)} eligible of {len(cards)} read", *failures]
            if self.project:
                lines.append(f"Local chat and project controls still use {self.project.root.name}.")
            for path, card in cards.items():
                latest = card["latest"]
                state = "Eligible" if card["suggestion"] else "Needs review"
                if latest:
                    state = f"{latest['words']}   ·   {latest['by']}   ·   {latest['reason']}"
                lines.extend(["", f"{title(path)}   ·   {card['name']}   ·   {state}",
                              f"{card['revealed']}/{card['predictions']} revealed", *card["evidence"]])
            lines.extend(["", "Open an individual project and choose Review decision for history or Undo."])
            self.show("\n".join(lines).strip())
            self.title.config(text="Review projects")
            if not eligible:
                return
            label(self.body, "Select exact matches to record as known objects", 11, BLUE).pack(fill="x")
            choices = tk.Listbox(self.body, selectmode="multiple", exportselection=False, height=4,
                                 bg=PANEL, fg=TEXT, selectbackground="#365677")
            choices.pack(fill="x", pady=5)
            for path in eligible:
                choices.insert("end", f"{title(path)}   ·   {cards[path]['name']}")
            fields = []
            for caption in ("Your name", "Reason for all selected decisions"):
                label(self.body, caption, 10, MUTED).pack(fill="x")
                field = ttk.Entry(self.body)
                field.pack(fill="x", pady=3)
                fields.append(field)

            def confirm():
                if self.busy:
                    return
                selected = [eligible[i] for i in choices.curselection()]
                name, reason = (field.get().strip() for field in fields)
                if not selected or not name or not reason:
                    self.status.config(text="Select targets and enter your name and reason.")
                    return
                names = "\n".join(f"{title(p)}   ·   {cards[p]['name']}" for p in selected)
                if messagebox.askyesno("Agree with known objects",
                                       f"Record {len(selected)} decisions as {name}?\n\n{names}\n\n{reason}",
                                       parent=self.root, default="no"):
                    self.run(lambda: apply(selected, name, reason), self.review_projects)

            def apply(selected, name, reason):
                errors = []
                for path in selected:
                    try:
                        server.review_target(str(path), "agree", cards[path]["revision"], name, reason)
                    except Exception as exc:
                        errors.append(f"{title(path)}   ·   {exc}")
                return "\n".join([f"Saved {len(selected) - len(errors)} of {len(selected)} decisions.", *errors])

            button(self.body, "Agree with selected…", confirm).pack(anchor="w", pady=6)

        self.run(load, display)

    def blind(self, run_id=None, show_score=False):
        if self.busy:
            return
        self.clear()
        self.title.config(text="Test it blind")
        info = server.scorecard_runs()
        runs = info["runs"]
        current = next((r for r in runs if r["run"] == run_id), None) if run_id else next(iter(runs), None)

        def start():
            if not self.busy and messagebox.askyesno("Run Test it blind",
                    "Run twelve cases using public archive data? Downloads may take several minutes.",
                    default="no", parent=self.root):
                self.run(server.run_scorecard, lambda r: self.blind(r["run"]))

        if not current:
            label(self.body, "Review signals before seeing their answers.", 12, BLUE).pack(fill="x")
            button(self.body, "Run twelve cases…", start).pack(anchor="w", pady=8)
            return

        rid = current["run"]
        promoted = [c for c in current["cases"] if c["outcome"] == "promoted"]
        random.Random(rid).shuffle(promoted)
        pending = [c for c in promoted if c["id"] not in current["reviews"]]
        if pending and not show_score:
            item = pending[0]
            label(self.body, f"Case {len(promoted)-len(pending)+1} of {len(promoted)}   ·   Would you look closer?",
                  12, BLUE).pack(fill="x")
            button(self.body, "Show the score now", lambda: self.blind(rid, True)).pack(side="bottom", anchor="w")
            bar = tk.Frame(self.body, bg=INK)
            bar.pack(side="bottom", fill="x", pady=6)
            signer = ttk.Entry(self.body)
            signer.pack(side="bottom", fill="x")
            label(self.body, "Your name", 10, MUTED).pack(side="bottom", fill="x")
            window = item.get("window", {})
            if window.get("points"):
                xs, ys = zip(*window["points"])
                self.plot_curve(xs, ys, "Hours from centre", window["duration_hours"])
            elif window.get("seasons"):
                try:
                    self.blind_images(window)
                except (ValueError, OSError):
                    label(self.body, "Season images unavailable. Run again to rebuild them.", 10, MUTED).pack()
                    return
            else:
                label(self.body, "No evidence to review. Run again to refresh.", 10, MUTED).pack()
                return
            shown = time.monotonic()

            def answer(decision):
                if self.busy:
                    return
                name = signer.get().strip()
                if not name:
                    raise ValueError("Enter your name first.")
                seconds = time.monotonic() - shown
                self.run(lambda: server.review_scorecard_case(rid, item["id"], decision, seconds, name),
                         lambda _: self.blind(rid))

            button(bar, "Worth a closer look", lambda: answer("closer_look")).pack(side="left")
            button(bar, "Not worth it", lambda: answer("not")).pack(side="left", padx=6)
            return

        tally = current["tally"]
        lines = [f"Run {rid}", current["comparison"]["detail"], ""]
        for key in ("found", "missed", "false_promotions", "abstentions", "reviewed"):
            count, total = tally[key]
            lines.append(f"{key.replace('_', ' ').capitalize()}   {count}/{total}")
        lines.append(f"Review time   {tally['review_minutes']} minutes")
        if info["baseline"]:
            lines.append(f"Baseline   {info['baseline']['run']}")
        for item in current["cases"]:
            window = item.get("window", {})
            detail = window.get("words") or item.get("why", "")
            lines.extend(["", f"{item['kind']}   ·   {item['verdict']}", item["about"], detail])
        self.write(self.text(self.body, 1), "\n".join(lines))
        choices = ttk.Combobox(self.body, values=[r["run"] for r in runs], state="readonly")
        choices.set(rid)
        choices.pack(fill="x", pady=6)
        choices.bind("<<ComboboxSelected>>", lambda _: self.blind(choices.get()))
        actions = tk.Frame(self.body, bg=INK)
        actions.pack(fill="x")
        button(actions, "Run twelve cases…", start).pack(side="left")

        def keep():
            if self.busy:
                return
            previous = info["baseline"]
            question = f"Keep run {rid} as the baseline?"
            if previous:
                question += f" This replaces the comparison counts from {previous['run']}."
            if messagebox.askyesno("Keep baseline", question, default="no", parent=self.root):
                self.run(lambda: server.record_scorecard_baseline(rid), lambda _: self.blind(rid, True))

        if current["comparison"]["status"] != "incomplete" and (info["baseline"] or {}).get("run") != rid:
            button(actions, "Keep as baseline…", keep).pack(side="left", padx=6)

    def blind_images(self, window):
        from PIL import Image, ImageTk

        frames = []
        for path in window["seasons"]:
            with Image.open(path) as image:
                frames.append(image.copy())
        if len(frames) != 4:
            raise ValueError("Missing seasons.")
        label(self.body, "The ring marks the prediction in the fourth season.", 10, MUTED).pack(fill="x")
        canvas = tk.Canvas(self.body, bg=INK, highlightthickness=0)
        canvas.pack(fill="both", expand=True)

        def plot(event):
            canvas.delete("all")
            canvas.frames = []
            w, h = event.width / 2, event.height / 2
            for i, image in enumerate(frames):
                scale = max(.01, min((w-6)/image.width, (h-24)/image.height))
                iw, ih = max(1, int(image.width*scale)), max(1, int(image.height*scale))
                left = i%2*w + (w-iw)/2
                top = i//2*h + (h-ih-18)/2
                photo = ImageTk.PhotoImage(image.resize((iw, ih)))
                canvas.frames.append(photo)
                canvas.create_image(left, top, image=photo, anchor="nw")
                canvas.create_text(left+iw/2, top+ih+10, text=window["years"][i], fill=MUTED)
            x, y = window["predicted_xy"]
            rows, cols = window["shape"]
            cx, cy = left + (x+.5)*iw/cols, top + (rows-y-.5)*ih/rows
            canvas.create_oval(cx-8, cy-8, cx+8, cy+8, outline=BLUE, width=2)

        canvas.bind("<Configure>", plot)

    def show_review(self):
        if self.busy:
            return
        path = self.require()
        state = server.review_target(path)
        latest = state["latest"]
        lines = [state["name"], f"Revealed {state['revealed']} of {state['predictions']} predictions"]
        if latest:
            lines.append(f"Current decision   ·   {latest['words']}\n{latest['by']}   ·   {latest['reason']}")
        elif state["suggestion"]:
            lines.append("Exact catalogue match   ·   Check the evidence before agreeing.")
        else:
            lines.append("No eligible decision. Inspect the observations and checks in Records.")
        lines.extend(state["evidence"])
        for item in reversed(case.decision_history(self.project)):
            if item == latest:
                continue
            status = "Undone" if "undone_at" in item else "Recorded"
            lines.append(f"{status}   ·   {item['words']}   ·   {item['decided']}\n{item['by']}   ·   {item['reason']}")
        self.show("\n\n".join(lines))
        if not latest and not state["suggestion"]:
            return

        def entry(title):
            label(self.body, title, 11, MUTED).pack(fill="x", pady=(8, 3))
            field = ttk.Entry(self.body)
            field.pack(fill="x")
            return field

        signer = entry("Your name")
        reason = None if latest else entry("Reason for this decision")
        title = "Undo latest decision" if latest else "Agree with known object"

        def confirm():
            if self.busy:
                return
            name = signer.get().strip()
            why = reason.get().strip() if reason is not None else ""
            if not name or (not latest and not why):
                self.status.config(text="Enter your name and a reason." if not latest else "Enter your name.")
                return
            if not messagebox.askyesno(title, f"{title} for {state['name']} as {name}?\n\n{why}",
                                      parent=self.root, default="no"):
                return
            action = "undo" if latest else "agree"
            self.run(lambda: server.review_target(path, action, state["revision"], name, why),
                     lambda _: self.show_review())

        button(self.body, title, confirm).pack(anchor="w", pady=10)

    def chooser(self, choices, title, action):
        self.clear()
        box = ttk.Combobox(self.body, values=choices, state="readonly")
        box.current(0)
        box.pack(fill="x", pady=8)
        button(self.body, title, lambda: action(box.get())).pack(anchor="w")

    def list_tess(self):
        path = self.require()

        def listed(r):
            known = {o["id"] for o in case.observations(self.project)}
            ids = [o["id"] for o in r["observations"] if o["id"] not in known]
            if r["status"] != "found" or not ids:
                self.show(f"{r['status']}   {r['detail']}\nNo new observations to fetch.")
                return
            held = tk.BooleanVar(value=True)
            self.chooser(ids, "Fetch observation", lambda oid: fetch(oid, held.get()))
            ttk.Checkbutton(self.body, text="Hold back for a prediction", variable=held).pack(anchor="w", pady=8)

        def fetch(oid, hold):
            self.run(lambda: server.fetch_observation(path, oid, hold), lambda _: self.show_records())

        self.run(lambda: server.list_observations(path), listed)

    def sky(self):
        if self.busy:
            return
        path = self.require()
        ids = opened(self.project)
        if not ids:
            self.show("No opened TESS light curves. Held-back data stay sealed.")
            return
        self.chooser(ids, "Draw light curve", lambda oid: self.run(lambda: server.light_curve(path, oid, 0), self.draw))

    def draw(self, curve):
        self.clear()
        xs, ys = curve["time"], curve["ppt"]
        if not xs:
            self.show("No good samples.")
            return
        self.curve = curve
        label(self.body, curve["observation_id"], 12, BLUE).pack(fill="x")
        label(self.body, f"{min(xs):.3f} – {max(xs):.3f} BTJD    ·    {len(xs):,} samples", 10, MUTED).pack(fill="x")
        self.plot_curve(xs, ys, "Time (BTJD)")

    def plot_curve(self, xs, ys, axis, duration=None):
        canvas = tk.Canvas(self.body, bg=INK, highlightthickness=0)
        canvas.pack(fill="both", expand=True)
        x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)

        def plot(event):
            canvas.delete("all")
            w, h = event.width - 78, event.height - 45
            if duration:
                left, right = [65 + w*(x-x0)/(x1-x0 or 1) for x in (-duration/2, duration/2)]
                canvas.create_rectangle(left, 15, right, 15+h, fill="#223959", outline="")
            for i in range(5):
                y = 15 + h*i/4
                canvas.create_line(65, y, 65+w, y, fill=PANEL)
                canvas.create_text(60, y, text=f"{y1-(y1-y0)*i/4:.1f}", anchor="e", fill=MUTED)
            for x, y in zip(xs, ys):
                a = 65 + w*(x-x0)/(x1-x0 or 1)
                b = 15 + h*(y1-y)/(y1-y0 or 1)
                canvas.create_line(a, b, a+1, b, fill=BLUE, width=2)
            canvas.create_text(65+w/2, h+33, text=f"{axis}   ·   Brightness change (ppt)", fill=MUTED)

        canvas.bind("<Configure>", plot)

    def save(self):
        if self.curve is None:
            raise ValueError("Draw an opened curve first.")
        if path := filedialog.asksaveasfilename(defaultextension=".csv", confirmoverwrite=False):
            export(path, self.curve)
            self.status.config(text=f"Saved {path}")

    def send(self, event=None):
        self.require()
        q = self.question.get().strip()
        if q and not self.busy:
            def answer(value):
                self.write(self.chat, f"You\n{q}\n\nLocal model\n{value}\n\n", True)
                if self.question.get().strip() == q:
                    self.question.delete(0, "end")
            self.run(lambda: ask(self.project, q), answer)


def main():
    root = tk.Tk()
    Desktop(root)
    root.mainloop()


if __name__ == "__main__":
    main()

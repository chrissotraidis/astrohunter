"""Offline startup and export check for the extracted Windows preview."""

import csv
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory


def check(folder):
    os.environ["ASTROHUNTER_PROJECTS_HOME"] = str(folder)
    os.environ["ASTROHUNTER_KEYS"] = str(folder / "absent.json")
    from astrohunter import desktop, scorecard, targets
    from astrohunter.project import Project
    from PIL import Image, ImageTk
    from astropy.io import fits
    import numpy as np

    if not targets.DUOTRANSITS.is_file() or not scorecard.INPUTS:
        raise RuntimeError("The bundled catalogues are missing.")
    root = desktop.tk.Tk()
    try:
        ui = desktop.Desktop(root)
        root.geometry("990x640")
        root.update()
        project = Project.create(folder / "Test project", "Temporary project", "Test")
        ui.open(project.root)
        root.update()
        if ui.projects.size() != 1 or "G8" not in ui.body.winfo_children()[0].get("1.0", "end"):
            raise RuntimeError("The test project did not open with eight gates.")
        ImageTk.PhotoImage(Image.new("L", (10, 10)), master=root)
        fits.PrimaryHDU(np.zeros((2, 2))).writeto(folder / "test.fits")
        desktop.export(folder / "curve.csv", {"time": [2, 1], "ppt": [4, 3]})
        with (folder / "curve.csv").open(newline="") as f:
            if list(csv.reader(f)) != [["time_btjd", "ppt"], ["1", "3"], ["2", "4"]]:
                raise RuntimeError("Bad curve export.")
        print(f"Desktop check passed with Python {sys.version.split()[0]} and Tk {desktop.tk.TkVersion}.")
    finally:
        root.destroy()


if __name__ == "__main__":
    from astrohunter import desktop
    if sys.platform != "win32" or not Path(desktop.__file__).resolve().is_relative_to(Path(__file__).resolve().parent / "runtime"):
        raise RuntimeError("Run the packaged Windows app with AstroHunter.cmd --check.")
    with TemporaryDirectory(prefix="AstroHunter check ") as scratch:
        check(Path(scratch))

from pathlib import Path
import runpy
from zipfile import ZipFile

import pytest

package = runpy.run_path(str(Path(__file__).resolve().parents[1] / "windows/package.py"))
verify = package["verify_zip"]
base = package["NAME"] + "/"


@pytest.fixture
def preview(tmp_path):
    path = tmp_path / "preview.zip"
    native = b"MZ" + bytes(58) + (64).to_bytes(4, "little") + b"PE\0\0\x64\x86"
    with ZipFile(path, "w") as z:
        for name in ("AstroHunter.cmd", "check.py", "LICENSE", "NOTICE"):
            z.writestr(base + name, "")
        for name in ("python.exe", "python312.dll", "DLLs/_tkinter.pyd"):
            z.writestr(base + "runtime/" + name, native)
        for name in ("tcl/tcl8.6/init.tcl", "tcl/tk8.6/tk.tcl", "Lib/site-packages/pywin32.pth",
                     "Lib/site-packages/astrohunter/desktop.py", "Lib/site-packages/astrohunter/catalogues/scorecard_inputs.json",
                     "Lib/site-packages/astrohunter/catalogues/hawthorn2024_duotransits.csv"):
            z.writestr(base + "runtime/" + name, "")
    verify(path)
    return path


@pytest.mark.parametrize("name,data,error", [
    ("runtime/other.dll", b"MZ" + bytes(58) + (64).to_bytes(4, "little") + b"PE\0\0\x4c\x01", "x64"),
    ("runtime/broken.pyd", b"MZ", "Invalid executable"),
    ("ASTROHUNTER.CMD", b"", "Duplicate Windows path"),
])
def test_bad_package(preview, name, data, error):
    with ZipFile(preview, "a") as z:
        z.writestr(base + name, data)
    with pytest.raises(ValueError, match=error):
        verify(preview)


def test_missing_tk(preview):
    stripped = preview.with_name("stripped.zip")
    with ZipFile(preview) as src, ZipFile(stripped, "w") as dest:
        for name in src.namelist():
            if not name.endswith("/tk.tcl"):
                dest.writestr(name, src.read(name))
    with pytest.raises(KeyError, match="tk.tcl"):
        verify(stripped)

"""Build a private, unsigned x64 desktop ZIP from the locked Windows wheels. Never uploads it."""

import hashlib
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
VERSION = "3.12.14"
PYTHON = f"cpython-{VERSION}-windows-x86_64-none"
NAME = "AstroHunter-Windows-x64"


def verify_zip(path):
    """Check the packaged bytes, including native binary architecture, on any host."""
    with ZipFile(path) as z:
        names = z.namelist()
        if len({n.casefold() for n in names}) != len(names):
            raise ValueError("Duplicate Windows path")
        runtime = f"{NAME}/runtime/"
        site = "Lib/site-packages/"
        for file in ("python.exe", "python312.dll", "DLLs/_tkinter.pyd", "tcl/tcl8.6/init.tcl",
                     "tcl/tk8.6/tk.tcl", site + "astrohunter/desktop.py", site + "pywin32.pth",
                     site + "astrohunter/catalogues/scorecard_inputs.json", site + "astrohunter/catalogues/hawthorn2024_duotransits.csv"):
            z.getinfo(runtime + file)
        for file in ("AstroHunter.cmd", "check.py", "LICENSE", "NOTICE"):
            z.getinfo(f"{NAME}/{file}")
        for name in names:
            if name.lower().endswith((".exe", ".pyd", ".dll")):
                with z.open(name) as f:
                    header = f.read(64)
                    if header[:2] != b"MZ" or len(header) != 64:
                        raise ValueError(f"Invalid executable {name}")
                    f.seek(struct.unpack_from("<I", header, 60)[0])
                    if f.read(6) != b"PE\x00\x00\x64\x86":
                        raise ValueError(f"Expected an x64 binary in {name}")
        if bad := z.testzip():
            raise ValueError(f"Corrupt ZIP member {bad}")


def build(work):
    def uv(*args):
        subprocess.run(["uv", *args], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)

    uv("python", "install", PYTHON, "--install-dir", work, "--no-bin", "--no-registry")
    runtime = work / PYTHON
    requirements = work / "requirements.txt"
    uv("export", "--locked", "--no-dev", "--no-emit-project", "-o", requirements)
    packages = work / "packages"
    uv("pip", "install", "--python-platform", "x86_64-pc-windows-msvc", "--python-version", VERSION,
       "--target", packages, "--require-hashes", "--only-binary", ":all:", "--no-deps", "-r", requirements)
    archive = work / f"{NAME}.zip"
    with ZipFile(archive, "w", compression=ZIP_DEFLATED, compresslevel=5) as z:
        def include(folder, prefix, skip):
            for path in sorted(folder.rglob("*")):
                rel = path.relative_to(folder)
                if path.is_symlink() or not path.is_file() or rel.parts[0] in skip or "__pycache__" in rel.parts:
                    continue
                if folder == runtime and rel.parts[:2] == ("Lib", "site-packages"):
                    continue  # Replace bundled pip and its cross-platform launchers with the locked application wheels.
                z.write(path, f"{NAME}/runtime/{prefix}{rel.as_posix()}")

        include(runtime, "", {"Scripts"})
        include(packages, "Lib/site-packages/", {"bin", "Scripts", ".lock"})
        tracked = subprocess.check_output(["git", "ls-files", "-z", "src/astrohunter"], cwd=ROOT).decode()
        for file in tracked.split("\0"):
            if file.endswith((".py", ".csv", ".json")):
                z.write(ROOT / file, f"{NAME}/runtime/Lib/site-packages/{file.removeprefix('src/')}")
        for file in ("LICENSE", "NOTICE", "windows/README.md", "windows/check.py"):
            z.write(ROOT / file, f"{NAME}/{Path(file).name}")
        launcher = (ROOT / "windows/portable.cmd").read_text().replace("\n", "\r\n")
        z.writestr(f"{NAME}/AstroHunter.cmd", launcher)
    verify_zip(archive)
    return archive


if __name__ == "__main__":
    out = ROOT / "dist"
    out.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out) as scratch:
        archive = build(Path(scratch))
        with archive.open("rb") as f:
            digest = hashlib.file_digest(f, "sha256").hexdigest()
        target = out / archive.name
        archive.replace(target)
        target.with_suffix(".zip.sha256").write_text(f"{digest}  {target.name}\n", encoding="ascii")
        print(target, digest)

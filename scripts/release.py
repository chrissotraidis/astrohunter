"""Release AstroHunter for Mac and Windows together: one version, one commit, one GitHub release (AGENTS.md).

    uv run python scripts/release.py check [v0.3.0]           # both apps have the same version (and it is the tag's)
    uv run python scripts/release.py start v0.3.0 [--dry-run] # make the draft release, as you, and push the tag
    uv run python scripts/release.py draft v0.3.0 FILE...     # put files on the draft release for the tag
    uv run python scripts/release.py publish v0.3.0 [--dry-run] [--known-gaps]

The steps are in docs/PARITY.md, "Before a release". `start` makes the draft release under the name of the person who
runs it, then pushes the tag. Only people are credited, so no workflow makes or publishes a release. The tag runs
.github/workflows/release.yml, which builds the Windows installer from the tag and adds it to the draft with `draft`. The Mac's disk image is built and
signed on a Mac (app/scripts/release.sh) and put on the same draft with `draft`. `publish` refuses until the draft
holds both, the notes are written, and every row of PARITY.md says Works on both systems. `--known-gaps` publishes
with rows that do not, and is for when Chris has said so in writing. It writes SHA256SUMS from the files GitHub holds,
then publishes the release as the latest, which is what both apps' update checks read."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REPO = "chrissotraidis/astrohunter"
WINDOWS_FILE = "AstroHunterApp-win-Setup.exe"
NOTES_TO_WRITE = "Write the notes for this release before publishing it."


def read(path: str, ref: str | None) -> str:
    if ref is None:
        return (ROOT / path).read_text(encoding="utf-8")
    return subprocess.run(["git", "show", f"{ref}:{path}"], cwd=ROOT, capture_output=True, text=True, encoding="utf-8", check=True).stdout


def versions(ref: str | None = None) -> tuple[str, str]:
    """The Mac app's version (app/Info.plist) and the Windows app's (its .csproj), in the checkout or at a commit."""
    plist = read("app/Info.plist", ref)
    mac = re.search(r"<key>CFBundleShortVersionString</key>\s*<string>([^<]+)</string>", plist).group(1).strip()
    csproj = read("windows/AstroHunter.App/AstroHunter.App.csproj", ref)
    windows = re.search(r"<Version>([^<]+)</Version>", csproj).group(1).strip()
    return mac, windows


def check(tag: str | None = None, ref: str | None = None) -> list[str]:
    mac, windows = versions(ref)
    problems = []
    if mac != windows:
        problems.append(f"The Mac app is {mac} (app/Info.plist) and the Windows app is {windows} "
                        "(windows/AstroHunter.App/AstroHunter.App.csproj). Give both the same version.")
    if tag and tag.removeprefix("v") != mac:
        problems.append(f"The tag {tag} is not the apps' version, v{mac}.")
    return problems


def gaps() -> list[str]:
    """Rows of PARITY.md that do not say Works (or In a release) on both systems."""
    text = (ROOT / "docs" / "PARITY.md").read_text(encoding="utf-8")
    table = text.split("## The list", 1)[1].split("\n## ", 1)[0]
    done = re.compile(r"(Works \(|In \d)")
    found = []
    for line in table.splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if not line.startswith("| ") or len(cells) < 3 or cells[0] == "Feature":
            continue
        feature, mac, windows = cells[:3]
        if not (done.match(mac) and done.match(windows)):
            found.append(f"{feature}\n    Mac: {mac[:110]}\n    Windows: {windows[:110]}")
    return found


def gh(*args: str) -> str:
    run = subprocess.run(["gh", *args], capture_output=True, text=True, encoding="utf-8")
    if run.returncode:
        sys.exit(f"gh {' '.join(args[:3])} failed: {(run.stderr or '').strip()}")
    return run.stdout


def release(tag: str) -> dict | None:
    """The release for a tag, drafts included (GitHub lists drafts only to people who can push)."""
    for found in json.loads(gh("api", f"repos/{REPO}/releases?per_page=100")):
        if found["tag_name"] == tag:
            return found
    return None


def draft(tag: str, files: list[str]) -> None:
    if problems := check(tag):
        sys.exit("\n".join(problems))
    found = release(tag)
    if found and not found["draft"]:
        sys.exit(f"{tag} is already published. Files go on a draft only, so a published release never changes.")
    if not found:
        sys.exit(f"There is no draft for {tag}. Start the release with scripts/release.py start {tag}, which makes it as you.")
    gh("release", "upload", tag, "-R", REPO, "--clobber", *files)
    print(f"On the draft {tag}: " + ", ".join(Path(f).name for f in files))


def git(*args: str) -> str:
    run = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True, encoding="utf-8")
    if run.returncode:
        sys.exit(f"git {' '.join(args[:2])} failed: {run.stderr.strip()}")
    return run.stdout.strip()


def start(tag: str, dry_run: bool) -> None:
    """The draft release for the tip of main, made under your name, then the tag that builds the Windows installer."""
    git("fetch", "-q", "origin", "main", "--tags")
    commit = git("rev-parse", "origin/main")
    problems = check(tag, commit)
    if release(tag):
        problems.append(f"A release for {tag} exists already.")
    if git("tag", "-l", tag) or git("ls-remote", "--tags", "origin", f"refs/tags/{tag}"):
        problems.append(f"The tag {tag} exists already.")
    if problems:
        sys.exit("Not started.\n- " + "\n- ".join(problems))
    if dry_run:
        print(f"Ready to start {tag} at {commit[:7]}, the tip of main: a draft release under your name, then the tag.")
        return
    gh("release", "create", tag, "-R", REPO, "--draft", "--target", commit, "--title", f"AstroHunter {tag.removeprefix('v')}",
       "--notes", NOTES_TO_WRITE)
    git("tag", tag, commit)
    git("push", "-q", "origin", f"refs/tags/{tag}")
    print(f"Started {tag} at {commit[:7]}: the draft is made, and the Release workflow is building the Windows installer onto it.")


def sha256(tag: str, asset: dict) -> str:
    if (digest := asset.get("digest") or "").startswith("sha256:"):
        return digest.removeprefix("sha256:")
    with tempfile.TemporaryDirectory() as folder:
        gh("release", "download", tag, "-R", REPO, "-p", asset["name"], "-D", folder)
        return hashlib.sha256((Path(folder) / asset["name"]).read_bytes()).hexdigest()


def publish(tag: str, dry_run: bool, known_gaps: bool) -> None:
    version = tag.removeprefix("v")
    mac_file = f"AstroHunter-{version}.dmg"
    problems = check(tag)
    found = release(tag)
    assets = {a["name"]: a for a in (found or {}).get("assets", [])}
    if not found:
        problems.append(f"There is no release for {tag}. Start it with scripts/release.py start {tag}.")
    else:
        if not found["draft"]:
            problems.append(f"{tag} is already published.")
        for name, how in ((WINDOWS_FILE, "the Release workflow adds it after start; see its run on GitHub"),
                          (mac_file, f"on a Mac, app/scripts/release.sh, then scripts/release.py draft {tag} app/build/{mac_file}")):
            if name not in assets:
                problems.append(f"The draft has no {name}: {how}.")
        if NOTES_TO_WRITE in (found.get("body") or ""):
            problems.append("The release notes are not written yet.")
    rows = gaps()
    if rows and not known_gaps:
        problems.append(f"{len(rows)} rows of docs/PARITY.md do not say Works on both systems:\n  " + "\n  ".join(rows))
    elif rows:
        print(f"Publishing with {len(rows)} rows of PARITY.md not Works on both, as Chris agreed.")
    if problems:
        sys.exit("Not published.\n- " + "\n- ".join(problems))
    sums = "".join(f"{sha256(tag, assets[name])}  {name}\n" for name in sorted((mac_file, WINDOWS_FILE)))
    if dry_run:
        print(f"Ready to publish {tag}. SHA256SUMS would read:\n{sums}")
        return
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "SHA256SUMS"
        path.write_text(sums, encoding="utf-8", newline="\n")
        gh("release", "upload", tag, "-R", REPO, "--clobber", str(path))
    gh("api", "-X", "PATCH", f"repos/{REPO}/releases/{found['id']}", "-F", "draft=false", "-f", "make_latest=true")
    print(f"Published {tag}: https://github.com/{REPO}/releases/tag/{tag}\n{sums}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("check").add_argument("tag", nargs="?")
    s = sub.add_parser("start")
    s.add_argument("tag")
    s.add_argument("--dry-run", action="store_true")
    d = sub.add_parser("draft")
    d.add_argument("tag")
    d.add_argument("files", nargs="+")
    p = sub.add_parser("publish")
    p.add_argument("tag")
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--known-gaps", action="store_true")
    args = parser.parse_args()
    if args.command == "check":
        if problems := check(args.tag):
            sys.exit("\n".join(problems))
        print(f"Both apps are {versions()[0]}.")
    elif args.command == "start":
        start(args.tag, args.dry_run)
    elif args.command == "draft":
        draft(args.tag, args.files)
    else:
        publish(args.tag, args.dry_run, args.known_gaps)


if __name__ == "__main__":
    main()

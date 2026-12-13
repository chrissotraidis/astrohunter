#!/bin/sh
# Install AstroHunter on this Mac: build it from this checkout, put it in /Applications (or ~/Applications when
# /Applications is not writable), and open it. Run it again to update after a git pull. Nothing is deleted: an older
# copy is moved to /tmp before the new one goes in.
set -e
cd "$(dirname "$0")"
ROOT=$(pwd)

say() { printf '\n\033[1m%s\033[0m\n' "$1"; }
fail() { printf '\n\033[31m%s\033[0m\n' "$1"; exit 1; }

say "Checking this Mac"
[ "$(uname -s)" = Darwin ] || fail "AstroHunter runs on macOS."
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 14 ] || fail "AstroHunter needs macOS 14 or later; this Mac has $(sw_vers -productVersion)."
[ "$(uname -m)" = arm64 ] || echo "This Mac is not Apple silicon. AstroHunter is built and tested on Apple silicon."
# The standalone Command Line Tools can include Swift without the SwiftUI macros.
if ! xcrun --find xcodebuild >/dev/null 2>&1 && [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
xcodebuild -version >/dev/null 2>&1 || fail "Install Xcode from the App Store and open it once to finish setup. Then run ./install.sh again."
UV=$(command -v uv || true)
[ -n "$UV" ] || [ ! -x "$HOME/.local/bin/uv" ] || UV="$HOME/.local/bin/uv"
if [ -z "$UV" ]; then
  fail "uv, which runs AstroHunter's tools, is needed. Install it with:
  curl -LsSf https://astral.sh/uv/install.sh | sh
then run this again."
fi
echo "macOS $(sw_vers -productVersion), Swift $(swift --version 2>/dev/null | head -1 | sed 's/.*version \([0-9.]*\).*/\1/'), $("$UV" --version)"

say "Preparing the tools (Python and its packages, once)"
"$UV" sync --quiet

say "Building the app (a few minutes the first time)"
(cd app && scripts/bundle.sh)

DEST=/Applications
[ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
say "Installing in $DEST"
pkill -f "$DEST/AstroHunter.app/Contents/MacOS" 2>/dev/null && sleep 1 || true
if [ -d "$DEST/AstroHunter.app" ]; then
  mv "$DEST/AstroHunter.app" "/tmp/AstroHunter-before-$(date +%Y%m%d-%H%M%S).app"
fi
ditto app/build/AstroHunter.app "$DEST/AstroHunter.app"

say "Done: $DEST/AstroHunter.app, version $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$DEST/AstroHunter.app/Contents/Info.plist")"
echo "On first start it prepares the tools and lets you sign in with ChatGPT (Codex), an OpenAI API key, or Claude (Claude Code)."
[ "$1" = "--no-open" ] || open "$DEST/AstroHunter.app"


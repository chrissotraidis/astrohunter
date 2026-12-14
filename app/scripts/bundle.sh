#!/bin/sh
# Build AstroHunter.app: the Swift app, its icon, and a copy of the astronomy tools.
set -e
cd "$(dirname "$0")/.."
swift build -c release
APP=build/AstroHunter.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/tools"
# Replace the binary rather than write over it, so a copy of the app that is running keeps its own file.
rm -f "$APP/Contents/MacOS/AstroHunter"
cp .build/release/AstroHunter "$APP/Contents/MacOS/AstroHunter"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
rsync -a --delete Resources/starts Resources/tour "$APP/Contents/Resources/"
rsync -a --delete --exclude '__pycache__' ../src "$APP/Contents/Resources/tools/"
cp ../pyproject.toml ../uv.lock ../README.md ../LICENSE ../NOTICE ../skills/astrohunter/SKILL.md "$APP/Contents/Resources/tools/"
# Sign with a stable identity when there is one, so macOS remembers permissions (such as reading the Documents folder)
# across rebuilds; an ad hoc signature is new on every build and macOS asks again. ASTROHUNTER_SIGN overrides the choice.
IDENTITY="${ASTROHUNTER_SIGN:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/{print $2; exit}')}"
# A checkout in a folder that syncs to iCloud gives files Finder information, which codesign refuses.
xattr -cr "$APP"
codesign --force --deep --sign "${IDENTITY:--}" "$APP" >/dev/null 2>&1 || codesign --force --deep --sign - "$APP" >/dev/null 2>&1
echo "Built $APP"

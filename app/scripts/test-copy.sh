#!/bin/sh
# A copy of the built app with its own settings (bundle id com.chrissotraidis.astrohunter.test), for checks while the
# real AstroHunter is open. It starts from a copy of the real settings without the projects, and puts new projects in a
# scratch folder. Run scripts/bundle.sh first.
set -e
cd "$(dirname "$0")/.."
T=build/AstroHunterTest.app
[ -d "$T" ] && mv "$T" "/tmp/AstroHunterTest-old-$(date +%s).app"
ditto build/AstroHunter.app "$T"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier com.chrissotraidis.astrohunter.test' "$T/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleName AstroHunter Test' "$T/Contents/Info.plist" 2>/dev/null || true
codesign --force --deep --sign - "$T" >/dev/null 2>&1
if [ "$1" = "--fresh-settings" ] || ! defaults read com.chrissotraidis.astrohunter.test model >/dev/null 2>&1; then
  defaults export com.chrissotraidis.astrohunter /tmp/astrohunter-settings-for-test.plist
  defaults import com.chrissotraidis.astrohunter.test /tmp/astrohunter-settings-for-test.plist
  for k in projects currentProject chatLists movedChats; do defaults delete com.chrissotraidis.astrohunter.test $k 2>/dev/null || true; done
  defaults write com.chrissotraidis.astrohunter.test projectsHome "$HOME/astrohunter-ui-test"
fi
echo "Built $T. Open it with: open -n $T --args -ApplePersistenceIgnoreState YES"

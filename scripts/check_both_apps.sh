#!/bin/sh
# Fails when a pull request changes one app and not the other. Dighouse for Mac (app/Sources) and Dighouse for Windows
# (windows/Dighouse.Core and windows/Dighouse.App) are one app, so a change to what it does goes into both in the same
# pull request (AGENTS.md, Mac and Windows). A change that belongs to one system only, such as a fix for something
# only the Mac does, says why on a line of the description that starts "One app only:".
#
#   scripts/check_both_apps.sh [base..head]                 # default: origin/main..HEAD
#   PR_BODY="..." scripts/check_both_apps.sh base..head     # with the pull request's description

range="${1:-origin/main..HEAD}"
changed=$(git diff --name-only "$(printf '%s' "$range" | sed 's/\.\.*/.../')")
mac=$(printf '%s\n' "$changed" | grep -E '^app/Sources/')
windows=$(printf '%s\n' "$changed" | grep -E '^windows/Dighouse\.(Core|App)/')

if [ -z "$mac" ] && [ -z "$windows" ]; then
    echo "Neither app's code changes."
    exit 0
fi
if [ -n "$mac" ] && [ -n "$windows" ]; then
    echo "Both apps change."
    exit 0
fi
reason=$(printf '%s\n' "${PR_BODY:-}" | grep -iE '^[[:space:]]*One app only:[[:space:]]*[^[:space:]]' | head -n 1)
if [ -n "$reason" ]; then
    echo "One app changes, and the description says why: $reason"
    exit 0
fi
if [ -n "$mac" ]; then
    echo "The Mac app changes and the Windows app does not:"
    echo "$mac"
else
    echo "The Windows app changes and the Mac app does not:"
    echo "$windows"
fi
echo
echo "Make the same change in the other app's twin files (the table is in docs/loops/WINDOWS_LOOP.md), or, if it"
echo "belongs to one system only, add a line to the description that starts \"One app only:\" and says why."
exit 1

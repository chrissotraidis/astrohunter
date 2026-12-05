#!/bin/sh
# Every Mac check in one command (docs/QA.md): app/scripts/qa.sh from anywhere in the checkout. The Mac has no interface
# tests yet, so after this someone presses through the main screens by hand (docs/QA.md, "Before a release").
cd "$(dirname "$0")/../.." || exit 1
failed=""
step() {
    name="$1"; shift
    echo "== $name"
    "$@" || { echo "FAILED: $name"; failed="$failed; $name"; }
}
step "the tools' packages" uv sync --locked
step "offline tests" uv run pytest -q
step "the same words on both" uv run python scripts/words_parity.py --check
step "the same lists on both" uv run python scripts/port_swift_data.py --check
step "the same version on both" uv run python scripts/release.py check
step "the Mac app builds" swift build --package-path app
step "the Mac app's tests" swift test --package-path app
echo
if [ -n "$failed" ]; then echo "Failed:${failed#;}"; exit 1; fi
echo "Every Mac check passed. Left for a release: the press-through by hand, READY_LOOP's first run, words and links, and PARITY's rows (docs/QA.md)."

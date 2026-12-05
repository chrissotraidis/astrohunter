# Design

AstroHunter should feel like one calm, plain tool that a first-time user can follow. It keeps the design rules of its sister app, Dighouse, with the sky in place of the ground. Check every change against these rules in the running app, at 1440 × 900 and at 1280 × 800.

## Words

- **Fewer words is the work.** One sentence for one idea, 25 words at most. Use a picture or a control wherever one can carry the meaning.
- **One word for one thing:** a **find** (not a signal, a detection or a candidate, except where "candidate" is a catalogue's own word), a **target** (the star or field a project is about), an **observation** (one dated product from one instrument), a **prediction** (saved before the reveal), the **reveal** (opening the held-back observations), the **pixels** (the image behind a light curve), a **blink** (stepping between dated images), a **second opinion** (not a second look), and **too little data** (not "no result"). Code and tool names may keep older words.
- **Plain words a newcomer knows.** Explain a term where it first appears: a light curve is a star's brightness over time. Show no raw JSON or internal IDs, and a file path only where a person needs it. Catalogue numbers such as TIC 1504460 are names people use, and are shown.
- **Say what happens next,** and who does it.

## Layout

- **One page at a time:** Home, a chat, New project, the Toolbox, Settings. A project puts its workspace beside the chat.
- **Projects first.** A project is the home for its work: the sidebar lists projects before loose chats, each project's chats fold under it, and the project page lists them. Blind tests sit in a group of their own.
- **A chat's title never shows a place.** `ChatThread.label` takes boxes and coordinates out; show titles through it.
- **One main button per screen** (`PrimaryButton`). Everything else is `SecondaryButton` or plain.
- **A number means one thing everywhere.** If the header says 6 need you, the overview and the list say 6 too.
- **Nothing truncates to "…".** Shorten the label, use an icon with help text, or move it.
- **Dense maps stay readable.** Labels show on hover, on selection or when zoomed in.
- **An empty screen says what is missing** and offers the one next step.
- **Progress shows in place,** not in a pop-up window.
- **One surface.** A grouped panel or card uses `.panel()` or `.surface(hover:)`; a card that is a button uses `SurfaceButton`, which lifts and warms under the pointer. Do not draw a box by hand with a fill and a stroke.
- **One spacing scale.** Paddings and gaps are 2, 4, 6, 8, 10, 12, 14, 16, 20, 24, 32 or 48 points (0 and 1 for hairlines). Pages sit 24 or 32 points in from their edges; a panel's rows are padded 14; a group heading sits 20 below the group before. A padding that lines something up under an icon or a bar may be any number, with a `// aligns` comment. `tests/test_app_spacing.py` checks it.

## Controls

- **Reuse what exists:** `PrimaryButton`, `SecondaryButton`, `CardButton`, `IconButton`, `RowButton`, `PillMenu` and `Badge` in `Controls.swift`.
- **Colours come from `Theme`.** Every font size is multiplied by `Theme.scale`, so all five text sizes work.
- **Keyboard and pointer both work.** Every control can be reached from the keyboard. Escape or a click outside closes a sheet or a menu. Icon-only buttons have help text.
- **A greyed-out control says why** when you point at it.
- **Recheck every control you rewire** in the running app, not only in the build.

## Pictures of the sky

- Show images at a stated scale (arcseconds across, or pixels and the pixel size), with the find ringed and north and east marked.
- Show light curves with their time system and units, each predicted window marked, and observations with too little data drawn as gaps.
- Make every picture from archive files with AstroHunter's own tools, and name the instrument, the reduction and the date in the caption.
- The colours come from the night sky: midnight navy surfaces, starlight cream text, pale cyan for data, and amber for what needs you. No look borrowed from lidar or maps of the ground.

## Accessibility

- VoiceOver reads every control and every status.
- Colour is never the only signal: pair it with an icon or a word.
- Respect Reduce Motion.

## Checking a change

- **Screenshots** of the test copy (`app/scripts/test-copy.sh`) in the Night look, at both window sizes, beside the same screen in Dighouse ([PARITY.md](PARITY.md)).
- **Words counted** on the pages you touched, with the method in [HANDOFF.md](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/docs/HANDOFF.md). Counts must not grow without a reason.
- **Speed:** `-measure YES` writes `perf.log`. A change adds no new stall over 250 ms.

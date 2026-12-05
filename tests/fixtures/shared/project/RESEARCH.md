# Research record: Shared fixture

**In short.** This project asks: Which banks in the north field are built? So far 2 of 4 squares of ground (tiles) have been looked at, and 7 features that looked built were marked. 3 have decision suggestions, 4 lack suggestions, and 5 have second opinions. A person has decided 1 of 6. 1 find is kept as a layer on the map: a measured rise goes to a person when the second model calls it built and its shape ranks in the top half here, a shape the bulk look pointed at when the second model calls it built, and either when a person raises it. 1 published source was read, 1 could not be opened.

**The finds.**

- [C-001 Low bank × ditch](candidates/C-001.md): waiting for a person's decision.
- [C-002 Stream bank](candidates/C-002.md): waiting for a person's decision.
- [C-003 Curved rise](candidates/C-003.md): waiting for a person's decision.
- [C-005 Measured rise 2](candidates/C-005.md): waiting for a person's decision.
- [C-006 Measured rise 3](candidates/C-006.md): waiting for a person's decision.
- [C-007 Field boundary](candidates/C-007.md): modern feature, decided by Chris.
- [C-004 Measured rise 1](candidates/C-004.md): kept on the map.

**How to continue.** Open this folder in AstroHunter (File, then Open Project Folder) and ask the agent to carry on. It reads this record first, so nothing listed here is done twice. Next: look at 1 tile nobody has looked at yet.

Updated 2026-12-01 06:57. Started 2026-12-01.

## Where things stand

- **Ground:** 2 survey downloads, 0.75 sq km, in 2 areas: North field, unnamed ground.
- **Tiles looked at:** 2 of 4, 1 unreadable.
- **Finds:** 7, of which 1 decided by a person and 1 kept on the map.
- **Sources:** 1 read, 1 could not be opened, 0 not relevant.
- **Literature searches:** 0.

## Still to do

- Look at 1 tile nobody has looked at yet.
- Give C-004, C-005, C-006 a slice through the laser points.
- Give C-004, C-005, C-006 a check of open maps for modern features.
- Give C-004, C-006 a second opinion from another model.
- Search the literature for C-002, C-003, C-004, C-005, C-006; no source has been read for them.
- Try the 1 source that could not be opened (listed below); a person can open them in the Sources tab and hand them to the agent.
- Decide C-001, C-002, C-003, C-005, C-006: a person makes each decision.

## Data used

| Survey | From | Flown | Area | Ground returns per sq m | Cell |
|---|---|---|---|---|---|
| own:my-survey.tif | Imported by a person | not stated | 0.25 sq km | 0.0 | 1 m |
| usgs:TEST_2020 | USGS 3DEP | 2020 | 0.50 sq km | 6.2 | 0.5 m |

## Ground looked at

Of 4 tiles, 2 were looked at: 1 looked built, 1 nothing. A tile marked nothing or natural was looked at and showed nothing built; that is a result too, and it saves the next person from looking again without a reason.

Looked at by model-a (1), model-a (sorted in bulk) (1).

| Tile | Verdict | Note |
|---|---|---|
| t1-r000c000 | looked built | A straight bank with a ditch beside it |
| t1-r000c001 | not yet |  |
| t1-r001c000 | unreadable |  |
| t2-r000c000 | nothing | Ploughed flat |

## Finds

| Id | What | Status | Slice | Second opinion | Open maps | Sources read | Decision |
|---|---|---|---|---|---|---|---|
| [C-001](candidates/C-001.md) | Low bank × ditch | Marked, not yet checked | rises 1.2 m above the ground around it, in the ground | agrees (model-b) | nothing modern nearby | 1 | Suggested: No match in the sources read |
| [C-002](candidates/C-002.md) | Stream bank | Marked, not yet checked | 1.4 m above the line between the slice's ends, in the ground | disagrees (model-b) | nothing modern nearby | 0 | Suggested: Natural feature |
| [C-003](candidates/C-003.md) | Curved rise | Marked, not yet checked | 0.9 m below the ground around it, in the ground | agrees (model-b) | nothing modern nearby | 0 | Suggested: Natural feature |
| [C-004](candidates/C-004.md) | Measured rise 1 | Marked, not yet checked | not yet | not yet | not yet | 0 | waiting |
| [C-005](candidates/C-005.md) | Measured rise 2 | Marked, not yet checked | not yet | agrees (model-b) | not yet | 0 | waiting |
| [C-006](candidates/C-006.md) | Measured rise 3 | Marked, not yet checked | not yet | not yet | not yet | 0 | waiting |
| [C-007](candidates/C-007.md) | Field boundary | Modern feature | 1.4 m above the line between the slice's ends, in the ground | disagrees (model-b) | nothing modern nearby | 0 | Modern feature, by Chris, 2026-12-01 |

## What has been read

### Read

- **Barrows of the Downs** ([link](https://doi.org/10.2307/503404)). For C-001. Lists one barrow, on the next hill.

### Could not be opened

These are the next ones to try: a person can open each in the Sources tab and hand it to the agent.

- **County survey 1974**. For C-001. The scan would not load.

## Literature searches run

None yet.

## History

No runs yet.

The full history is in [notes/INDEX.md](notes/INDEX.md), the dated notes, and the project's git log.

## How this project keeps its record

AstroHunter rebuilds this file from the records, notes and logs whenever a run ends, a decision is recorded or the project is opened, so do not edit it by hand: write in notes/ or in a find's Notes instead. It holds no coordinates; those stay in private/ on the PC that made them.

- [PROJECT.md](PROJECT.md): the question and the rules.
- [METHODOLOGY.md](METHODOLOGY.md): how the search is done here, and lessons learned.
- RESEARCH.md: this file.
- candidates/: one record per find, with its pictures, checks, sources and decisions.
- notes/: a summary of each run, listed in notes/INDEX.md, and a dated log of every step.
- notes/record.json: which surveys were used and which tiles were looked at, without locations, so the record survives when the project is shared.
- sources/: the log of every source, and pages a person saved for the agent.
- reports/: drafts for a heritage authority, sent only by a person.
- private/ and data/ hold locations and downloads. They stay on this PC and out of the history.

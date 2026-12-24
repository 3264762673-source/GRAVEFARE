# GRAVEFARE · The Forty-Eighth Seat

English-first campaign design with a complete Simplified Chinese edition. This directory is an authored proposal. It does not change live mission state, recorded performances, purchases, account saves or an existing release.

Open **GRAVEFARE.html** locally. The language switch preserves the active page and the five route choices. “Walk routes” opens the outcome table. The printed editions carry one example. Every diagram is schematic. Capacities, times and dimensions are targets for a vertical slice.

## Editing

* `book.txt` contains the coast, people, disturbance and five chapters in reading order.
* `layout.txt` contains the mission graphs and choice text. `plans.txt` supplies the tactical notes. `floorplans.js` owns the schematic geometry in a 720 by 310 drawing grid.
* `end.txt` contains the three final encounters, the resolution and the mobile tuning brief.
* `dialogue.tsv` is a UTF-8 spreadsheet with a header. The first 64 rows replace the existing cue text on paper. The last eight require new takes. Do not layer them over the existing English audio.

In the paired text files each page starts with an @ header. The next line gives the lead. A single vertical bar separates English from Chinese. # begins a subhead, > a margin note. In the route file ! denotes the budget, = the nodes, ? and + the two choices. The level designer may reverse the yard switch order independently of route choices.

From the project root run `python3 docs/field-study/gravefare/build.py` to build the offline HTML. It checks cue ID, cut length, scene number and speaker against the current Godot scripts. Print from Chrome with backgrounds on, no browser headers and the stylesheet page size. Use English for recording. Time-check replacement voices before switching transcripts or subtitles.

## Integration notes

Keep the public project branch and the live build separate from narrative drafts. The story does not require a server schema or commerce change.

| Chapter | Current owner | Proposed trigger |
| --- | --- | --- |
| 01 | game/induction/field_mission.gd | Store the circuit decision before the winch. Keep the relay and the crossing distinct. |
| 02 | game/greyline/foundry/field_foundry.gd | Carry the first isolated line to the test panel. Replace the former ending at cut 24 with the blocked freight line. |
| 03 | game/greyline/yard/yard_mission.gd | Switch count drives the drawing reveal. The raft decision is separate from switch order. |
| 04 | game/greyline/archive/field_reliquary.gd | Stage cut 42 before the proof lift. Only the completed test releases the cylinder. Keep the return grate and lift recall. |
| 05 | game/greyline/dawn/field_dawn.gd | Resolve the reef, pen or rack at the east winch. Keep the real lever, bridge state, boarding hold and rescue count authoritative. |

The five bits of a single run are independent of the existing best-route stamps. Default missing values to B A B A B, respecting recovered valve and brake state. Keep the shellfish, plant and scavenger reactions local to the chapter. Never charge a player for a rescue outcome.

The book reuses the project's bell, storm, pressure, pumps and dawn paintings from `assets/client/seven/`. No external media, network connection or credentials are needed to read it.

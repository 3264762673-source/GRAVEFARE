# Grey Line • A1 and A2 campaign writeback

Run after the regular project import. Use a different tag on each run. The [launcher](field_legacy_win.py) creates a new private HOME in `tmp/answer/ledger/<tag>/` for one native play process and one restart process. The [driver](field_legacy_win.gd) refuses to overwrite a profile. Both files live under the tests directory excluded by all three [export presets](../../export_presets.cfg).

```sh
.venv/bin/python tests/induction/field_legacy_win.py "$GODOT_BIN" high-first
.venv/bin/python tests/induction/field_legacy_win.py "$GODOT_BIN" low-first --lang en --order low_high
```

## What changes

* Start with a synthetic version 1 profile that has two unlocked missions, armour II already acknowledged, training complete, a first campaign time of 287.25 s and nondefault sound, video and input preferences.
* Use the [existing route](field_through.gd) to complete both Grey Line chapters while tapping the skip controls. Check the profile, including its file hash, at both reports, between chapters, and after returning to the menu. All observations up to the original campaign victory must match the initial snapshot.
* Open Mission Select, verify the third row is locked, and select the real [D54Foundry](../../game/d54/m2_foundry/D54Foundry.tscn). The ordinary D54 visitor contributes only its synchronous player-intent decisions. The game controls spawning, movement, damage, objectives and completion. No fixture substitutes for the map and no script changes player health, position or mission completion.
* Require the original campaign result screen with its Next button focused. Win the mission in the requested order, register the actual game time as a new best, unlock the third campaign row, and receive armour III. Training, armour acknowledgement, the first mission time and preferences remain unchanged. The script never opens the third mission.
* Restart in a fresh native process with the same temporary profile. Reopen Mission Select. Require the third row to be enabled, the earned best to match and the file digest to remain unchanged between completion and the new launch.

The optional `--route visit` starts at the second Grey Line chapter, skips its opening and returns through the pause menu before completing the original foundry. This is a shorter diagnostic. Only the default route covers both Grey Line victories.

## Reading the result

Require the launcher to exit successfully and print `GREYLINE_LEGACY_RESULT` with zero failures. It rejects a missing engine marker, error log, incomplete observation set, save mismatch or missing image. `summary.json` records source revisions, engine-log digests, profile snapshots and campaign statistics. Each process has `args.json`, `run.log` and `result.json`. The four pictures are `play/campaign_before.png`, `play/original_play.png`, `play/campaign_report.png` and `restart/campaign_after.png`.

These are functional checks with an 844 × 390 native window, synthetic touch menu events, Dummy audio, fixed simulation rate and scripted gameplay. No timing or mobile-device performance conclusions follow. Release PCKs, live browser input and hosted service behavior require separate checks.

## Source results on 14 December

Two functional walks and two fresh-process restarts used Godot 4.7.2 on Apple M2 with Compatibility rendering and a fixed rate of 30. Both revision pairs read `b4b23496`. Other work was in progress in this checkout. Keep the pre-export evidence separate from the immutable pack checks.

| Evidence under `tmp/answer/ledger/` | Order and language | Grey Line kills in chapters 1 and 2 | Original M2 best | Checks including restart |
| --- | --- | ---: | ---: | ---: |
| greyLegacyA | High then low, Chinese | 44 and 31 | 42.0867 s | 185 + 14 |
| greyLegacyB | Low then high, English | 44 and 30 | 41.4333 s | 185 + 14 |

The two launchers found no engine errors. The third row changed from locked to selectable. In each case, the only changed snapshot fields were the best-time table, earned tier, unlocked mission count and digest. The third mission was never opened. In the English capture the original Mission Select rows sit flush against the left of the 844 × 390 viewport and the first label crosses the highlight edge. This visual issue is in the legacy selector. Neither result panel exhibited that overlap.

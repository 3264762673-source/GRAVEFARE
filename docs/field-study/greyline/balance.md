# Grey Line · lesson and supply review

Role 09 reviewed A3 to A5 on 2026-12-14. The [acceptance plan](acceptance.md) keeps the later release checks separate. This review covers two local missions. Leave the campaign, its difficulty settings and the 44 scheduled opponents in the station unchanged.

## What changed

1. **Early equipment switch.** A player can change equipment before entering the gallery. The original lesson credited only the starting item and let the next pack through one physics tick after an early switch. [The mission](../../../game/induction/field_mission.gd) now credits a real ranged hit against a mission opponent, recognises completed refills of the selected firearm and tests the actual capacity including a chambered round. It reads the cycle origin during a quick swing. A deliberate change to a blade still exits the lesson.
2. **Action cues.** [The guide](../../../game/induction/orders.gd) asks for a switch when the held item has no ammunition and another ranged item has some. If the whole inventory is dry, the existing melee instruction takes over. A refill in progress carries a status line without an extra tap cue. It cannot earn credit after the pack has already been released. A calibration cannot count as a refill.
3. **Immediate skip at the foundry.** The original first two pads could be collected while hidden. The reveal queue then tried to assign a freed node in the shared load stager. The lead moved the entrance supplies to the front of the [chapter scene](../../../game/greyline/foundry/FieldFoundry.tscn) queue in `40f6d76a`. The shared stager remains unchanged.
4. **Waypoints on the camera plane.** The [field HUD](../../../game/hud/hud.gd) now uses its local bearing for a side or rear objective without first projecting it through the camera. An exact side bearing previously produced six zero-depth errors during the pickup sweep. The forward point still matches the engine projection.

## Traversals

These are development runs at 844 × 390 with a 30 fps limit, encounter seed 54 and a scripted input pilot. The first chapter used aim seeds 7311–7319. Each second chapter matrix used six paired seeds 5402–5407 across three graphics presets and two cut policies. Low first ran in Chinese and high first in English. Runs were taken during development, so the rows stay separate. They do not establish human or phone difficulty.

The table gives the median and observed range. Gameplay seconds come from the mission clock. Damage includes absorbed hits. Restored armour is the actual melee credit up to the cap.

| Run set | Route | Runs | Gameplay seconds | Damage | Melee armour | Kills |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| greyPair | Station | 9 | 69.09 (63.90–73.83) | 112 (8–152) | 45 (6–84) | 44 |
| foundryAlpha | Low first | 6 | 34.96 (30.98–37.80) | 75.5 (0–140) | 28.5 (0–44) | 28.5 (27–30) |
| foundryAlpha | High first | 6 | 39.50 (35.17–41.39) | 69.5 (32–174) | 27 (12–66) | 31 (28–31) |
| foundryDelta | Low first | 6 | 35.46 (30.86–38.39) | 62 (44–136) | 29 (20–32) | 28.5 (26–30) |
| foundryDelta | High first | 6 | 38.64 (34.36–46.17) | 50 (12–123) | 23.5 (6–39) | 30.5 (29–31) |

All 33 runs completed without a death. Peak live counts reached 5 of 7 in the station and 8 of 8 in the foundry. The foundry exit opens after the valves and cooling, so the number of kills varies. The high route took a median 4.25 s longer in the first paired set and 4.34 s longer in the second. Both sets show a longer crossing after the high valve. In Delta, the median interval between saves was 20.45 s from the high valve and 13.60 s from the low valve. These intervals are pilot ticks outside the films. The longest observed interval in Delta was 26.3 s. It gives a scale for possible replay time between saves. There were no natural retries to measure.

Watching a machine move during a film can shorten the time spent waiting in gameplay. In Delta the median gameplay times for watching and skipping were 31.06 s and 38.17 s on the low route, and 34.84 s and 46.01 s on the high route. The small groups used different aim seeds. Keep the route asymmetry and current speeds until player testing shows a problem.

## Resource samples

The observers on [the station](../../../tests/induction/field_economy_station.gd) and [the two routes](../../../tests/induction/field_economy_route.gd) subscribe to the existing event bus. Each ledger records actual accepted pickups, reserves plus loaded rounds, and four snapshots from arrival through both checkpoints to the exit. The conservation check compares initial stock plus collected stock against expenditure and final stock in death-free runs.

| Independent run | Starter stock across four marks | Starter units spent | Pickup on this traversal | Dry attempts |
| --- | --- | ---: | --- | ---: |
| Station, fixed 30 headless, `economy/run01` | 240 → 214 → 150 → 130 | 110 | One equipment pad | 0 |
| High first, rendered, `pickupRealtime` | 240 → 208 → 175 → 169 | 71 | 25 health | 0 |
| Low first, rendered, `pickupLow` | 240 → 240 → 213 → 202 | 62 | One ammo pickup | 0 |

The low-first ledger was repeated with the renderer at 844 × 390, a fixed 20 Hz simulation clock, encounters 54 and aim seed 5402. The same route accepted 24 starter units and 4 cells, then reached the exit with 202 starter units and 24 cells. The earlier headless attempt in `economy/low_after` emitted a null-material error and was excluded. The new run passed 30 checks with a clean log. Both normal traversal matrices above also include verified low-first journeys.

### Forced states

- [The lesson check](../../../tests/induction/field_economy.gd) injects target placement and a cleared second pack, then uses actual touch events. Before the change, 11 of the original 26 assertions failed. The interval was 0.017 s. After the change the interval was 3.00 s with a quick swing and a completed refill. The rendered Chinese run passed those 26 checks. The expanded fixed-step Chinese and English checks each passed 39 assertions, including an ignored practice window of 6.017 s and an interrupted refill followed by a switch at 0.35 s.
- [The opening race](../../../tests/induction/field_economy_entry.gd) moves directly onto the first health pad at the earliest allowed skip. Both the rendered and headless baselines failed two of six checks and emitted a script error. After the reorder both passed all six. The rendered opening had 11 pending nodes at frame 17 before the change and zero after. The headless opening had 22 pending at frame 6 before and 9 after, with both entrance pads already visible.
- [The recovery sweep](../../../tests/induction/field_economy_recovery.gd) moves directly onto the 24 pads with controlled health and armour. All 10 equipment pads and 5 health packs in the station triggered. One duplicate grants 10 cells. The complete 12-item cycle matched every touch preview and only the precision item offered a scope. In the foundry all four supply boxes, three health packs and two armour shards triggered. Each box gives 24 starter units plus 4 cells when the starter is held, or 8 starter units plus 10 cells when the precision item is held. A health pack grants 25 up to the overheal limit. Armour shards filled a 12-point deficit and did nothing at full armour.
- At both station checkpoints and both foundry valves the sweep zeroes ammunition, injects lethal damage and calls the real checkpoint continuation. Each restore gave 100 health, 100 armour, 24 loaded starter units and 216 in reserve. The precision item returned with 5 loaded. Its reserve was 15 in the foundry and 95 after collecting the plasma item in the station. Plasma contributes 80 cells when retained equipment is reissued. No consumed pad returned. The Chinese 60 and English 30 fixed-step headless sweeps each passed 181 assertions. These checks use invulnerability only for placement and disable it for the forced death. The [separate valve fixture](../../../tests/induction/field_foundry_checkpoint.gd) covers both orders and the actual continue button.

## Reproduction

Supply an isolated `HOME` and a fresh `CHECK_OUT` directory for each check. Use the prepared project, the installed Godot binary and the import procedure in the [README](../../../README.md). Run the second chapter in a rendered window. Its dummy renderer can produce a null-material error. Reject that run even if the script prints a passing marker. The rejected capture `economy/run05` also exposed the freed-pickup error. Keep those logs for diagnosis.

```bash
case_dir="$PWD/tmp/answer/economy/replay-low"
mkdir -p "$case_dir/home"
HOME="$case_dir/home" CHECK_OUT="$case_dir" "$GODOT_BIN" --path . \
  --audio-driver Dummy --resolution 844x390 --disable-vsync --max-fps 30 \
  --script res://tests/induction/field_economy_route.gd -- \
  --language=zh --v2-seed=54 seed=5402 guide=on shots=off order=low_high cuts=skip \
  > "$case_dir/check.log" 2>&1
python3 tools/field/greyline_balance.py "$case_dir"
python3 tools/field/greyline_balance.py tmp/oath/endurance/greyPair \
  tmp/answer/foundryAlpha tmp/answer/foundryDelta
```

[The reader](../../../tools/field/greyline_balance.py) requires a matching success marker, a successful result file and a clean engine log. It rejects incomplete station runs, duplicate paired routes and inconsistent branch records. Every interval is printed as minimum, median and maximum. Retain the original engine exit code separately. A browser check and physical phone testing remain independent of these local samples.

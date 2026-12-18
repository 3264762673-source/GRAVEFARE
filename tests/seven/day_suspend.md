# Two thumbs across an interruption

[The interruption check](day_suspend.gd) exercises the first preview and the first pending equipment change in a live opening encounter. It uses the ordinary controller, does not freeze the mission and never injects a successful input receipt. The player starts with the default selection. There is no automatic firing.

## Cases

Keep a contact on the left stick. With the other contact, either lift the relay into view for one presented draw or press the swap control before physics can accept it. Apply each interruption separately to both actions.

- Open the real pause menu and resume through the game root.
- Send application focus loss and recovery to both the touch controls and the relay owner.
- Repeat for window focus, reversing the delivery order on loss.
- Deliver the application pause and resume notifications.

The three notification cases simulate engine callbacks. The computer and test window remain active. The check requires empty contacts and no pending requests, no camera turn from a stale drag, no charge spent, no accepted switch and the original next item after an old release.

Reuse the same finger for a new preview and release. Open the menu in flight, check the world lamp and cooldown stay fixed for four physics ticks and resume. Deliver a late duplicate release and one new switch. Expect one launch, one scan, one selection, one visible new model on its first accepted draw and an updated preview. The lamp must complete even though the equipment changed.

## Repeat

Use the instructions for [a clean desktop profile](day_switch.md#reproduction) with the script `res://tests/seven/day_suspend.gd`. Match the chapter, quality and frame cap to the table. Use seed 54, English, Dummy output and 844 × 390. Require a clean log and `DAY_SUSPEND_RESULT` with positive checks and zero failures. The test records the number of requested updates and presented views, each interruption, both selected items and signal counts in `result.json`. Run only one renderer at a time.

## Results

All folders below are under `tmp/seven/day24/`. The machine was an Apple M2 running macOS 26.5.2 and Godot 4.7.2 Compatibility. No mobile OS lifecycle or physical touchscreen was tested.

| Folder | Chapter | Quality | Clock | Views / updates | Checks |
| --- | --- | --- | --- | ---: | ---: |
| `rimSuspendF` | Foundry | Low | 30 Hz cap | 66 / 66 | 80 |
| `rimSuspendB` | Belfry | Medium | 60 Hz cap | 132 / 132 | 80 |
| `rimSuspend15` | Foundry | Low | Fixed 15 Hz | 33 / 33 | 80 |
| `rimSuspend120` | Belfry | High | Fixed 120 Hz | 264 / 264 | 80 |

In all four processes the default Last Light stayed equipped through eight interruptions. A deliberate touch in flight selected Far Beacon once. The next preview was Track Cutter. The 495 requested updates all got a draw. The fixed clocks check ordering across different update rates. Real-time performance requires a separate capped run.

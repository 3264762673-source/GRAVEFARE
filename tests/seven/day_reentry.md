# The first turn after Execute

During an execution, keep the left thumb moving. Start a short rightward swipe in the free area or on Melee as the camera returns. Keep the same finger down and make a tiny correction when the hands return. The correction should match a fresh touch. Pressing an unavailable action during the close-up must leave no order for the next frame.

## Two causes

The [field pad](../../game/induction/field_controls.gd) receives packets as they arrive. The first-person lunge finishes on a physics tick. The elite close-up can finish on a display update between two physics ticks.

1. The old pad cleared the requested turn on each locked tick but continued increasing the gain for the next drag. The next small correction used the faster part of the curve. The pad now forgets the old stroke when the lock begins. It still records adjacent positions throughout the shot. Hidden travel cannot build up a turn or advance its gain.
2. A down edge on the last locked draw could survive until an already playable physics tick. The pad checks the lock when the button receives the contact. A rejected press cannot arm an action, even when no physics tick intervenes. A held melee finger can still turn after release of the camera. A consumed primary or scope contact still requires a fresh press.

The player sets the lock, the actor and stage own the timing, and the existing controls own movement and the response curve. The change adds no debounce interval. The left stick, pause control, relay owner, inventory, normal charge and cooldown rules, English voice and non-field controls are unchanged.

## Paired traces

The [replay](day_reentry.gd) enters the actual chapter. A private profile forces the existing touch layer on a desktop. The test stops mission progression, places one target at 1.9 metres and makes it eligible. The player confirms through a viewport touch. The observer sends a four-unit drag after each displayed frame in the final 185 ms and a two-unit correction after the first unlocked draw. These are canvas units. It reads the player's yaw, not camera sway. The independent reference is the same two-unit correction on a fresh stroke.

A full run covers five paths. The free area and the melee circle both keep the moving contact across a first-person finish. A third path passes look to an incoming finger after its first drag. A fourth leaves the right thumb still until release. The final path stays on the free area through an elite close-up. The actions listed below are extra taps in the locked interval. The reference starts at `83759037`.

| Suffix | Chapter and tier | Fixed Hz | Packets per drag | Attempt | Path |
| --- | --- | ---: | ---: | --- | --- |
| Slow | Foundry medium | 15 | 1 | Dash | All five |
| B | Belfry low | 30 | 1 | Fire | All five |
| F | Foundry medium | 60 | 4 | Swap | All five |
| Nine | Belfry low | 90 | 1 | Fire | Elite |
| Hundred | Belfry low | 100 | 4 | Fire | Elite |
| Fast | Belfry low | 120 | 4 | Fire | All five |
| Faster | Foundry medium | 144 | 8 | Swap | Elite |
| Fire | Belfry low | 165 | 1 | Fire | Elite |
| Wide | Foundry medium | 165 | 1 | Swap | Elite |
| Melee | Foundry medium | 165 | 1 | Melee | Elite |
| Max | Belfry low | 240 | 1 | Dash | Elite |

Before the change a fresh stroke moved 0.24345°. At 30 and 60 Hz the held moving thumb turned 0.56938° on both first-person paths and after the close-up. The still thumb and handoff stayed at the reference angle. At 15 Hz the free-area turn was 0.5053°, the melee turn already matched the reference, and the close-up gave 0.5651°.

The elite runs identified five cases with zero physics steps between the last locked packet and the camera return. At 100 and 165 Hz a Fire tap spent one round. At 165 Hz a Swap tap changed the equipped item, and a Melee tap borrowed the blade and started a cut. The correction in each case was 1.70814°. At 240 Hz Dash started and the turn was 3.98566°. These rates deliberately change the relative phase of the display and the 60 Hz physics clock. They are simulated rates.

With `c86ae740`, all 27 corrections measured 0.24345° to five decimal places. The eleven replays passed 356 checks, compared with 27 failed checks in the original runs. Across 2,785 locked draws the observer exercised the final interval 403 times. Each pair had identical locked draw counts, drag iteration counts, final tick gaps and final draw gaps. All five zero-step cases now leave the original equipment and 24 loaded plus 216 reserve intact. The other 22 paths also preserved their resources. No press from the locked interval triggered a shot, cut, switch or dash after return.

Match `tmp/seven/day24/returnBefore*` to `returnAfter*` by suffix. Inspect `result.json` in each directory. The paired rows are in `returnCompare/paired.json` with the old value first. `tick_gap` counts intervening physics steps. `locked_pending` is the peak requested angle observed during the locked interval. It fell to zero. The direct comparison uses the default return with no action after release. The later optional test below adds a new press.

## First valid press

For `next=fire`, `next=dodge`, `next=swap` or `next=cancel`, the observer keeps an additional contact on that button during the elite close-up. On the first unlocked draw another finger presses the same button. The observer drags and cancels the original contact while the new one is still down, then lifts or cancels the new one. It makes the same small correction with the turning finger. This is a multi-contact stress test of ownership. The baseline correction and ordinary strafe use the existing touch layout.

The observer checks the first subsequent draw that includes a physics sample, then follows release, cooldown, magazine and reserve, next-item preview, scope eligibility and an additional fine correction with the recycled pointer index. A swap should show the next item and allow Aim only on the new sniper. A tap spends one round. A cancelled tap spends none.

Ten follow-up runs passed 330 checks. Every new action and turn reached the first draw after sampling. The old contact never fired on release. Two cases at 165 Hz and one at 120 Hz needed two draws to reach the next physical simulation tick. The remaining cases needed one draw.

| Suffix after `return` | Chapter | Clock | Repeated locked tap | New action | Packets | Draws to sample |
| --- | --- | --- | --- | --- | ---: | ---: |
| SlowB | Belfry | Fixed 15 | Dash | Swap | 1 | 1 |
| SlowF | Foundry | Fixed 15 | Swap | Dash | 8 | 1 |
| ReadyB | Belfry | Fixed 30 | None | Fire | 1 | 1 |
| ReadyF | Foundry | Fixed 60 | None | Swap | 4 | 1 |
| LateB | Belfry | Fixed 100 | Fire | Dash | 4 | 1 |
| FastB | Belfry | Fixed 120 | Dash | Cancel | 1 | 2 |
| LateF | Foundry | Fixed 165 | Swap | Cancel | 1 | 2 |
| QuickF | Foundry | Fixed 165 | Melee | Fire | 1 | 2 |
| LiveB | Belfry | 30 FPS cap | Dash | Fire | 4 | 1 |
| LiveF | Foundry | 60 FPS cap | Fire | Swap | 1 | 1 |

The two uncaptured capped sessions used all five paths. In Belfry the fresh shot, a change from 24 to 23 loaded and a 0.24345° correction were confirmed by the next sampled draw. In Foundry the fresh switch and turn both registered, and the next item matched the preview. The measured intervals from the injected input to the end of that sampled draw were 30.62 and 16.77 ms respectively. They are two desktop observations. The fixed rate samples are only for ordering.

## Reproduce

Use the [isolated launcher](day_wake.md#repeat), naming it `check_field_return`. Set the script to `res://tests/seven/day_reentry.gd` and require `DAY_REENTRY_RESULT` with a positive count and zero failures. Each invocation needs a fresh private HOME, English, seed 54, 844 × 390, the default 60 physics ticks and Dummy audio. Match the requested tier to the saved setting. Use one renderer at a time.

```bash
check_field_return passB low 1 30 --fixed-fps repeat=fire
check_field_return passF medium 2 60 --fixed-fps repeat=swap packets=4
check_field_return between low 1 100 --fixed-fps elite_only repeat=fire packets=4
check_field_return first medium 2 165 --fixed-fps elite_only repeat=swap next=cancel
check_field_return cappedB low 1 30 --max-fps repeat=dodge packets=4 next=fire
check_field_return cappedF medium 2 60 --max-fps repeat=fire next=swap
```

Use `elite_only` for the single-camera pairs and the fixed-rate follow-ups. Ignore test exit codes alone. Inspect `run.log` and `result.json` and reject warnings, errors and leaks. The host was an Apple M2 running Godot 4.7.2 Compatibility. Physical touchscreen timing, display latency and phone frame pacing remain unmeasured.

## Existing checks

The [interruption replay](../induction/field_interrupt.gd) passed 119 checks starting from each chapter. The two [touch replays](../induction/field_phone.gd) passed 36 each. The twilight edge cases passed 94, the grip and layout test passed 136, and the [last shot](day_clasp.md) passed 40 at 15 Hz with menu pause in Belfry and 39 at 60 Hz with index reuse in Foundry. The overlapping plate case passed 164 checks and the chapter-change feedback case passed 47. The two suspension runs passed 80 checks each for menu and focus transitions during a relay preview and a queued swap.

The import and 1,453-script checks passed with no errors or stale imports. The nine client dependency checks passed with no server scripts loaded at entry. Only the new test was formatted. Its lint diagnostics were empty.

### Switch and next input

Four uncaptured [switch replays](day_switch.md#reproduction) passed 78 checks each. The six selections per run included a second cycle with a quick action. Each blade response began one physics tick after its request. Both ranged responses in every run occurred 16 ticks after the selection. All 913 observed updates reached a draw.

| Folder under `tmp/seven/day24` | Room | Tier and cap | Updates | First blade, tap to draw (ms) | Repeat, tap to draw (ms) | First blade, acceptance to draw (ms) |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| returnClockLowB | Belfry | Low 15 | 129 | 79.07 | 65.96 | 21.65 |
| returnClockLowF | Foundry | Low 15 | 131 | 79.81 | 68.61 | 19.89 |
| returnClockB | Belfry | Low 30 | 226 | 40.73 | 35.24 | 16.11 |
| returnClockF | Foundry | Medium 60 | 427 | 28.07 | 24.89 | 15.35 |

The first blade draw still cost more than its repeat in each launch. The change targets stale input and keeps the existing swap animation. Per-selection event offsets are in `returnCompare/switches.json`. Across the 11 paired repeats, 10 first-press trials and 16 existing checks, 37 positive runs passed 1,988 assertions. `returnCompare/pass-list.json` lists their names and counts. Each entry matched its own result marker and structured result, with a clean log. The earlier failed runs remain separate.

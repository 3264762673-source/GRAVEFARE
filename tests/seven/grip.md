# Two-thumb acceptance

Godot 4.7.2 Compatibility ran both chapters on an Apple M2. The final controls passed 136 checks per chapter in an 844 × 390 English viewport and a 640 × 360 Simplified Chinese viewport. These tests used scripted screen contacts on the live game. The first layout inspection found seven cases of insufficient clearance above the ammo display. Raising the action tray fixed all seven. The legibility suite then passed all 302 checks.

The movement thumb stayed active while the second thumb dragged across fire and quick melee. Crossing a button from empty space never acquired that action. Sliding into the separate cancel circle and returning preserved the previous aim, including after a sideways adjustment. Focus loss, a menu, a mirrored cutout or an equipment change aborted the preview. A valid lift released one Relay and displayed the live recharge ring.

The geometry probe passed 17,700 assertions across 210 layouts. The rendered touch, phone, bearing and action regressions passed 90, 36, 46 and 50 checks respectively. Settings changes survived a local reload. Cancel discarded an unapplied reset. See the [controls and reproduction notes](spanwatch_grip.md).

The local evidence folder is `tmp/seven/bestiary/`. Use `hand_tight/` and `hand_wide/` for the final layout, cutout directions, cancel cue and cooldown. The five-second silent studies `live_tight.mp4` and `live_wide.mp4` each contain 300 rendered frames with the thumb trace enabled. They predate the last spacing adjustment. Desktop playback does not establish native phone performance, touch latency, speaker output or physical haptics.

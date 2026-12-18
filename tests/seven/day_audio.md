# First contact under overlapping incoming hits

Both field chapters use [ImpactSound](../../audio/seven_impact/ImpactSound.tscn).
At `b0582297` the third incoming hit restarted the first positional voice.
The fourth restarted the second. One left hit, one right hit and four frontal
hits within a tick left both sources straight ahead. The same fault affected
the two body voices. A scan in progress also survived disabling extra detail.

## Playback rules

- Armour and life each keep their existing two players. The first confirmed
  loss starts immediately. For the next 75 ms a second direction at least
  60° away can sound once, 6 dB lower. Nearby repeats and unknown follow-ups
  leave that slot free. Later contacts never extend the window. All damage
  still reaches the ledger. The contact counters include merged losses.
- The separate fracture voice can interrupt this pattern on a real break.
  During its 160 ms priority interval the leading plate and body levels are
  capped at −13 and −9 dB, respectively. A concurrent scan drops to −17 dB
  in either event order. The second bearing stays 6 dB below the first.
- The physics clock advances the timers at its unscaled tick interval. With
  60 ticks per second a new onset is admitted at tick five. On a transition
  to quarter speed, dividing the old delta by the new scale spent 66.7 ms
  of protection in one tick. The fixed clock spends 16.7 ms.
- Turning off **Extra impact and scan effects** clears the additional sounds
  immediately. The existing Relay release and bounce cues remain available.
  Muting SFX or Master stops the whole local pool. Restoring volume does
  not replay a muted fracture or an existing low-health warning. No dialogue
  samples, bus routes, damage values or attack schedules change.

## Evidence

The table gives peak readings in dB from the existing **Impacts** bus on
the Godot 4.7.2 host with the real-time Dummy mixer. The script reads the
two meters for 30 physics ticks per case. Each contact in a row occurs in
the same tick. The baseline used Belfry. Belfry and Foundry returned the
same readings after the change.

| Armour hit sequence | Previous left / right | Current left / right |
| --- | --- | --- |
| One left | −14.24 / −21.68 | −14.24 / −21.68 |
| Six left | −12.63 / −20.06 | −14.24 / −21.68 |
| Left, right, four front | −14.92 / −14.92 | −14.62 / −19.10 |
| Right, left, four front | Unmeasured | −19.10 / −14.62 |

Each chapter passed 116 checks at both 30 and 60 FPS, including a transition
to quarter speed. The real-time run passed 25 checks per chapter. The existing
[Relay](relay.gd) regression passed 40 checks in each chapter and the
[foley](foley.gd) fixture passed 43. All nine headless logs were clean.

The isolated measurements cover relative gain and channel preference.
The crowded break tests also check both event orders, actual loss totals,
pool reuse, retained voice gain and recovery. Dialogue intelligibility in
the full mix, mono speaker output and comfort still require listening on
a phone.

## Repeat

Use the prepared project and `GODOT_BIN` from the [project guide](../../README.md).
The fixture enters a real chapter, suspends mission progression, removes
nearby enemies and uses the local damage and Relay pulse paths. Each run
needs a clean log and a `DAY_AUDIO_RESULT` marker with zero failures.
Omit fixed FPS for the meter run so the audio thread can mix in real time.

```bash
for chapter in 1 2; do
  for mode in 30 60 meter; do
    export CHECK_OUT="$PWD/tmp/seven/day_audio/check-$chapter-$mode"
    mkdir -p "$CHECK_OUT/home"
    if [ "$mode" = meter ]; then
      timing=(--max-fps 60)
      measure=on
    else
      timing=(--fixed-fps "$mode")
      measure=off
    fi
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --headless --path . --audio-driver Dummy \
      "${timing[@]}" --quit-after 1800 --script res://tests/seven/day_audio.gd \
      -- chapter="$chapter" meter="$measure"
  done
done
```

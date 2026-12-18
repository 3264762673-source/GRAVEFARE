# GRAVEFARE · Striking a plate

Three small changes keep the existing voice pool.

* Field attacks with three takes now use each take once in a group of three.
  The first draw after a refill still excludes the last sound. Pitch, gain
  and the single end-of-burst snap stay with their original owners.
* In the outer quarter of the 10 m contact range, the directional ring drops
  under the report. An eligible light hit on metal can also claim the existing
  dry latch. It uses the same cooldown and priority it already had beyond 10 m.
  This leaves a space after the attack before the brass sound arrives.
* A blade on armour catches three times before dragging free. The scrape
  takes the old metal voice. Soft impacts and stone keep their own materials.
  The [generator](../../tools/seven/strike_plate.py) prints 17,836 bytes of
  original mono PCM at 32 kHz. Pass --install to update only cut_plate.wav,
  then repeat the project's normal import.

## Reproduce

The [rendered fixture](strike_layers.gd) needs a display and real time.
Run after project setup and import. Use Python with NumPy and SciPy.
The test enters a local chapter, silences speech, music, ambience and enemies
and records stereo after the limiter. Its 15 fixed-distance comparisons
call the game's audio listeners with controlled events. The remaining six
use the real touch controls for a burst, a miss, two surfaces, a six-actor
sweep and one offered finisher. This separates mix coverage from input
and combat coverage.

~~~bash
set -e
python3 -B tests/seven/strike_meter.py --sources
for chapter in 1 2; do
    path="$(mktemp -d "$PWD/tmp/strike.XXXXXX")"
    mkdir "$path/home"
    CHECK_OUT="$path" HOME="$path/home" GREYLINE_EDITION=seven \
      "$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy \
      --disable-vsync --max-fps 60 --script res://tests/seven/strike_layers.gd \
      -- --language=en film_audio=on tier=low chapter="$chapter" \
      > "$path/test.log" 2>&1
    python3 -B tests/seven/strike_meter.py "$path" --report "$path/meter.json"
done
~~~

Require STRIKE_LAYERS_RESULT and STRIKE_METER_RESULT with zero failures
and a clean engine log. The meter's --baseline switch accepts recordings
from before this pass. The companion shift_receipt and shift_returns suites
cover priority, busy voices, blast overlap, dialogue and reduced settings.

## Local evidence · 17 December

At 44.1 kHz, strike-A1/A2 each passed 47 assertions, B1/B2 each passed 51.
The meter passed all 84 captures and six source profiles. The engine reported
medium for B1 and low for the other three runs. This comparison uses Foundry
A2 and B2 at low. A group counts as repeated when it omits one of its takes.

| Measurement | A2 | B2 |
| --- | ---: | ---: |
| Repeated groups in 12 attacks | 4 of 4 | 0 of 4 |
| Burst peak | −9.02 dBTP | −9.02 dBTP |
| 8.5 m latch correlation in mono | 0.239 | 0.686 |
| 9.9 m latch correlation in mono | 0.226 | 0.635 |
| 12 m latch correlation in mono | 0.635 | 0.686 |
| Armour swipe peak | −5.12 dBTP | −5.12 dBTP |
| Swipe to first contact | 9 ticks | 9 ticks |

The two B passes each checked another 6,144 silent choices from the two
eligible attack banks. No adjacent repeat or incomplete group occurred.
The outer latch arrived about 66 ms after onset. No such sound was detected
on a miss, a wall, soft tissue, close impacts, reduced impact detail or mute.

At all three playback pitches and both 44.1 and 48 kHz, the new dry scrape
retained the first 40 ms of 200–550 Hz body within 0.41 dB. It gained
5.21–5.99 dB at 820–2500 Hz over 52–140 ms while lowering peak by over 2 dB.
In B2 the 3.5 m blast, 12 m blast and overlapping pair reached −13.97,
−15.98 and −10.39 dBTP. Their final 200 ms fell below −68 dBFS RMS.
The largest B2 peak was −2.97 dBTP on the six-actor sweep.

All four finishers locked on tick 1, caught on 27 and resolved on 49.
The hit, release and finish shared that last tick. Each master waveform
matched the release 5.6 ms from its recorded mixer block boundary.
These offsets include buffering and cannot measure hardware output latency.
The 220–4500 Hz mono fold is a listening proxy. Physical handset playback
and device-specific input delay still need separate checks.

The separate receipt-B1 logic run passed 110 checks. The returns-B2 run
passed 79 checks and all eight mixer cases, including mute. Ten accepted
heavy attacks produced ten cues. The final 400 ms reached the meter floor.

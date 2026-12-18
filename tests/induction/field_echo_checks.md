# Grey Line audio checks

Use an imported project and the native Godot binary from the project README.
Run from the repository root in a graphical session. The Dummy audio driver
provides the stereo mixer without changing the system output. A headless run
omits the game's local limiters. A fixed simulation rate can advance the world
faster than the audio mixer. Neither is appropriate for these measurements.

The Python analysis uses NumPy, SciPy and pyloudnorm. The game has no dependency
on these packages. The source generator in `tools/field/greyline_sfx.py`
synthesizes the eleven new mono takes at 32 kHz. Rebuilding them is unnecessary
for testing.

```sh
run_field_audio_check() {
    name="$1"
    script="$2"
    marker="$3"
    fps="$4"
    shift 4
    dir="$PWD/tmp/answer/echoes/$name"
    mkdir -p "$dir/home" || return 1
    CHECK_OUT="$dir" HOME="$dir/home" "$GODOT_BIN" --path . --audio-driver Dummy \
        --resolution 844x390 --disable-vsync --max-fps "$fps" \
        --script "res://tests/induction/$script.gd" -- --language=zh \
        seed=5402 --v2-seed=54 shots=off "$@" >"$dir/run.log" 2>&1 || return 1
    if grep -E 'ERROR:|SCRIPT ERROR:|CHECK FAILED:' "$dir/run.log"; then return 1; fi
    grep -E "^$marker checks=[0-9]+ failures=0" "$dir/run.log"
}

run_field_audio_check touch field_echoes FIELD_ECHOES_RESULT 60 || exit 1
for order in high_low low_high; do
    run_field_audio_check "restore_$order" field_echo_route FIELD_ECHO_ROUTE_RESULT 60 \
        order="$order" || exit 1
    run_field_audio_check "skip_$order" field_echo_route FIELD_ECHO_ROUTE_RESULT 60 \
        order="$order" film_audio=on early=on || exit 1
    run_field_audio_check "mix_$order" field_echo_mix FIELD_ECHO_MIX_RESULT 30 \
        order="$order" film_audio=on cuts=watch guide=on || exit 1
    python3 tools/field/greyline_sfx_mix.py "tmp/answer/echoes/mix_$order" --audition || exit 1
done
```

## What to listen for

* The touch fixture presses the visible fire button for a real finisher. It checks
  that armour and the return to input produce separate cues. It injects synthetic
  hits only for the cooldown and rejection cases. It also decodes the fifteen
  one-shots, then measures stereo response at ±45° around the game camera.
* The recovery fixture teleports an invulnerable player to the valves, leaves the
  interaction radius, interrupts the orientation indicator, and exercises two
  deaths through the checkpoint menu. Each full turn sequence has six catches.
  The high valve is brighter. A high-first route vents the steam strip. A
  low-first route lifts and seats the deck. Coolant reaches the core once. Gate
  and deck latches follow physical arrival. An interrupted film must leave no
  delayed latch. With `early=on film_audio=on` the test samples the Voice bus
  before and after each skip.
* The mix pilot follows the objective through normal movement, combat, both
  valves and the exit. It never teleports. Each run leaves roughly 90 MB of
  stereo float captures under its own folder. The event log and meter summary
  are `result.json` and `mix.json`. The optional `game_*.wav` and
  `take_*.wav` files fold the captured master to mono at 16 kHz with no gain
  correction. Listen for distinct short contacts, a receding air trail,
  intelligible speech and a much quieter machine under each route exchange.

## Meter interpretation

Peak estimates use fourfold oversampling. The full route must leave at least
1 dB of true-peak headroom on SFX, Voice and Master. The voice comparison uses
200 ms windows every 50 ms, in the 220–4500 Hz band with speech above −32 dBFS.
It checks each full scene and its first two seconds. More than 6% of active windows
with effects louder than speech fails the check. The post-film test measures the
Voice bus from 120 to 450 ms after release, with a −60 dBFS limit. The noise floor
of the report is −160 dBFS. These are local regression checks. A mono fold cannot
verify an actual phone speaker or a browser audio backend.

## Local reference run

The 844 × 390 rendered fixture on Godot 4.7.2 captured both orders at 44.1 kHz,
with the three measured faders at 0 dB. Each stem had the same frame count.
Numbers can vary with combat timing.

| Measure | High first | Low first |
| --- | ---: | ---: |
| Master peak, estimated dBTP | −2.22 | −2.31 |
| SFX peak, estimated dBTP | −2.25 | −2.74 |
| Voice peak, estimated dBTP | −2.47 | −2.47 |
| Peak simultaneous field accents | 2 | 3 |
| Execution releases / completed executions | 3 / 3 | 5 / 5 |
| SFX louder than speech in the route scene | 0 / 94 | 0 / 103 |
| SFX louder than speech during cooling | 0 / 130 | 0 / 130 |
| SFX louder than speech during ending | 4 / 223 | 3 / 224 |
| Audible Voice tails after early skip | 0 / 4 | 0 / 4 |

The old low-first lift dominated the first two seconds of dialogue in 25 of 37
speech windows. Its SFX stem measured −9.60 LUFS. With the chapter's
`EventSound` override and the new local response the same segment measured
−20.91 LUFS, with zero louder windows. Speech stayed at −15.52 LUFS. The
measured channel separation at ±45° was 3.51 dB for the jet and 3.65 dB for
the valve. Both were silent at 14.1 m.

# GRAVEFARE · The knock at the window

The mother used to tap twice and let a third tap ring. Seven hears it inside a
brass cylinder. A chapter later, the child asks him to answer. This time the
same rhythm rings through glass. Each code occupies a gap between the actors'
actual English takes. The player can turn the music all the way down and still
hear both answers through the effects channel.

## Performed cue sheet

The [score](../../tools/seven/mail_score.py) uses the original Grey Line pit.
The child's A–F–D descends from the station piano to a breathy flue. D and E
flat rub together in the train's double strikes. After the passenger count,
the window warms, the brass player breathes in and F becomes F sharp.

The times below are seconds on the whole exchange. For character animation,
call `FieldScore.contact_times(key)` once when entering a line. This returns
the line's markers in **local seconds**. Sampling a pose never triggers audio.
[FieldScore.tscn](../../audio/field_score/FieldScore.tscn) owns their editable
times and mono files. The beat sheet owns each line's duration.

| Order | Music | Length | Contact in the scene |
| --- | --- | ---: | --- |
| 30 | Dead Letters | 16.8 | Rear coupling 2.69, lift envelope 7.62 |
| 31 | Points Locked | 7.1 | Pawl 2.71 |
| 32 | Blue Roof | 7.0 | Turn paper 2.18 |
| 33 | River Lift | 8.1 | Freight brake 6.49 |
| 40 | Night Shift | 13.0 | Stylus along the groove 7.77 |
| 41 | Undelivered | 8.0 | Drawer stop 3.58 |
| 42 | Mother | 12.0 | Pin 0.38, glove 2.13, brass 2.66 / 2.90 / 3.20, buckle 7.12 |
| 43 | Player | 8.8 | Cinch the strap 3.18 |
| 50 | Windows | 13.0 | Touch pane 3.25, breastplate 7.60 |
| 51 | East Tower | 7.9 | Escapement 2.87, sash 7.14 |
| 52 | Ladder | 12.1 | Grab the rail 11.27 |
| 53 | Present | 18.4 | Glass 7.22 / 7.46 / 7.76, lamp 10.20 |

In `code`, the last three local times are 2.66 / 2.90 / 3.20. In `answerme`
they are 2.62 / 2.86 / 3.16. The first tap triggers one continuous phrase.
The two null entries in the scene are animation markers within that phrase.
If editing this rhythm, change both lists of local times and the three sample
offsets in the generator together. The older train cue includes an unrelated
pair of taps. Both lines have an empty rail cue to avoid a second performance.

## Playback and materials

One streaming stereo Vorbis voice runs on Music at −8 dB. One streaming dry
voice runs on SFX at −10.5 dB. The music
follows the existing film clock and game score trim. The effects track watches
that clock advance across the first marker. Inside the phrase the second and
third taps begin at sample 7680 and 17280 at 32 kHz. A skipped interval cannot
play a missed knock. Rotation and the history sheet pause the whole phrase. Playing a line
from history uses the existing memory voice, leaving the contact cursor still.
Starting the same shot over retires the previous ring and starts a fresh pass.

The 12 scores cover 132.2 seconds. Before this pass, the temporary assignments
at 30, 33, 42 and 51 left 1.70, 1.20, 0.80 and 0.60 seconds without a score.
Eight other cuts stopped inherited music before its cadence. The replacement
tracks are composed to the duration of each particular exchange.

The [generator](../../tools/seven/mail_score.py) synthesizes the instruments,
rain on metal, paper, ratchets, shell and window modes. It uses the existing
English takes as a timing and ducking reference. No recorded speech is printed
into the music. Each dry sample has its own stable seed. No external recordings
or libraries of sampled instruments are included.

## Reproduction

After the project's normal preparation and import, run with NumPy, SciPy,
pyloudnorm and FFmpeg with libvorbis. The existing encoder can use
imageio-ffmpeg. The optional artist command `python3 -B tools/seven/mail_score.py`
prints a preview under `tmp/`. Add `--install` only to replace the 29 generated
files in `audio/field_score/mail/`, then repeat the project import.

Run from the project root on a desktop with a working display. The two tests
use separate local game profiles and the project's Dummy audio device. They
use the test admission policy and never contact a commerce service.
The full take uses about 200 MB of temporary space at 44.1 kHz.

~~~bash
set -e
python3 -B tests/seven/mail_audio.py --sources --controls --repeat
for mode in off on; do
    path="$(mktemp -d "$PWD/tmp/mail-mix.XXXXXX")"
    mkdir "$path/home"
    CHECK_OUT="$path" HOME="$path/home" GREYLINE_EDITION=seven \
      "$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy \
      --disable-vsync --max-fps 60 --script res://tests/seven/mail_mix.gd \
      -- --language=en film_audio=on mix="$mode"
    if test "$mode" = on; then
        python3 -B tests/seven/mail_audio.py "$path" --report "$path/meter.json"
    fi
done
~~~

Require the `MAIL_MIX_RESULT` marker with zero failures and inspect the engine
log. The short test visits all twelve streams and interrupts both knock
performances. It checks playback identity across history, second and third
markers, same-shot replay and immediate cancellation on manual advance.
The long test directly plays each exchange on its own live map
and hands off in the last 80 ms. It checks all 23 played contacts, 32 started
voice takes, score durations and all four buses for dropped frames.
This is a dialogue suite. Route and checkpoint tests cover traversal separately.

The [meter](mail_audio.py) compares 32 real files against Voice and Master,
each of the 23 contacts against SFX, the six taps against Master, and two
half-second score samples per exchange against Music. Search windows are
anchored to the observed film clock and captured audio frames. It measures
each tap independently on SFX and Master, with a 1 ms interval tolerance.
The meter never stretches the clips. Mixer taps precede their faders, so it applies
the recorded gains once when comparing loudness. Speaker playback, browser
latency and actual phone output require device tests.

## 17 December · Local verification

The initial 33 generated files occupied 2,031,280 bytes before engine import.
Reprinting them in a fresh directory reproduced all 33 byte for byte here.
The 12 decoded stereo scores measured −18.55 to −18.52 LUFS. The simulated
220–4500 Hz mono check measured a minimum 12.43 dB RMS advantage for active
English lines over music and new hand sounds. Ten meter controls included
muted, anti-phase, very quiet and clipped inputs.

The desktop host ran Godot 4.7.2 Compatibility on an Apple M2. The rendered
quick pass `mail-mixA` passed 96 assertions. Both full 44.1 kHz Dummy passes
`mail-longA` and `mail-longB` passed 173 engine assertions each. A subsequent
offline check found two sharp wheel attacks in A. Filtering only 193 ms at
the near axle in each affected cue preserved the body of the note.

| Measurement | Dead Letters A → B | River Lift A → B |
| --- | ---: | ---: |
| Largest adjacent Music sample change before fader | 0.05351 → 0.03344 | 0.06069 → 0.03943 |
| 80–500 Hz change in first 250 ms of the axle | −0.03 dB | −0.05 dB |
| 3–9.6 kHz change in the same window | −6.11 dB | −5.02 dB |

The sample change limit of 0.05 is a regression check for this soundtrack.
The B maximum across all 12 scores was 0.04498. For the axle comparison,
the matching Music tap was located by waveform, folded to mono and measured
with third-order Butterworth filters in the two indicated bands.

B passed all 117 waveform matches. Voice correlation was at least 0.9799,
with 32 separate head and 32 tail matches at or above 0.9547. The weakest of
the 38 Master matches was 0.8878. Peak was −2.47 dBTP and the smallest lead
of Voice over Music across an exchange was 12.84 LU. Music retained at least
93% of its stereo RMS in the mono fold.

The measured short raps reached 95% of their energy within 55 ms in the
monitoring band. The third tap lasted 184 ms in brass and 208 ms in glass
by the same measure. All six requests were within 13 ms of their authored
clock positions in B. The Dummy device delivered the knocks in mixer blocks.
Brass gaps were 186 and 372 ms, glass gaps were 209 and 279 ms, against
authored gaps of 240 and 300 ms. The largest observed difference between
music playback position and film time was 179.32 ms.

## One continuous code

C replaces the six individually triggered samples with two short tracks on
the same SFX player. The PCM at each tap is identical to the original sample.
The 29 files occupy 2,052,352 bytes before import. Rebuilding all 29 generated
identical bytes. Four more meter controls detect an intentionally late middle
tap through 44.1 kHz resampling and accept both correct rhythms.

The rendered interruption run mail-mixC passed 108 checks. The full run
mail-longC passed 173 checks and all 117 waveform comparisons. Both logs
were clean. At 44.1 kHz the Master recordings measured as follows.

| Material and take | First to second | Second to third |
| --- | ---: | ---: |
| Brass B, individual taps | 185.76 ms | 371.52 ms |
| Brass C, one phrase | 240.00 ms | 300.00 ms |
| Glass B, individual taps | 208.98 ms | 278.64 ms |
| Glass C, one phrase | 240.00 ms | 300.00 ms |

On SFX the maximum interval difference from the target was 0.01 ms in C.
The six animation markers crossed their local line targets 6.30–14.91 ms
late. The first, second and third tap in each phrase appeared 5.59, 59.83
and 81.19 ms after the last captured mixer block at their respective
markers. The picture and Dummy device advance in different increments.
The phrase preserves the recorded rhythm, while the actor still follows the
line clock. A phone or browser needs a separate end-to-end timing check.

C peaked at −2.49 dBTP. The smallest Voice lead over Music was 13.06 LU.
Voice correlation reached at least 0.9807 on the 32 lines and at least
0.9578 on their 64 separate head and tail matches. The weakest Master
correlation was 0.8798. The largest adjacent Music sample change was 0.0479
before the fader. The largest music cursor discrepancy was 184.54 ms.

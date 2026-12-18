# Spanwatch · the last light

## Who keeps the bridge

A hundred years of subsidence left Greyport with two rail beds at different heights. Rolling bridges span the gap for one departure at a time. When floodwater broke the first crossing, the railway counted its passengers and forgot the crew still working the span. Their families left a lamp on the empty platform every night. On the sixth morning one keeper came back, carrying the other five names on a punched ticket.

Today the Spanwatch is a company of armourers, lock tenders and rescue crews. Each suit carries a bridge lamp. A keeper leaves it lit until the driver has counted everyone, including the people who stayed behind. Seven still signs the passenger count from outside the train.

**One light stays on till we're all home.**

## The two departures

1. **Belfry.** The last driver reports 47 people. The keeper crosses an exposed gallery and sounds the evacuation bell. A child has put her schoolbag on the window seat. When the driver confirms that all 47 are safe, the child corrects her. There are 48. The keeper answers with the company's pledge.
2. **Foundry.** The lights on the stairs have gone out. Seven answers the radio from the pressure walk. Closing the upper valve stops the steam below, while closing the lower valve lifts the deck. Both routes converge at the centre door. The child moves her bag. The driver counts 48, and Seven finally lets the lamp go dark.

The second act opens with a different camera position from the final carriage. A view of the keeper already in the train would give away the last decision. The blue lens marks the keeper's attention. The amber lamp marks a promise.

## The mark

The small, high deck occupies the left of the breastplate. The long, low deck reaches in from the other side. Each end has the same diagonal shear. An off-centre light occupies the negative space between them. The painted shape on the menu and journal uses the same 40 by 18 drawing as the raised chest fittings. The ring advances on rendered frames and closes around this mark.

| Material | Swatch | Wear |
| --- | --- | --- |
| Deep green glazed steel | `#174649` | Fine scuffs on the proud surfaces |
| Smoke-violet manganese steel | `#494050` | Dull at the edges of the pressure seal |
| Vitreous line paint | `#E4D9BF` | Chipped bridge piers with dark fasteners |
| Apricot signal glass | `#FFB465` | Two moving shutters, one recessed light |

## Voice direction

The source clip was used for audio analysis alone. The whole mixed track measured about −16.8 LUFS after a mono downmix. Voiced regions alternate between lower and higher registers. Some phrases leave 0.2 to 0.45 seconds between peaks. These are measurements of a finished mix and cannot isolate a speaker. Keep the actors distinct and allow air between calls. Use a close hard shell for Seven, a narrow station receiver for the driver and a brighter dry path once the child and Seven share the carriage.

The release has one English performance with 32 recorded cues made using
the local [Kokoro voice library](https://huggingface.co/hexgrad/Kokoro-82M/blob/main/VOICES.md).
The two playable valve orders each use 30 cues. Choosing Chinese text changes
the subtitles while retaining the same English recordings and effects.
The reference clip, voice embeddings, vocabulary and inference runtime stay
outside the game.

Rebuild the English masters into a temporary directory and inspect their peak,
length and hash manifest before replacing any shipped files.

```sh
python3 tools/field/seven_voices.py "$MODEL" "$ENGLISH" tmp/seven/en
"$GODOT_BIN" --headless --path . --script res://tests/seven/voices.gd
```

Use the model directory described in `tools/field/train_dialogue.py`, the 24 kHz
quantized ONNX model and the voice embeddings listed in `tools/field/seven_voices.py`.
The phonetic script is `tools/field/seven_english.json`. The offline bake uses
NumPy, SciPy, pyloudnorm and onnxruntime. The voice test exercises delayed
language changes and the manual advance hold for each line. A passing run
requires a result marker and no script errors.

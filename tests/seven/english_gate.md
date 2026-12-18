# Grey Line English check

Start in the project root with an already imported client and the project's Godot editor binary in `GODOT_BIN`. This check opens a rendered window and sends synthetic touch events. Keep the window in the foreground. Each launch uses an isolated HOME and writes PNGs, a text inventory and a log under `tmp/seven/english_gate/`.

```bash
check_grey_line_english() (
    set -eu
    export CHECK_OUT="$PWD/tmp/seven/english_gate/$1"
    export HOME="$CHECK_OUT/home"
    shift
    mkdir -p "$HOME"
    "$GODOT_BIN" --path "$PWD" --resolution 844x390 --disable-vsync \
        --fixed-fps 60 --audio-driver Dummy \
        --script res://tests/seven/english_gate.gd -- "$@" \
        >"$CHECK_OUT/run.log" 2>&1
    grep -E '^SEVEN_ENGLISH_RESULT checks=[1-9][0-9]* failures=0$' "$CHECK_OUT/run.log"
    if grep -E 'SCRIPT ERROR|ERROR:|i18n:' "$CHECK_OUT/run.log"
    then
        exit 1
    fi
)
check_grey_line_english en --language=en
check_grey_line_english default

```

Both launches expect English. The script never sets the locale. Test Mandarin with the dialogue fixture and the Chinese launch argument. Compare `result.json` against the named screenshots. The log must contain the result marker even if Godot exited successfully.

The check starts the configured main scene. Each chapter starts from its own menu button. It covers mission selection, opening and review, manual mode, portrait warning, objective and touch prompts, first pause before opening the journal, three settings scroll positions, all spoken lines, chapter review pages, lesson cards and victory and defeat panels. It checks displayed control text, custom button labels and graphics quality choices. English anchors guard against blank screens. The text checks reject non-ASCII letters, missing substitution markers, replacement glyphs and exposed story keys.

To cover both foundry routes in one run, the check stages the real chapter's order scenes and seeks inside each line. The game clock and objective state remain at the entry encounter. It emits completion with a known score and opens the defeat panel with the same score. This verifies the presentation paths. Full playthroughs, browser and mobile hardware testing and listening to the recorded voices remain separate checks.

Once the recording script is final, compare all rendered subtitles against its English lines. This checks the wording supplied to the synthesizer. It allows typographical apostrophes and line wrapping.

```bash
python3 tests/seven/english_lines.py tools/field/seven_english.json \
    tmp/seven/english_gate/{en,default}
```

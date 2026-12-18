# A touch interruption at a checkpoint

[The driver](day_crossing.gd) reuses the Foundry checkpoint journey. It
stages two deaths per run. The first interrupts aiming during a reload.
The second interrupts a held relay. Both also include movement and a
queued change of equipment. The driver injects fatal damage and skips
cinematics. It records the actual delay before the result screen, pushes
a touch through the checkpoint button and reuses the old finger IDs.

Use a fresh directory for each case after preparing and importing the
project. Run from its root with `GODOT_BIN` set as in the project README.

```bash
set -eu
mkdir -p tmp/seven/day24
run_crossing() {
    local chapter="$1" tier="$2" rate="$3"
    shift 3
    local folder
    folder="$(mktemp -d "$PWD/tmp/seven/day24/cross.XXXXXX")"
    local profile="$folder/home/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE"
    mkdir -p "$profile"
    printf '[meta]\nversion=1\n\n[graphics]\nquality="%s"\n' "$tier" > "$profile/brainrot_settings.cfg"
    HOME="$folder/home" CHECK_OUT="$folder" "$GODOT_BIN" --path . \
        --windowed --resolution 844x390 --disable-vsync --audio-driver Dummy \
        --fixed-fps "$rate" --quit-after 8400 --script res://tests/seven/day_crossing.gd -- \
        --language=en --v2-seed=54 chapter="$chapter" tier="$tier" "$@" > "$folder/run.log" 2>&1
    grep -E '^DAY_CROSSING_RESULT checks=[1-9][0-9]* failures=0$' "$folder/run.log"
    ! grep -E 'ERROR:|WARNING:|leak|CHECK FAILED' "$folder/run.log" || return 1
}
run_crossing 1 low 30 images
run_crossing 2 medium 60 order=high_low images
run_crossing 2 low 15 order=low_high images
run_crossing 1 low 60 detect images
run_crossing 2 low 30 order=high_low detect images
run_crossing 1 medium 60 rotate
run_crossing 2 low 30 order=low_high rotate
```

`detect` discovers touch from the first contact. `rotate` swaps the viewport
dimensions and restores them during the delay. Each station's `down`
frame has no gameplay controls and its `back` frame is the first restored
view. The first fresh request must turn, move and expend exactly one
round. A direct resume is diagnostic recovery only and fails the test.
Image readbacks and a fixed time step invalidate frame-time profiling.

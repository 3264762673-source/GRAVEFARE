#!/usr/bin/env bash
# From the prepared checkout. Keep one visible renderer and a fresh profile.
set -eu
: "${GODOT_BIN:?set GODOT_BIN}"
tier="$1"
cuts="$2"
order="$3"
case "$tier" in
    low) cap=30 ;;
    medium) cap=60 ;;
    *) exit 2 ;;
esac
case "$cuts" in skip|watch) ;; *) exit 2 ;; esac
case "$order" in low_high|high_low) ;; *) exit 2 ;; esac
pilot=tests/induction/field_budget_ride.gd
extra=(tools/field/seven_english.json)
case "${4:-clean}" in
    clean) ;;
    record)
        test "$cuts" = watch
        pilot=tests/seven/day_dialogue.gd
        extra+=("$pilot" audio/rail_english/*.wav)
        ;;
    *) exit 2 ;;
esac
base="$PWD/tmp/answer/budget"
mkdir -p "$base"
lock="$base/day_routes.lock"
mkdir "$lock" || { echo "Check the previous route before starting another" >&2; exit 1; }
trap 'rmdir "$lock"' EXIT
output="$(mktemp -d "$base/fieldRoute.$tier.$cuts.$order.XXXXXX")"
mkdir "$output/home"
echo "$output"
git status --short >"$output/state"
git rev-parse HEAD >"$output/head"
shasum -a 256 game/induction/{FieldBelfry.tscn,orders.gd,last_train_story.gd} \
    game/induction/last_train/{LastTrain.tscn,Coach.res,Signal.res,station.gdshader,last_train.gd,flood.tres,escape.tres} \
    game/seven/director/{RailDrama.tscn,rail_drama.gd} \
    effects/seven_grade/{Grade.tscn,grade.gd} effects/seven_contact/{Shadow.tscn,shadow.gd,enamel.gdshader} \
    game/greyline/hall/{Latch.res,PressureHall.tscn,cast.gdshader} \
    game/greyline/foundry/FieldFoundry.tscn game/induction/gallery/Pressed*.tres \
    tests/induction/{field_through,field_budget_ride,field_foundry_run,field_run,film_audio}.gd \
    assets/models/BelfryHoist/*.obj assets/models/FieldRelics/*.obj \
    game/induction/relics/{Votive.tscn,enamel.gdshader} \
    "${extra[@]}" >"$output/inputs"
date >"$output/times"
opts=(--path . --windowed --position 50,60 --resolution 844x390 --disable-vsync
    --max-fps "$cap" --audio-driver Dummy --script "res://$pilot" --
    --language=en --v2-seed=54 width=844 height=390 tier="$tier"
    seed=5402 cuts="$cuts" order="$order" shots=off film_audio=on)
printf "%s " "${opts[@]}" >"$output/options"
HOME="$output/home" CHECK_OUT="$output" "$GODOT_BIN" "${opts[@]}" >"$output/log" 2>&1 || {
    tail -12 "$output/log" >&2
    exit 1
}
date >>"$output/times"
python3 -B tests/seven/day_routes.py "$output"

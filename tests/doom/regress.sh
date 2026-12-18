#!/bin/zsh
# Sequential full regression for BRAINROT.EXE (main checkout).
# Usage: zsh tests/doom/regress.sh [LABEL] [ONLY=a,b,c]
# Keeps screenshots/results in tmp/regress_results (scratch, not versioned).
# Prints only failures and a summary; full JSON goes to tmp/main_checks/results/.
set -u
PROJ=/Users/kl/Documents/类似doom
CLI=/Users/kl/Desktop/GameStudio.app/Contents/Resources/engine/engine-cli
LABEL=${1:-MAIN-REGRESS}
OUT=$PROJ/tmp/regress_results
mkdir -p "$OUT"
HEADLESS=(m0_flow m0_weapons m0_combat m0_feedback m0_death m1_level_flow m1_level_powerbox m1_level_pause m1_level_hud m1_level_touch m1_level_hints m1_weapons m1_reload m1_calibration_fx m1_enemies m1_enemies_colossus m1_enemies_level m1_hud_v2 m1_hud_guidance m1_ui_polish m1_ui_motion m1_circle_controls m1_mobile_layout m1_integration m1_integration_presentation m1_feel m1_feel02 m2_chapter_integration m2_menu_layout m2_c34_palettes m2_c3_variant m2_c3_flow m2_c3_combat m2_c4_flow m2_c4_combat m3_tutorial m3_tutorial01_flow m3_tutorial02_recovery m3_ending m4_occult m4_rifts m5_arsenal m5_balance m5_soak m6_closets)
RENDER=(m0_look m0_hit_shot m1_hit_frames m1_fxt03_explosion m1_fxt04_hits m1_weapons_look m1_reload_look m1_calibration_fx_look m1_enemies_look m1_level_look m1_hud_v2_look m1_hud_guidance_look m1_ui_polish_look m1_ui_motion_look m1_circle_controls_look m1_mobile_layout_look m1_integration_look m1_feel_look m1_feel02_look m2_c3_look m2_c4_look m3_final_look m3_tutorial01_look m4_ui24_content m4_ui24_menu_layers m4_campaign_inputs m4_exit_entry m4_d26_actions m4_occult_look m4_rifts_look m5_arsenal_look m5_arsenal_play m5_input_fuzz m5_hud_layouts m5_arsenal_random)
pass=0; fail=0
failed=()
for t in ${HEADLESS[@]} ${RENDER[@]}; do
  if [[ -n "${ONLY:-}" && ",${ONLY}," != *",$t,"* ]]; then continue; fi
  extra=""
  timeout=180
  if (( ${RENDER[(Ie)$t]} )); then extra=""; else extra="--headless"; fi
  if [[ $t == m4_campaign_inputs || $t == m5_arsenal_play || $t == m5_arsenal_random ]]; then timeout=600; fi
  mode=render; [[ -n "$extra" ]] && mode=headless
  $CLI check run --project $PROJ --script $PROJ/tests/doom/$t.gd --label $LABEL --timeout $timeout $extra > "$OUT/$t.json" 2>&1
  rc=$?
  if [[ $rc -ne 0 || $(python3 -c "import json;print(json.load(open('$OUT/$t.json')).get('status','error'))" 2>/dev/null) != "passed" ]]; then
    echo "FAIL $t ($mode, rc=$rc)"
    python3 - "$OUT/$t.json" <<'PY'
import json,sys
try:
    d=json.load(open(sys.argv[1]))
    print('  status:', d.get('status'))
    for e in (d.get('errors') or [])[:4]: print('  err:', str(e)[:300])
    print('  failures:', str((d.get('result') or {}).get('data',{}).get('failures'))[:400])
    print('  log:', d.get('log'))
except Exception as ex:
    print(open(sys.argv[1]).read()[:500])
PY
    fail=$((fail+1)); failed+=($t)
  else
    passes=$(python3 -c "import json;d=json.load(open('$OUT/$t.json'));print((d.get('result') or {}).get('data',{}).get('passes','?'))" 2>/dev/null)
    echo "ok   $t ($mode, $passes checks)"
    pass=$((pass+1))
  fi
done
echo "REGRESS passed=$pass failed=$fail ${failed[*]}"
[[ $fail -eq 0 ]]

# CG-APPROACH • Mercer Works

Two local scripted QA routes on creator snapshot `1ab867f8` use the English menu, actual player controls, weapon, HUD and 63° first-person camera. [High quality observation](../../../tests/seven/cg_free_route.gd) landed in `c7312f80`. [First-wheel routes](../../../tests/seven/cg_approach.gd) followed in `916882f1`. Neither changes the game, the default graphics setting or any SDK code. The checks use a fresh disposable account-free profile per process. No access query, payment result, save injection, checkpoint restore or enemy placement is involved.

## Reproduce

From a private checkout with the same creator inputs, run the following with Studio engine-cli 0.1.38 and Godot 4.7.2.stable.editor_host.custom_build.

```sh
bash tools/install_webrtc_native.sh
engine-cli check import --project "$PWD"
engine-cli code check --project "$PWD" --file tests/seven/cg_free_route.gd --file tests/seven/cg_approach.gd --write --json
engine-cli check scripts --project "$PWD" --timeout 600
engine-cli check run --project "$PWD" --script "$PWD/tests/seven/cg_approach.gd" \
  --label cg-approach-v001 --resolution 640x360 --fps 30 --timeout 480 -- \
  --language=en --v2-seed=54 station_seed=5401 seed=5402 route=direct exit=listen post=bridge quality=high order=high_low shots=on
```

Repeat with `order=low_high`. Logic checks add `--headless` before the separator and omit `shots=on`. For the original route regression, select `cg_free_route.gd` and remove `order` and `shots`. Test both `route=through` and `route=direct`. Remove `quality=high` to preserve Auto. The lead's movie run uses the [isolated take recipe](../CG-PILOT/result.md) with a fresh private output, this approach script, `film_audio=on`, the explicit order, direct entry and High. Leave screenshots off for movie acquisition.

The fixture refuses an existing player file or non-private output. If a check fails, keep its run ID, fix the cause and run again from a new profile. Never resume past the second wheel. No branch calls the inherited journey, entitlements or recovery fixture. The input filter permits only the first interaction. The stop requires an actual interaction target, its visible game prompt, the unstarted second machine, a hot core and a closed door. The attempt is bounded at 7,200 physics ticks after the fork.

## Check records

The [receipts](receipts.json) include iteration IDs and file hashes. Cold import `20261223-170926-import-8a9d` took 43.43 s and incremental import `20261223-172026-import-87d9` took 6.25 s. Script checks `20261223-171224-scripts-17da` and `20261223-172037-scripts-6bd4` compiled 1,842 then 1,843 scripts, with zero failed, zero stale or failed imports and no project drift. The two-file static check finished formatting and lint. Its API stage remains incomplete because the bundled WebRTC extension has no class documentation. All 33 F01–F06 SHA-256 source checks matched the creator tables, including 12 repository files, 6 creator revisions, 10 previous references, 1 bound WAV and 4 candidate WAVs.

All runs in the table returned `passed`, `ok=true`, their own marker, zero failures, zero engine errors and zero exit diagnostics. Free runs print `CG_FREE_ROUTE_RESULT` and approach runs `CG_APPROACH_RESULT`. The wall time is the checker duration. Headless checks record zero live draws and `native=false`.

| Script and variant | Run ID | Checks | Wall s | Live draws |
| --- | --- | ---: | ---: | --- |
| Free direct High, stage 1 | 20261223-171223-cg-approach-v001-4e26 | 30 | 10.32 | Headless |
| Free through High, stage 1 | 20261223-171223-cg-approach-v001-a0c9 | 74 | 16.50 | Headless |
| Free direct Auto | 20261223-172100-cg-approach-v001-5c11 | 29 | 8.71 | Headless |
| Free through High | 20261223-172300-cg-approach-v001-33af | 74 | 27.52 | Headless |
| Free direct High | 20261223-172333-cg-approach-v001-c6d5 | 30 | 15.60 | Headless |
| Approach high first | 20261223-171942-cg-approach-v001-78f6 | 47 | 12.03 | Headless |
| Approach low first | 20261223-172002-cg-approach-v001-259e | 47 | 10.68 | Headless |
| [Approach high first](high_low/result.json) | 20261223-172105-cg-approach-v001-677b | 60 | 28.95 | [219, 1357) |
| [Approach low first](low_high/result.json) | 20261223-172138-cg-approach-v001-e3c3 | 60 | 30.46 | [219, 1403) |

The rendered checks used Apple M2, OpenGL 4.1 Metal 90.5 Compatibility, 640 × 360, fixed 30 fps, 60 Hz physics. High was selected via the game's normal setting before clicking. The two live ranges measured 1,138 and 1,184 post-draw samples. Each logged a single initial High tier and a minimum and maximum scale of 1.0. These are diagnostic frames. The earlier 2,560 × 1,440 Auto take dropped to 0.75 by draw 555 and must stay classified as downscaled. Check each full-size recording against its own ranges, scale, decoded frames and sound.

## Continuity and limitations

Draws are zero-based with exclusive out points. `events` maps labels to `timeline` array indices. An observation outside post-draw stores the most recently completed draw. For a physical hit, `elite_contacts[].draw_before + 1` identifies the next rendered image. `image_draws` contains the actual PNG frame numbers. `foundry` records the fork before either interaction. `approach` records the final observed state. Both direct runs show F01 [219, 328), F02 [328, 419) and F03 [419, 555). The paths diverge after draw 565.

- **F04H → F05L.** [High wheel at 93%](high_low/F04H_last_notch.png) on 919. [Ray's vent caption](high_low/F04H_vent.png) runs [929, 1025), exactly 96 draws. The high pipe became visible and the steam link enabled. The player glanced [over the rail](high_low/F04H_floor.png) on 968. The jet layer switched off about 1.48 game seconds after closure, with the [lower floor clear](high_low/F04H_exit.png). The player descended through the entrance and crossed the lower pass. [First hit](high_low/F05L_hit.png) on 1247, then [the actual creature in the doorway](high_low/F05L_burst.png) on 1270. Nine bolter contacts and one chainsword contact reached this elite. It survived. The last contact was observable on 1344. The [low-wheel prompt](high_low/F05L_in_reach.png) was visible on 1356 at 2.405 m, with the deck closed, no lower-wheel progress, 26 total kills and 35 damage taken.
- **F04L → F05H.** A prior attempt moved behind the pump plinth. The operator now uses walking input to regain the front before the [93% view](low_high/F04L_last_notch.png) on 934. [Ray's above caption](low_high/F04L_above.png) runs [944, 1043), exactly 99 draws. A nearby attacker reaches the frame as the low pipe activates. The [side door](low_high/F04L_exit.png) leads to the [aligned deck](low_high/F04L_deck_ready.png) on 1035 with floor steam still on. The player climbed through the deck zone. [First hit](low_high/F05H_hit.png) on 1212, [follow-up burst](low_high/F05H_burst.png) on 1289. Fourteen bolter contacts and one chainsword contact reached this elite. Its defeat was observable on 1340. The [upper-wheel prompt](low_high/F05H_in_reach.png) was visible on 1402 at 2.329 m, with zero upper-wheel progress, 32 total kills and 80 damage taken.
- Both runs retain the right-side weapon, their original reticle and four visible arms, native hostile behavior, one actual checkpoint and the real wheels. No shot requires a kill. The F05 96-frame windows are editing suggestions. The guard's exact footfall, specified half-step and blade scrape, direct hand contact, latch dust, uninterrupted sight of every jet and simultaneous wheel-plus-floor composition are unverified. The first-person camera stays under live control. No hand animation, extra effects, prompts or radio lines were inserted.
- F01, F02, F04H and F04L had English captions with no dialogue stream. F03 used `two.wav`. None of the four calls in either take was interrupted. The two Ray captions registered −31.21 dB on the shared Voice bus despite no assigned dialogue. The existing [story table](../../../game/induction/last_train_story.gd) leaves both candidate clips unbound. Audio here used the 44.1 kHz Dummy driver. No waveform, separate stems or final mix is approved by this check.
- The safety stop precedes F06L or F06H. It verifies neither a dual-wheel event nor any platform response. The full-size capture, acceptance, mastering and platform work remain with the lead.

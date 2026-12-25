# JOURNEY • Continuous campaign

Two uninterrupted menu-to-victory runs passed. Both kept the same controller through five chapters, an optional victory screening, a return to the station and a playable Chapter 1 restart. They used different valve orders, yard timing, archive routes and boarding approaches. Both threw S1 before S2.

## Tested source

Main `6ef304a9f419dbf4337f1033d8d69d12dfd772fe`, including COVER `87659c59`. Local source projects with isolated profiles and editor-only NightTicket. Godot 4.7.2.stable.editor_host.custom_build, engine-cli 0.1.38, GameWave 1.5.30, Apple M2, OpenGL 4.1 Metal Compatibility. Existing windowed agent preference, creator preview stopped. English at 640×360, high quality, 60 Hz physics, Dummy audio. The test added passive replay observations after the first passing run. The campaign implementation stayed untouched. [Source and media checksums](#checksums) identify the tested inputs.

The runner opens `res://scenes/Launch.tscn` and clicks the actual menu, the opening skip button and all four Next buttons. A W key press and release moves the original player under desktop control on each start. The same GameRoot and campaign observer stay active while the map changes. The check reuses the original strategies in `tests/seven/cg_free_route.gd`, `tests/induction/field_foundry_run.gd` and `tests/seven/{yard_pilot,archive_pilot,dawn_pilot}.gd`. These submit movement, aim and actions through script intent. They never initialize another main loop, load a chapter or change mission state. Script ownership returns to desktop at pauses, the gate and completion. Checkpoints, combat, AI, map staging, victory and progress writes run normally. Read the pilot seconds as active simulated driving time only. The observer excludes script ownership. These samples do not estimate user dwell time, combat balance or completion rates.

The test uses one monotonic origin per launch. All unlabeled times in the handoff tables are elapsed milliseconds. Next and W down mark dispatch. The first picture is a draw with the player's live 854×480 decoder texture. Film exit shows the T press and first restored progress draw on the skipped transition, or the hide signal on completion. Last draw is the final observed covered draw with staging complete, monster prewarm idle, the original camera range restored and the story surface wait over. Release is the first observed unpaused process tick with the new destination and no cover. W requires the player camera, HUD, desktop controller and eligible observer. Moved requires horizontal displacement over 0.05 m. Gap maxima are successive process or drawn-frame samples. Moving counts visible media positions that advanced. No inference about shader linking or playback of unneeded tails.

NightTicket answers four real in-game requests in order, for Mercer Works, South Yard, Central Dispatch and Eastgate Bridge. Chapter 2 holds after the second valve. Chapters 3–5 gate before the movie. The gate times in the tables are UI visibility changes, corroborated by ordered present and approved events. Equal timestamps indicate two events observed within one millisecond. This test involves no accounts or purchases.

## Primary run at fixed 30 fps

Run `053511-journey02-bbc3` completed in 176.35 s. The controller measured 174.092 s from initialization to the final menu. All 1,936 scripts compiled. Engine status passed with no errors, no project change and `TRANSIT_CAMPAIGN_RESULT checks=233 failures=0`. [Anonymous report](aggregate.json). [Loading frame](transit23.png). [Victory frame](victory.png).

| To | Next | Gate shown–closed | First picture | Film exit | Mount | Last draw | Release | W down | Moved | Max tick/draw gap | Moving/covered draws | Last media s |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2 | 43175 | 55824–55825 | 43223 | 43265 skip / 43284 progress | 43677 | 44641 | 44651 | 44674 | 44708 | 357/356 | 5/47 | 0.167 |
| 3 | 59348 | 59358–59359 | 59391 | 63989 finish | 61733 | 63988 | 64002 | 64081 | 64111 | 366/366 | 133/135 | 4.433 |
| 4 | 95958 | 95967–95967 | 96008 | 98122 finish | 97150 | 98122 | 98136 | 98175 | 98191 | 355/355 | 79/81 | 2.633 |
| 5 | 114825 | 114831–114832 | 114865 | 119301 finish | 116555 | 119301 | 119313 | 119351 | 119375 | 373/372 | 115/117 | 3.833 |

| Stage | Order sequence | Checkpoints | Active pilot s | Shots / hits / kills | Result ms | Saved stamp | W displacement m |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 0 → 1 → 2 → 3 → 4 → 5 → 6 → 7 → 8 → 9 → 10 → 11 | bridge, relay | 91.35 | 162 / 110 / 67 | 42895 | 1 | 0.146 |
| 2 | 20 → 21 → 23 | m2_valve_high, m2_valve_low | 41.7 | 69 / 61 / 44 | 59215 | 5 | 0.146 |
| 3 | 30 → 31 → 32 | m3_s1, m3_s2 | 61.68 | 105 / 54 / 30 | 95804 | 53 | 0.146 |
| 4 | 40 → 41 → 42 → 43 | grate, core, top | 56.65 | 50 / 47 / 28 | 114677 | 117 | 0.146 |
| 5 | 50 → 51 → 52 → 53 | core, bridge | 43.13 | 41 / 34 / 17 | 141098 | 373 | 0.146 |
| 1 | 0 | none | — | — | — | retained | 0.146 |

Menu at 4514 ms, initial request at 4516 ms, prologue skipped at 12318 ms and first movement at 12464 ms. High then low valves. Gate held at 55500 ms with the high-wheel bookmark, open exit observed at 57925 ms, bookmark retired on victory. Follow route through S1 then S2. The wagon waited at both, completed 129.25 m without breakdown, broke the door and reached the lift. Reserve shutter brake used, freight lift ridden, two guards appeared on the ascent and no dock rescue. Yard route, no counterweight, five pursuit arrivals. Bridge down by 130800 ms, aboard at departure by 131392 ms. No rail catch, 16.92 simulated seconds aboard. Ended in the original roll call and fifth victory.

Opted into the extra film at 141242 ms. Its first caption appeared, the score stayed paused and the player finished naturally. Focus and the exact victory receipt returned at the same gate count. The transition to menu and Chapter 1 replay produced the second opening, first movement at 173752 ms and a clean pause-menu exit. The victory movie occupied 29.441 s of elapsed time while the last reported video position reached 95.667 s under fixed-step playback. Use this run for progression and control coverage only. The separate real-time run checks subtitle timing.

## Alternate run in real time

Run `054115-journey03-163e` completed in 361.95 s. The controller measured 359.688 s through the final menu. All 1,937 scripts compiled, including the extra passive replay observer. Engine status passed with no errors, no project change and `TRANSIT_CAMPAIGN_RESULT checks=238 failures=0`. [Anonymous report](aggregate-alternate.json).

| To | Next | Gate shown–closed | First picture | Film exit | Mount | Last draw | Release | W down | Moved | Max tick/draw gap | Moving/covered draws | Last media s |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2 | 96998 | 125720–125721 | 97047 | 97086 skip / 97106 progress | 97472 | 98422 | 98428 | 98447 | 98487 | 342/343 | 5/46 | 0.060 |
| 3 | 138814 | 138820–138821 | 138855 | 143414 finish | 141162 | 143414 | 143425 | 143504 | 143534 | 358/358 | 132/134 | 3.863 |
| 4 | 205315 | 205324–205325 | 205368 | 207505 finish | 206569 | 207505 | 207515 | 207571 | 207605 | 358/358 | 78/80 | 1.880 |
| 5 | 256182 | 256187–256188 | 256221 | 260682 finish | 257959 | 260682 | 260690 | 260730 | 260748 | 376/375 | 117/119 | 3.803 |

| Stage | Order sequence | Checkpoints | Active pilot s | Shots / hits / kills | Result ms | Saved stamp | W displacement m |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 0 → 1 → 2 → 3 → 4 → 5 → 6 → 7 → 8 → 9 → 10 → 11 | bridge, relay | 83.23 | 156 / 104 / 67 | 96611 | 1 | 0.219 |
| 2 | 20 → 22 → 23 | m2_valve_low, m2_valve_high | 38.42 | 65 / 65 / 42 | 138281 | 9 | 0.088 |
| 3 | 30 → 31 → 32 | m3_s1, m3_s2 | 61.12 | 120 / 52 / 29 | 204792 | 57 | 0.088 |
| 4 | 40 → 41 → 42 → 43 | grate, core, top | 48.03 | 75 / 51 / 31 | 255650 | 185 | 0.088 |
| 5 | 50 → 51 → 52 → 53 | core, bridge | 47 | 46 / 31 / 16 | 325134 | 953 | 0.088 |
| 1 | 0 | none | — | — | — | retained | 0.088 |

Menu at 4863 ms, initial request at 4865 ms, prologue skipped at 12997 ms and first movement at 13130 ms. Low then high valves. Gate held at 124449 ms with the low-wheel bookmark, open exit observed at 131666 ms and bookmark retired on victory. The shed route also threw S1 then S2. Both switches were ready ahead of the wagon, which traversed 129.25 m without a stop or breakdown. Neither continuous run exercised S2 first. Express shutter route without the brake, two landing guards, no dock rescue. Wing route with counterweight, three pursuit arrivals. Bridge down by 289015 ms, aboard by departure at 291374 ms, no rail catch, 16.92 simulated seconds aboard. The train reached the original roll call and victory.

Activation at 325690 ms and return at 354988 ms yielded 29.298 s elapsed. The last sampled stream position was 29.232 s. The 66 ms difference includes activation, stopping and frame sampling. The maximum observed difference while the picture was on screen was 56 ms. The source cue sequence ends at 28.300 s. These elapsed measurements do not imply longer source footage. The two runs used identical replay media bytes. The real-time trace provides timing evidence for this environment.

### English subtitles and B09

All eleven visible labels matched the English catalog in order. Each label cleared. Times here are milliseconds from the replay action or stream origin, separate from the campaign clock. The last column is the observed stream edge minus the source edge. Maximum lag was 16 ms across 22 changes.

| Cue | Source interval | On-screen stream position | Elapsed from click | Start / clear lag |
| --- | --- | --- | --- | --- |
| 1 | 0–3433 | 16–3441 | 72–3470 | 16 / 8 |
| 2 | 3800–6333 | 3802–6334 | 3832–6370 | 2 / 1 |
| 3 | 6380–8200 | 6388–8200 | 6426–8234 | 8 / 0 |
| 4 | 8990–10790 | 8992–10792 | 9009–10809 | 2 / 2 |
| 5 | 10900–12200 | 10900–12200 | 10919–12218 | 0 / 0 |
| 6 | 12790–15580 | 12792–15584 | 12809–15616 | 2 / 4 |
| 7 | 15750–17580 | 15751–17584 | 15783–17617 | 1 / 4 |
| 8 | 18290–19760 | 18293–19768 | 18326–19801 | 3 / 8 |
| 9 | 19890–21920 | 19893–21926 | 19926–21959 | 3 / 6 |
| 10 | 22300–25180 | 22301–25184 | 22332–25216 | 1 / 4 |
| 11 | 26480–28300 | 26482–28307 | 26509–28332 | 2 / 7 |

- At 18.601 s of media and 18.632 s elapsed, the [hold](hold.png) shows the raised weapon and visor over cue 8, “Forty-eight!”
- At 20.101 s of media and 20.134 s elapsed, the [glance](glance.png) shows the shifted head and lowered weapon with cue 9, “You forgot to count Seven.”

Both screenshots came directly from the 640×360 game window after drawing. The test left playback running throughout. The same victory report returned with focus on replay and the score player unpaused. Chapter 1 started again at 355732 ms. The W movement at 358944 ms preceded a clean exit to the menu through pause.

## Coverage across both runs

Each anonymous report has one launch, six ready attempts and six first actions. The five natural attempts each had a movement action, recorded objective progress and one victory. Four Next requests led to four new ready attempts. The sixth was a deliberate fresh replay of Chapter 1 after the optional screening. It exited to the menu after movement. This explains the extra first-chapter menu exit. Both reports show zero deaths, continues, open attempts, missing sequence numbers, duplicate rows, bad lines, conflicts or unclosed launches. Only anonymous aggregate reports from `tools/field/campaign_report.py` and selected observations are retained.

In each run the first opening and replayed opening were skipped by button. `transit12.ogv` was skipped with T and returned to the progress display. `transit23.ogv`, `transit34.ogv` and `transit45.ogv` remained visible until the destination was ready. Every transition showed moving pictures before destination mount. Monster prewarm was active under cover for 15, 15, 15 and 17 sampled draws. The optional shader counter and SurfaceWarm draw count both read zero. No sampled process or draw gap exceeded 500 ms. The original ending and explicit replay each recorded a first frame and a normal finish. Each new map returned the original controller to desktop input without a stale report or held action.

## Reproduction and bounds

Use a new disposable copy of the source project with the bundled WebRTC files, its own ignored Godot caches and no user data. Replace PROJECT below by its absolute path. Each engine-cli invocation creates a fresh private CHECK_OUT. JOURNAL means only the resulting private `field_review/run0.jsonl`. Use a new filename for each generated report. Never use a player's journal.

```text
bash tools/install_webrtc_native.sh
engine-cli check scripts --project PROJECT --timeout 600
engine-cli check run --project PROJECT --script PROJECT/tests/seven/transit_campaign.gd --label journey02 --resolution 640x360 --fps 30 --timeout 600 -- --language=en --v2-seed=54
engine-cli check run --project PROJECT --script PROJECT/tests/seven/transit_campaign.gd --label journey03 --resolution 640x360 --realtime --timeout 600 -- --language=en --v2-seed=54 verify_clock alternate
python3 -B tools/field/campaign_report.py --channel test --format json --output NEW_REPORT JOURNAL
```

The driver limits its active loop to 300 simulation seconds per chapter, 90 per unchanged objective and 575 elapsed seconds overall. Each invocation has a separate 600 s engine limit. Fixed encounter seed 54, initial RNG seed 424242 and chapter strategy seeds 5401 through 5405. Thread scheduling and real-time aim can vary. All runs used a local editor profile. Device, exported package, live commerce, hosted analytics and listening tests remain separate. The offline format and lint stages completed without diagnostics on the two new scripts. Offline API analysis remains incomplete because the existing native WebRTC extension has no class API description. Godot checked compilation separately.

## Private workspace cleanup

SCREEN ran bounded foreground engine-cli process groups, waited for each to close, checked for surviving processes by private path and removed only the corresponding snapshot and private profiles. All three paths were registered before creation and verified absent afterward. The creator preview remained stopped.

- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/journey-01/` was diagnostic. A typed boolean resolved a compile error. Run 053250 reached two victories, then exposed an incorrect test expectation. The furnace transitions from open to won on evacuation. The test now observes both states in order.
- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/journey-02/` was the passing fixed-step run.
- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/journey-03/` was the passing real-time run.

## Checksums

SHA-256 values matched between the private project and main before the real-time run. The first passing run had the same original campaign, entry, observer, transit player, movie files and reporter. Its test script, before adding passive subtitle observations, was `dcf00eb71129f7a11daf7595edcaf5fcf9c67fa0e6aec2370ae157a37b17a390`.

```text
7e2b22598b992e21fcfb0d1088b48dc62a35bc5e8922f1464eeab2ec7a5c357a  tests/seven/transit_campaign.gd
4318fc27ea1c7b3d150e267ac67fc34b3bd62585b429e5b140ee3c8a7f3b597d  tests/seven/transit_campaign.gd.uid
a806a09ddce529a447185688bf992660eebc77953b92ad7076f4ffbeb573ad98  tests/doom/check_util.gd
be74142d548c4ad55665a8971468cf5476ac6c1ed272428ae4ed8b1e097afb56  game/game_root.gd
0433085ac26fba573691303357fb15041bf19de6606f6a3b68cdfdf31751d3f0  client/launch.gd
5e1856bd822637cd52df7e5e8ba7cb3c93ecf3fdacbd91a85a9f8afa6a401119  game/greyline/analytics/campaign_metrics.gd
4db8615e849f62fa7688ff6d98c9cb2638652b5032e7c50db54546f5e0b5fac5  game/greyline/transit/transit.gd
96eec7d9b377172fdd591df4689b6ea94ea389b9562950053aca4b7d47a5abcd  game/greyline/transit/Transit.tscn
3fc11a5822c840efe3f8a03a7da0733e4ff87217d70449d5671013177bbe3547  addons/gamewave_sdk/package.json
6ff24276d4c625aa1ca1112d5cef5940d5e2d069a1b850d694f65d06bfc1dadd  project.godot
017c75663d193ddcb74cdd80412279ee85a6bfe56fbfca1ed9b399d58d8f3cde  assets/client/greyline/cinema/transit12.ogv
0cb72ec33727627ce6103adad39170296ac02571825030b0d0c8979dccfd512a  assets/client/greyline/cinema/transit12_tail.ogv
3806445ace76afe3f0446f54ca4b2277ee7c3674213c121351dc4e03f2470608  assets/client/greyline/cinema/transit23.ogv
0ff9b909997b7690218aa5b2e6cd65708ae3037dd56c56c0f4f0db4845350286  assets/client/greyline/cinema/transit23_tail.ogv
6917bd99726e86083ee6d6b3e1edffac22cdf93a55a59662582e0b2e43ef9d9d  assets/client/greyline/cinema/transit34.ogv
d171eddd4f13fd736497c256f81745616ed0b59c31c266495dba1741a3f4c1eb  assets/client/greyline/cinema/transit34_tail.ogv
1823620a38280709fe4895c491c8c9d4838d5f8bd064e7848d1f207e98f27a47  assets/client/greyline/cinema/transit45.ogv
df7035742ee9706573225707818308321184a55279047dc9a72a2f0a0bcf8975  assets/client/greyline/cinema/transit45_tail.ogv
7167135ab48e1a26870335119e4cb1f2bd1cb76630d60339a50da1d7fb2035a1  assets/client/greyline/cinema/after_two_taps.ogv
6df9a722b013cc071b338c885a1c17b9a404795d0aaac900e2686d25874ba09a  tools/field/campaign_report.py
e457524a9740b4fd924a03e1d26706fbb9eb1cc2a119de098bf423250956685e  tests/seven/transit_replay_trace.gd
56daf21893550a2c2f02373e1e22d65b39a6544c2a5e0c92ce515c439b52f472  tests/seven/transit_replay_trace.gd.uid
5d9d014c1bda6c19e8fdc2f2961854d8cf164287485e2d6a61511388e4097714  game/induction/epilogue/after_two_taps.gd
e1f4e7de267f818de7b8dc5ceef38073c64ca88a0861617ffcf69a41b66ff7ae  localization/messages.json
7ab921d364399bc419168e54ff722e4b49f9023bb3e72fb7947b0004812627d9  tests/seven/night_ticket.gd
```

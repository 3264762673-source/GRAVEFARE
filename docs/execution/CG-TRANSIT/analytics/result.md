# METRICS campaign observation

The source baseline was main at `7bc02f66`. The observer is attached only by the single-player launcher and the paid edition entry. It uses GameWave SDK 1.5.30. No billing decisions, saves, server code, manifests, presets, HUD rules or gameplay settings were changed. This is a client observation, with no authoritative World metrics or paid-transaction outcomes.

## Compatibility and measurement

- `client/launch.gd` and `tools/mercer/entry.gd.in` set `WAITING` before drawing. A listener on the stable launcher watches independent application, window and pause notifications before an asynchronous mount. It never polls native focus on a potentially embedded window. The GameRoot attachment adds observations only on the five-chapter station route.
- `RenderingServer.frame_post_draw` evaluates cached owners, actual input ownership, current player camera, HUD, overlays, stage, pause, focus and life. An activated attempt gets one `ready`. It gets another life only after a valid checkpoint restore and another usable draw. A fresh attempt requires a mount or the warm Foundry bookmark handoff. A restored wheel is a location only. The real guard in `_on_v2_completed` owns a win. The separate optional victory replay cannot create another win.
- A request keeps its local ordinal through the Foundry choice. The final source can change from selection or direct continuation to replay or restored. The request's `prior` points to the earlier observed victory only for direct continuation. Menu selection after a victory in the same launch is replay. Old stamps do not prove a new victory. Local timestamps are monotonic tenths of seconds. `load_to_ready` can include storytelling and admission wait. `load_to_first_picture` uses the earliest reported opening or transition first draw or unobstructed player view. Warm reuse has no new load sample.
- `film(kind, phase)` accepts `opening`, `ending`, `replay` and future `transit2` through `transit5`. For an actual chapter transition, invoke after request creation and before mounting the destination. Issue `start` at accepted playback, `first` on the first rendered visible picture, then one of `skip`, `finish`, `close` or `fail`. No fictional transit events are emitted. Ending roll call is a separate observation preceding the guarded victory.
- `field_ready_v1` carries wait in whole seconds, control and assistance. `field_outcome_v1` adds outcome, last stage, cumulative deaths, active seconds, kills and hitch count. `field_gate_v1` distinguishes wheels from chapter entry and first check from explicit retry or recheck. All three have a finite route, chapter and bounded prior loss count. The result of `track` is local admission only. A lower game budget of four attempts per rolling minute and a 10-second same-name interval leave space for the SDK. There is no custom transport or manual SDK flush.
- SDK sources are `addons/gamewave_sdk/docs/playtime.md` lines 114–179, `monitoring/README.md` lines 32–73, 186–206, 235–259 and 391–404 under the same SDK, and `docs/client-only.md` and `docs/custom-metrics.md`. A live Host, ingestion allowlist and creator dashboard were not available to this check. All fixture channels are local. The SDK can still manage its own lifecycle and playtime independently.
- The journal holds eight 512 KiB slots under `user://field_review`, with a random launch-only value for local deduplication, an ordinal, and an event sequence. It never writes account or device identity, raw positions, free-form player content, transfer codes or actual payment data. It can be disabled with `-- --no-field-review`, an empty `disabled` file in its own folder or the SDK monitoring setting. The game tolerates unavailable storage. The report omits the nonce. Inputs with partial rows, missing closure, sequence conflicts, mismatched chapters and ambiguous pairings remain visibly incomplete.

## Verification

An APFS verification copy at `tmp/checks/CG-TRANSIT-1226/metrics-test/` contained runtime source, the local import cache and the required room example. It excluded the working Git directory, docs, unrelated examples and exports. Bundled native WebRTC was prepared before import. A final byte comparison covered 11,603 non-cache source files with zero differences. All game checks used independent profiles. The original preview stayed running without restart or input injection. Studio had windowed agent testing enabled. Rendering used the pinned Godot 4.7.2 editor host, Compatibility OpenGL 4.1 on Apple M2, 844 × 390, realtime.

| Check | Receipt and outcome |
|---|---|
| Import | `20261226-015759-import-26b1` and `20261226-021553-import-0d35` returned `ok`. The new test UID came from the second isolated import. |
| Compile | `20261226-021632-scripts-41af` returned `ok`, 1,912 scripts, no failures, `project_changed=false`. |
| Cold restore | `20261226-021320-metrics-cold4-e961`, `passed`, `CAMPAIGN_METRICS_RESULT checks=215 failures=0`, `project_changed=false`. Nine requests, eight playable, eight mounts. |
| Warm restore | `20261226-021406-metrics-warm4-40ec`, `passed`, `CAMPAIGN_METRICS_RESULT checks=204 failures=0`, `project_changed=false`. Eight requests, seven playable, six mounts and one reuse. |
| Client boundary | `CLIENT_DEPENDENCY_STATIC_RESULT` scanned 2,007 files with zero failures. Both `campaign` and `session` returned `CLIENT_DEPENDENCY_RESULT` with 39 checks, zero failures and empty loaded server script lists. No hosted session was joined. |
| Paid source | `tests/seven/paid_source_test.py` passed four tests including paid Host-only checkpoint preparation. The original checkpoint call and policy are intact. |
| Report | `tools/field/test_campaign_report.py` passed nine synthetic cases. Both real fixture journals were also read together through the JSON and CSV CLI. |
| Quick analysis | Formatter and lint completed on all ten affected GDScripts. All four new scripts had zero findings. Offline API analysis remains `incomplete` because the WebRTC native extension lacks class API metadata. Four pre-existing files still require whole-file formatting under gdck. They were left in project style. The new public observer declaration in GameRoot has a non-blocking code-order warning. |

Example reproduction from a disposable project root, using its absolute path for `PROJECT`.

```sh
bash tools/install_webrtc_native.sh
engine-cli check import --project "$PROJECT" --timeout 300
engine-cli check scripts --project "$PROJECT" --timeout 300
engine-cli check run --project "$PROJECT" --timeout 300 --script "$PROJECT/tests/seven/campaign_metrics.gd" --label metrics-cold4 --resolution 844x390 --realtime -- cold
engine-cli check run --project "$PROJECT" --timeout 300 --script "$PROJECT/tests/seven/campaign_metrics.gd" --label metrics-warm4 --resolution 844x390 --realtime
python3 -B tools/check_client_dependencies.py --godot "$GODOT_BIN"
python3 -B tests/seven/paid_source_test.py
python3 -B tools/field/test_campaign_report.py
python3 -B tools/field/campaign_report.py --channel test --format json "$COLD/campaign.jsonl" "$WARM/campaign.jsonl"
```

Use the two successful output directories for `COLD` and `WARM` within the same verification copy. The durable evidence below is aggregate only. Do not interpret accelerated fixture decisions or these durations as player behavior.

| Chapter | Requests | Playable | Wins | Restart | Menu | Death / return | Continuation ready |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | 4 | 4 | 0 | 2 | 2 | 0 / 0 | No win |
| 2 | 4 | 4 | 2 | 0 | 2 | 2 / 2 | 2 / 2 |
| 3 | 4 | 2 | 0 | 0 | 2 | 0 / 0 | No win |
| 4 | 3 | 3 | 0 | 0 | 3 | 0 / 0 | No win |
| 5 | 2 | 2 | 2 | 0 | 0 | 0 / 0 | Final chapter |

Both checks entered the real menu, moved through W input, discharged the actual weapon, checked zero per-shot journal traffic, exercised the protected skip paths, death, revival, explicit restart and return to menu. Controlled fixtures called actual mission and completion handlers to reach specific late states. They did not play each mission from start to finish. Both valve orders and both switch orders appeared once each. A steam death and a redacted unsupported cause survived reporting. No resume re-awarded a checkpoint. There were four visible prologue skips, two ending skips and two optional replay skips.

Each missing-Host path used the project's documented local deny switch. Leaving and restoring used the unmodified editor preview. There were four unresolved wheel checks across two displayed panels and two unresolved chapter-three checks across two panels. There were zero real grants or simulated purchases. The result observer follows the original serial guard by source inspection. A stale Host response was not injected. A standalone public GameWaveMonitoring node had no sink and its periodic report was disabled. The cold run yielded `field_ready_v1`, `field_outcome_v1`, `field_gate_v1`, `field_ready_v1` through `event_ready`. The one-event quota run yielded one `field_ready_v1` only. Across both logs, five samples were admitted locally, three declined by the SDK and 32 locally limited. All 15 playable attempts remained in the report. No bad rows, duplicates, conflicts, missing sequences, capped journals, open attempts or unclosed journals were observed in these two complete examples.

Synthetic cases independently proved 1/3 observed and 1/2 resolved pass rates with an unfinished third attempt, one restart, duplicate files and equal local ordinals in distinct launches. Other cases covered replay and malformed rows, conflicting endings, orphan panel and step records, reversed continuation, cancellation followed by a false win, a fourth-chapter target injected into chapter one, per-enum source consistency, repeated steps, channel exclusion, empty denominators, all output formats and pre-draw film failures. Storage checks covered ten successive creations, repeated close, a non-directory target, cap and opt-out.

## Limits and handoff

- The initial integration and the first warm and cold runs passed before early focus handling was added. Two intermediate focused-window checks (`metrics-cold2` and `metrics-cold3`) then missed eligibility during the opening or checkpoint recovery. Successful checks explicitly drove focus notifications only on the test observer, with two application and two window recoveries in cold, three each in warm. That helper was disconnected during the interleaved loss/recovery assertions. The production code contains no such override. This proves controlled focus transitions and preserves the creator's preview. A desktop Host forwarding input, a real browser, device persistence, hardware performance, platform panel behavior and actual exports remain separate integration checks. The local checks emitted the existing standalone empty-Host-language warning.
- The observer survives normal chapter changes. Its `_exit_tree` restores `PLAYING` when `_campaign` remains true, to release the custom state on leaving the controller per the SDK playtime guide. A non-field mount clears that flag and releases observation. This is not evidence that a successor is already playable. A future controller replacement that sets `WAITING` before the old controller exits needs explicit ownership ordering so the outgoing callback cannot restore over the new wait. Review this boundary during transition integration.
- Independent review and the broader campaign regression belong to the lead. The creator guide was published as `cg-funnel-guide` version `83bbe00d-b347-4fbf-bdb9-8ff2831e76c6`. No other artifacts, game builds or external messages were issued.

The isolated project was removed after comparing all 17 implementation, test and UID files one final time. Process checks before and after cleanup found no remaining process for that directory. No staging or commit was performed.

## Tested source SHA-256

```text
5522195ef93a80990e90cbf0c54cfab181721288c9e7a8f0df03561f06237827  game/game_root.gd
9338e46cc337b4f8063b9f47d2cdb56f0e53a0e8be4611f0e858741b6bc675ca  game/greyline/ticket/through_ticket.gd
cddb77a181ba37e0931fa29f27393eb6ba5542be286fb122ee9c7c8983e13e4f  game/greyline/wayfinding/mission_focus.gd
73ff9fa46c4dd801b6164182de985760804ec6a1f1cbbc13a9672ab3181edc0a  game/induction/orders.gd
5d9d014c1bda6c19e8fdc2f2961854d8cf164287485e2d6a61511388e4097714  game/induction/epilogue/after_two_taps.gd
d021dbcabf021e077c9043f1fe7b4c96bc93844201d29e4f8bf1094ff09325ce  client/launch.gd
d2be13bdbf8050ed5c2ae785f60dd85b8ecf05735b25e765f9baaaa781464d90  tools/mercer/entry.gd.in
9d65d1383dd848375c37022d73cc112cb6129d6eb1a7f17dea4f75c7d79f57cb  game/greyline/analytics/campaign_metrics.gd
4bdf151dac595e10623dd7048df15333e4d0de64852e9109c6721d5f61a56e5d  game/greyline/analytics/campaign_output.gd
eb537487e7a49e4550cc60938c561f61407dc32c6bb4512feb9dcf646130ec43  game/greyline/analytics/field_counters.gd
db2cf56b3a92fe15d93af60e1e22bbacc415f47a4d1767b4a479ffaa727aa0d0  tests/seven/campaign_metrics.gd
96d8186f9eab0e8a0caaf787bd19e3001ecc7487b0e8425114fe661a06cd1cdc  game/greyline/analytics/campaign_metrics.gd.uid
56e3b4eadc4f319d75935dda43e4f9300273c58cde096977ee09929d77c5668f  game/greyline/analytics/campaign_output.gd.uid
633ecba6511e9972717f582ae6a1a4658ff2e6734845ace01aa86aa8007c3317  game/greyline/analytics/field_counters.gd.uid
5433f9a230709553afb4ca392be5abd93b36582c8312c064b60c034355227bae  tests/seven/campaign_metrics.gd.uid
6df9a722b013cc071b338c885a1c17b9a404795d0aaac900e2686d25874ba09a  tools/field/campaign_report.py
9176a0019d9fabb26700a378ca2e8035471a82fd614f93a14d913c100283f7c1  tools/field/test_campaign_report.py
```

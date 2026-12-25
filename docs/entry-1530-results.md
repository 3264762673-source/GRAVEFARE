# GRAVEFARE entry measurements · GameWave 1.5.30

Tested 2026.12.25 – 2026.12.26 on macOS 26.5.2, Apple M2 and 16 GiB memory.
Studio plugins were 0.3.158. SDK preparation and builds used GameWave CLI 1.2.19. A separate 1.2.36 installation ran the reference initialization and the two-client profiles.
The measured game revision was `b0979e42f054`. Subsequent test
and documentation changes are outside the loading path. Follow the
[reproduction guide](entry-1530.md). The [individual samples](entry-1530.csv)
include slow launches, launch order and focus changes. The primary 440 runs recorded 62 focus losses.
The two mobile follow-ups add another 160 independent cold launches. Three
interrupted attempts are documented separately.

**Outcome.** The three principal comparisons each met 8/8 limits. Across all
seven primary groups, 51/56 limits passed. The default mobile package reached
the menu 0.95 seconds earlier and control 1.93 seconds earlier. The two mobile
follow-ups and the local network measurements below identify remaining risks.
All measurements used the Mac host.

## Player-facing times

| Comparison | Pairs | Fresh menu median | Fresh control median | Limits met |
| --- | --- | --- | --- | --- |
| Same campaign | 20 | 6.59 s → 5.57 s (-15.5%) | 16.62 s → 14.61 s (-12.1%) | 8/8 |
| World macOS packs | 20 | 5.10 s → 4.43 s (-13.1%) | 14.46 s → 12.92 s (-10.7%) | 8/8 |
| Starting revision | 20 | 6.85 s → 5.83 s (-14.9%) | 13.68 s → 14.95 s (+9.3%) | 6/8 |
| Paid source | 20 | 7.13 s → 6.12 s (-14.3%) | 18.02 s → 15.95 s (-11.5%) | 7/8 |
| Same campaign, low | 5 | 7.10 s → 5.92 s (-16.6%) | 17.45 s → 15.32 s (-12.2%) | 6/8 |
| Same campaign, high | 5 | 7.19 s → 6.14 s (-14.6%) | 18.38 s → 16.51 s (-10.2%) | 8/8 |
| Paid mobile packs | 20 | 6.06 s → 5.11 s (-15.6%) | 15.81 s → 13.87 s (-12.2%) | 8/8 |

Each row runs the same touch input sequence. Times read from old to new.
For the same-campaign source comparison, the new build reached the first chapter button sooner in 20 out of 20 pairs, with a 95% resampling interval of -1.04 to -1.02 seconds for the difference of medians.
The comparison uses paired resampling with replacement, 5,000 draws and seed 71225.
A range spanning zero does not establish the direction of the effect.

| Profiles | First visible median | Menu P95 | Chapter P95 | Shot P95 | Blast P95 |
| --- | --- | --- | --- | --- | --- |
| Same campaign, fresh | 2.68 s → 1.90 s | 6.64 s → 5.65 s | 10.26 s → 9.19 s | 36.0 ms → 36.5 ms | 26.1 ms → 25.9 ms |
| Same campaign, repeat | 2.68 s → 1.89 s | 6.66 s → 5.58 s | 10.15 s → 9.06 s | 36.4 ms → 36.0 ms | 25.6 ms → 25.1 ms |
| World macOS packs, fresh | 2.04 s → 1.55 s | 5.17 s → 4.47 s | 9.40 s → 8.53 s | 36.4 ms → 36.1 ms | 25.9 ms → 25.6 ms |
| World macOS packs, repeat | 2.04 s → 1.54 s | 5.15 s → 4.45 s | 9.41 s → 8.52 s | 36.2 ms → 36.6 ms | 26.0 ms → 26.1 ms |
| Paid mobile packs, fresh | 5.44 s → 1.90 s | 6.38 s → 5.35 s | 10.56 s → 9.15 s | 36.9 ms → 36.6 ms | 25.2 ms → 25.7 ms |
| Paid mobile packs, repeat | 5.27 s → 1.85 s | 6.30 s → 5.23 s | 10.16 s → 9.11 s | 37.8 ms → 38.1 ms | 25.0 ms → 25.3 ms |

The new-profile menu goal is a median reduction of at least 10%. The repeat
menu and both profile types for chapter handoff, shot and blast each allow up
to a 5% P95 increase. P95 uses the nearest rank, observation 19 of 20 or 5 of 5.
The two five-pair source groups are exploratory. Their P95 is the single
slowest run. The supplementary mobile package trials below use 20 pairs each.

| Comparison | Outside the threshold |
| --- | --- |
| Same campaign | None |
| World macOS packs | None |
| Starting revision | new level P95 (+32.9%), repeat level P95 (+32.8%) |
| Paid source | new blast P95 (+6.9%) |
| Same campaign, low | new shot P95 (+6.0%), new blast P95 (+12.1%) |
| Same campaign, high | None |
| Paid mobile packs | None |

## Scope of the comparison

- Godot 4.7.2 editor host, GLES3 on macOS, 1280 × 720, 30 fps cap, VSync disabled and Dummy audio. All 440 launches used the Android debug loading and mixer paths. No physical device is represented.
- Alternate build order per pair. Use a fresh application profile and a second process on the same profile. OS and graphics-driver caches remain available. The engine clock excludes process creation, installation, network download and display latency.
- First content is a drawn loading curtain. Menu timing ends on a successful chapter press. Control requires input, camera and cover checks after the first drawn story frame and a skip. The shot and scripted explosion end on a frame submission with visible effects and confirmed gameplay response. Table durations in the CSV use milliseconds. A separate test played through the full opening.
- `ed20377e` is the same-campaign 1.5.12 baseline, including the newer surface and pose preparation. `d40271e0` predates those changes. That row includes content changes and cannot isolate the SDK. The paid source compares 1.5.24 and 1.5.30. All paid-edition timing samples use the free first chapter.
- World pack testing mounts the actual macOS PCKs. The older copy redirects one excluded door texture to an existing, byte-identical texture. The paid comparison adapts the old generator's selector removal and normalizes the Traditional Chinese locale alias in the historical fixture. These baselines are diagnostic.
- The additional paid pack comparison uses the default mobile-mid ARM64 resources mounted by the same Mac engine. It applies both historical fixes and the same text-scene export policy to the reference. The new mobile PCK digest matches the local delivery manifest.

## Additional mobile package comparisons

| Profile | Fresh menu | Fresh control | Shot P95 | Blast P95 | Limits met |
| --- | --- | --- | --- | --- | --- |
| low | 5.93 s → 4.98 s | 15.31 s → 13.46 s | 32.4 ms → 34.3 ms | 21.6 ms → 21.4 ms | 3/4 |
| medium | 6.06 s → 5.11 s | 15.81 s → 13.87 s | 36.9 ms → 36.6 ms | 25.2 ms → 25.7 ms | 4/4 |
| high | 6.56 s → 5.63 s | 17.45 s → 15.55 s | 34.5 ms → 38.4 ms | 26.7 ms → 28.9 ms | 2/4 |

Each row uses 20 new-profile pairs. Medium reuses the fresh processes from the primary mobile study. The [low and high profiles](entry-1530-mobile-tiers.csv) add 80 independent launches with the matching ARM64 resources and graphics settings. Both tiers use the same engine and probe. The runs alternate which graphics tier goes first, then reverse version order on the next pair. This follow-up checks the shipping resources after the five-pair World source trials. It leaves the original thresholds and observations unchanged.

The first three-profile mobile study met 9/12 limits. Its medium row is
also in the primary table. Treat the two counts separately.

### Replication of first-shot and explosion results

After three P95 misses in the low and high profiles, another 80 independent launches reversed both version order and quality order per pair. [All 160 low and high observations](entry-1530-mobile-feedback.csv) use the original game and PCK files. All timing columns are in milliseconds. The primary results above retain the original 20 pairs for each profile.

| Quality | Study | Pairs | To event | Shot | Blast | Shot peak | Blast peak |
| --- | --- | --- | --- | --- | --- | --- | --- |
| low | initial | 20 | 0.53 → 0.47 | 32.39 → 34.26 | 21.56 → 21.40 | 36.57 → 38.23 | 42.07 → 40.87 |
| low | repeat | 20 | 0.50 → 0.55 | 33.36 → 33.77 | 21.23 → 21.03 | 36.77 → 36.46 | 42.69 → 41.32 |
| low | combined | 40 | 0.53 → 0.49 | 32.88 → 33.89 | 21.56 → 21.40 | 36.74 → 37.09 | 42.69 → 41.32 |
| high | initial | 20 | 0.50 → 0.49 | 34.54 → 38.38 | 26.73 → 28.87 | 39.45 → 40.89 | 42.81 → 43.54 |
| high | repeat | 20 | 0.48 → 0.48 | 37.98 → 37.37 | 26.72 → 27.89 | 41.20 → 37.56 | 42.11 → 42.16 |
| high | combined | 40 | 0.49 → 0.49 | 36.33 → 38.38 | 26.73 → 28.33 | 40.90 → 40.89 | 42.81 → 43.54 |

The event interval begins at the Fire input and ends at the weapon event. Shot ends at the first muzzle draw. Blast measures the explosion event to the next draw. Peak columns use the longest interval from the trigger frame through the following five frames. P95 is calculated independently per column. Render intervals also contain game work and frame pacing, so they cannot isolate GPU cost.

The reversed run met both feedback limits at each tier. Across 40 pairs
per tier, shot P95 changed by +3.1% on low and +5.6% on high. The high-profile
blast P95 changed by +6.0%. Both combined high-profile results exceeded the
5% budget. In each combined tier, the new input-to-event P95 was below
0.5 ms.

### Window focus sensitivity

The 600 valid launches include 81 with at least one focus loss (88 transitions).
For an exploratory check, exclude the entire fresh pair when either process
recorded a loss. Keep the full results above for all threshold decisions.

| New profile | Pairs retained | Menu median | Control median | Shot P95 | Blast P95 |
| --- | --- | --- | --- | --- | --- |
| Same campaign | 20/20 | -15.5% | -12.1% | +1.5% | -0.7% |
| World Mac | 20/20 | -13.1% | -10.7% | -0.8% | -1.5% |
| Mobile low | 31/40 | -16.0% | -12.1% | +1.2% | -1.4% |
| Mobile mid | 18/20 | -15.6% | -12.2% | -1.6% | +1.6% |
| Mobile high | 31/40 | -14.3% | -10.9% | +1.0% | +3.8% |

Negative values indicate faster times. The first high-quality study recorded
one 126.6 ms blast on the new build (pair 18). A focus loss occurred 249 ms
before the blast event. Timing alone cannot attribute the delay to the focus
change. A smaller sample also changes the rank selected for P95. Measure
high quality again with the host in the foreground on a phone.

## Interrupted and diagnostic runs

- Two additional paid source attempts timed out after 170 seconds with no result marker. Trial 3 on the new version stopped after the station warmup. Trial 4 on the older version last logged the entry scene. The older window was fully covered at inspection time. The cause remains undetermined.
- Trial 14 on the old version exited without a result on repeat. This repeat was retried on its existing profile, which contained only logs and run records. Kept all three incomplete attempts separately. The first 10, 14 and 55 valid results matched their pre-restart checksums. All three retries passed. Starting with the second retry, the window moved to the bottom right without changing the viewport, frame cap or inputs. No completed sample was replaced. A sensitivity check on the 17 uninterrupted pairs gave fresh menu medians of 7.22 s → 6.11 s and control medians of 18.13 s → 15.84 s. The main estimates retain all 20 pairs.
- Separate minimize/restore trials on the old paid, current paid and current World clients each covered initial loading and chapter mounting. All 6 returned to play with movement, ammunition and damage checks. These are desktop window interruptions. Verify app backgrounding on devices separately.
- Ten additional pairs of clean Chrome processes used actual World Web packages and emulated Android touch with loopback HTTP. Time from navigation to observing the menu was 11.20 s → 10.73 s. The next touch opened the level loader in every run. The historical Web client reported shader instance allocation errors on 10 of ten runs. Those timings remain in the table with the failure status. The current Web client had no such errors. One preflight capture failed before the formal series due to a missing image argument in the observation tool. Screenshot polling contributes uncertainty. These observations include local resource transfer and WebAssembly startup and are separate from the engine timings.
- Five controlled opening variants ran three times each to the end of the film. With the 22 pose draws the median chapter press to story was 9.70 s and the median maximum story frame interval was 93.5 ms. Removing just those poses in a private copy gave 8.42 s and 442.9 ms. This exploratory comparison cannot isolate all differences to the initial historical baseline. The no-pose runs repeatedly stalled near 63.5 s. A post-hoc 62.6–64.7 s window gave median peak gaps of 442.9 ms without poses, 87.0 ms with seven poses and 39.9 ms with all poses. The release keeps all authored poses.

## Regression evidence

- SDK 1.5.30 checks passed with documented local extensions. Godot imported the project and compiled 1,914 scripts. Seven Python suites passed 54 tests. The separate fast checker cannot complete project API analysis without native WebRTC metadata.
- The imported game and the two release inputs matched 6,689 tracked source, resource and configuration files at the tested commit. The editor had reserialized the default bus file during import of the older projects. The source comparisons use the same checked-in layout for both versions.
- Regular and internal-test Web and Mac clients passed 56 separate checks across the campaign and session routes. Only the tagged builds loaded the console script and attached a single console. The dedicated server payloads had no internal-test tag. Only regular packages are included in the delivery.
- The headless campaign reached its game and shared persistence nodes in 5.36 s → 4.69 s. The separate World UI reached its persistence and HUD nodes in 2.13 s → 2.36 s (+226 ms). These medians use five processes each, before a network join. In ten old starts the configuration reader entered the parser cache. The updated client recorded zero hits. The source and pack checks cover 29 World and 28 paid paths, including five chapter loads.
- Another ten pairs of headless ENet clients used fresh profiles, a fresh local server each time and alternating build order. Engine start to the public ready signal took 2.76 s → 3.04 s. The first accepted move-only input took 2.76 s → 3.04 s (+279 ms). All 260 assertions passed, including rejected early input, a single ready signal, confirmed departure and blocked input after leave. This excludes server launch and platform admission.
- Ten more pairs mounted the older and delivered World Mac client PCKs in empty folders. Startup to accepted input took 1.88 s → 2.10 s (+214 ms). These use local source servers matched to the clients. A pilot identified two obsolete fields in the old neutral helper and a roster update arriving after readiness. Both paired runs use only the declared move vector and wait separately for the roster. The new neutral helper matches that contract.
- A separate 16-launch diagnostic loaded the public session and console resources in both orders. The old process already held the session script when the probe started. The new process started sooner and loaded the session graph on demand. Reversing the order moved much of the cost to the first script. These dependencies overlap. The timings are excluded from the end-to-end comparison.
- Local admission ran after batch 6 of 6 on GLES3 and batch 1 of 2 on Metal. The Metal stress test uses 30 synthetic programs. Normal, storage/config and packed-server smoke tests passed 16, 26 and 16 checks. The two-client runner passed 34 checks clean and 37 under 150 ms injected RTT, 40 ms jitter and 5% configured loss. Three missing-authority cases stopped before serving.
- 61 rendered test runs covered loading, control, first-frame hit areas, localization, chapters, resume, checkpoint recovery, purchase policy fixtures and audio. Two guidance checks failed in an earlier concurrent run. One Metal run stalled at shutdown. Each passed two serial reruns. The causes of the initial failures remain undetermined. The diagnostic desktop-loader/mobile-audio mix reported 48 objects at exit versus 52 on the prior build. The normal desktop, mobile and serial configurations did not reproduce the notice.
- A separate first-touch test reproduced two failures before the desktop input fix, then passed all 51 checks with the fix. The local launcher ran at 960 × 540 and 844 × 390 in Chrome with emulated Android touch. Both runs entered the game, moved while firing, paused, resumed and opened the map. Neither run entered pointer lock or logged a page error. This test used the World Web package.
- Seven isolated client PCKs passed 196 interaction checks and 2,996 material submissions. Chrome played the World Web build, including pause, resume, language switching and persistence after reload. A fresh SDK template also passed the standalone session, storage, room and team checks.

## Local builds

| Delivery path | PCK size | SHA-256 prefix |
| --- | --- | --- |
| `client_only/macos-arm64/native/macos-arm64/game.pck` | 325.4 MB | `4728b5d68396c1cf` |
| `client_only/mobile/client/native/mobile-arm64/game.pck` | 255.2 MB | `a04c74c020c6721e` |
| `client_only/mobile/client/native/mobile-arm64/profiles/mobile-high/game.pck` | 325.5 MB | `6cd952bc23e4dcf6` |
| `client_only/mobile/client/native/mobile-arm64/profiles/mobile-low/game.pck` | 239.2 MB | `a82e5147468e03e0` |
| `client_only/web/web/index.pck` | 379.5 MB | `ec1758049399b615` |
| `world/client/index.pck` | 357.0 MB | `1f7b609707978414` |
| `world/client/native/macos-arm64/game.pck` | 321.1 MB | `79d14ca0b9cd69b3` |
| `world/server/server.pck` | 169.6 MB | `b1c7742acf267527` |

The default mobile payload uses the mobile-mid profile. The build manifest's
compressed size changed from 182.61 MB to 182.70 MB
(+90.9 KB). This comparison excludes distribution metadata
and does not measure a device download. The release payloads stay outside
Git. Mobile payloads require the host. No live order, hosted save, production
admission, public WebRTC/TURN or Android/iOS device was tested. The standard
host profile reports repeated data-bridge parse errors in an ordinary browser,
also reproducible using a clean SDK template. Use the World Web build for
standalone local playback. Retest the paid client in an invited host.

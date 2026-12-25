# Local campaign debrief

The [offline example](field-review.html) opens directly as a file. Both selections contain isolated scripted tests. The original [metric definitions](review.md) still apply. The example deliberately keeps the real-time route and the interruption exercise separate. Neither estimates player retention, paid conversion or real device performance.

## Generate a report

From the project root, point the tool at an explicitly chosen local JSONL file or a folder of consented campaign journals. Give each output a new name. The default channel is `release`. Select `preview` for the Studio arm64 debug template and `test` for automated checks. The Web helper shows the channels present in the file. A channel alone gives no evidence of a connected host.

```sh
python3 -B tools/field/campaign_report.py review-input --channel preview --format html --output my-review.html
python3 -B tools/field/campaign_report.py gravefare-review.jsonl --channel release --format html --output my-web-review.html
```

The two Python files required for HTML are `campaign_report.py` and `campaign_dashboard.py` in the same folder. Existing table, JSON and CSV commands remain available. The HTML carries aggregate values only. It uses local system fonts, native controls and CSS. JavaScript may be disabled. Use Tab and the arrow keys for the two example scenarios, then Tab and Enter for section details.

## Optional Web recovery

Open the bundle's standalone `review.html` (source `tools/field/local_review.html`) as a top-level tab in the same browser and exact loopback origin as the local Web build. Return to the station and allow storage to synchronize first. The first action reads logs into memory. A second action requests a local download named `gravefare-review.jsonl`. Closing or clearing the page discards the in-memory selection. Delete any downloaded copy separately. Avoid clearing site storage since it can contain saves.

The helper requires its bundled inline script and IndexedDB database discovery. It checks for the existing `/userfs` database, aborts any upgrade race, and uses a single read-only transaction on `FILE_DATA`. It requests only the eight exact keys from `/userfs/godot/app_userdata/脑腐清除计划 BRAINROT.EXE/field_review/run0.jsonl` through `run7.jsonl` in that directory. The original Godot project name remains part of the game’s data path. No directory traversal, store scan, game injection, automatic reading, upload or remote collector is involved. The report needs only the downloaded file. Mac recovery remains an explicitly supplied folder.

A slot must hold a byte array or buffer of at most 512 KiB. The parser requires UTF-8, the game's ASCII field format, bounded lines, valid enumerations and a matching chapter. It exports only validated complete records. The launch nonce remains in the downloaded journal for deduplication and never appears in the report. Keep the helper's warning counts with partial recoveries. Dropped lines cannot all be inferred from the cleaned file. Missing sync, rollover, full slots, storage restrictions or disabled writing can lose observations. A missing log cannot establish an exit.

## How to read the results

- Each ready attempt contributes once. The resolved denominator removes unconfirmed endings. A restart ends the previous attempt and a new ready starts another. Continuing after a death keeps the same attempt. First-life wins require life one, no death and no continuation. Restored attempts start at the bookmark.
- The natural group combines selection and direct continuation. Replays, restarts and restored entries are distinct. The first playable input owner determines the desktop or touch group. Mid-attempt changes and hardware type are unknown.
- Objective reach is unique per attempt. Revisits count returns. The last confirmed objective provides the denominator for exits and unresolved attempts there. Missing pairings remain visible in quality diagnostics. Chapter two checks after the valves differ from chapter three through five entry checks. A paired ticket return before control is separate from returning to the menu after control. Legacy aggregates without that distinction display a dash.
- Review local admission and throttling separately. GameWave 1.5.30 local acceptance cannot verify platform ingestion. The SDK event quota does not reduce local attempt counts. The Web journal repair below preserves the data schema, sampling and admission rules.
- The four additive JSON groups `transitions.transit2` through `transitions.transit5` pair a destination attempt by launch and ordinal, with one request, load, film start, first picture, terminal and playable event. Warm reuse, absent film, missing rows, duplicates, reversed order and pre-picture failures remain separate. Skip, finish, close and failure after the first picture have distinct counts. The gameplay picture can shorten the interval if it precedes the terminal. Mounting alone cannot.
- The load event's request offset measures pre-load waiting, including possible access checks. The first picture, terminal or earlier reveal, and control use offsets from the same load start. Request-to-control and load-to-control come directly from ready. Each distribution uses nearest-rank P50 and P95 seconds, with sample size. Both totals count 20 through 30 seconds inclusive and strictly above 30 seconds separately. An observed zero is within one 0.1 second tick. A dash has no usable value. Medians across stages cannot be added. No interval isolates shader cost or proves uninterrupted playback.

## Checks on main 705bef50 plus this tool

```sh
python3 -B -m unittest discover -s tools/field -p "test_campaign*.py"
.venv/bin/python -B tools/field/check_campaign_browser.py --attempt 02
```

20 Python checks passed, including all nine original checks and deterministic comparison of the complete HTML with the two anonymous aggregates. One regression caught a finish missing its first picture classified as an early stop. It now stays incomplete. A separate regression checks direct pre-load offsets when subtracting rounded timings would add a tick.

Playwright 1.64.1 with headless Chromium 159.0.8154.113 printed `FIELD_DASHBOARD_BROWSER_OK`. Disposable offline contexts used document fixtures fulfilled in memory and local files. No game, service, real profile or external network request was used. The check exercised channel filtering, malformed and duplicate rows, refusal to overwrite output, script-free keyboard navigation, both scenarios, and all ten detail sections per scenario. Widths covered 320, 390, 590, 768, 820, 900 and 1440 CSS pixels. The 1440 and 390 overview, 1280 timing view and 390 recovery view were inspected visually. The narrow-width probe excludes intentionally clipped accessibility headers and still checks the visible labeled cells. A CSP-incompatible wait in the harness was replaced by a native selector wait.

Recovery checks covered denied frames and file origins, unsupported or denied storage, absent database, an upgrade race leaving no database, missing store, empty slots, invalid UTF-8, invalid and oversized entries, unknown and duplicate keys, partial writes, clearing and explicit download. The observed read transaction addressed exactly the eight keys. A partial file salvaged ten valid rows. Two equal ten-row copies downloaded together produced ten duplicate rows and one playable attempt in the CLI.

| Independent QA input | Requests | Playable | Resolved | Wins | Next playable | Exits | Restarts | Open |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [Real-time route](paired-journey.json) | 6 | 6 | 6 | 5 | 4 | 1 | 0 | 0 |
| [Interruption exercise](controlled.json) | 17 | 15 | 15 | 4 | 2 | 9 | 2 | 0 |

For the real-time route chapter one has 1/2 observed and 1/1 natural after a deliberate replay and return to the menu. Each of the four transitions has one paired observation. Load-to-control seconds were 1.4, 4.6, 2.2 and 4.4. After the picture they were 1.3, 0.1, 0.1 and 0.0. The first was skipped. The others reached finish. All four request-to-load readings were 0.0. The lead rechecked the aggregate against the isolated journal. The [older fixed-frame](../verification/journey/aggregate.json) and [older real-time](../verification/journey/aggregate-alternate.json) aggregates independently confirm the five wins, four direct continuations and replay distinction. Earlier aggregates lack paired offsets and remain unpaired.

The source export presets exclude tools and docs. Actual package inspection, local ZIP integration, game smoke checks and any hosted behavior are outside this isolated tool check. The browser harness owns only `tmp/checks/CG-TRANSIT-1226/debrief-01/` or its retry `debrief-02/`. Both temporary locations and their browser processes were removed after inspection.

## Web storage follow-up on 54ae268f

The lead's isolated World export exposed a mismatch in the original browser fixture. The database mount is `/userfs`, but Godot stores this project's logs under the application directory given above. The first path-only repair retrieved 12 rows after another persistence action. The lead also observed that the old writer could leave only the launch row synchronized while play continued.

The new Web writer closes after every existing low-frequency record. Subsequent appends reopen the same file in read/write mode and verify its expected length and exact first line, including the launch nonce, before seeking to the end. A missing or changed file disables local writes for that launch. Native runs keep their handle. Only changes visible in the current filesystem can be detected. This cannot provide atomic coordination between independent browser tabs or guarantee a final asynchronous sync. A running game can have a valid menu result without a session stop. The exporter warns about that open session while preserving the recorded outcome.

The following checks ran with isolated fixtures under `tmp/checks/CG-TRANSIT-1226/metrics-web-02/`. Foreground runs ended normally and the directory was removed. The final process and path checks found no matching child or directory.

- `python3 -B -m unittest discover -s tools/field -p "test_campaign*.py"` passed 20 tests.
- `.venv/bin/python -B tools/field/check_campaign_browser.py --attempt web-02` passed on Chromium 159.0.8154.113. Exactly eight read-only lookups addressed the real directory. Valid files in the former location, another project's directory and slot eight stayed unread. Checks covered 844×390, narrow layouts, same- and cross-origin frames, missing and invalid records, explicit download and CLI recovery. A live fixture without stop preserved one touch/menu outcome and reported one unclosed launch with zero open attempts.
- An isolated APFS copy with the bundled WebRTC and SDK 1.5.30 passed Godot 4.7.2 import and compilation of 1,938 scripts. The headless run of `tests/seven/campaign_web_journal.gd` printed `CAMPAIGN_WEB_JOURNAL_RESULT checks=55 failures=0` and returned `passed` with no diagnostics or project changes. Run ID `20261226-071250-METRICS-WEB-02-2b99`. Native simulation covered every Web close, append and terminal, cap, truncation, extension, same-length replacement, removal, rotation and the preserved native handle. The CLI recovered one touch/menu outcome from this journal with no missing rows. Code formatting and lint completed. The separate static API build remained incomplete because the bundled WebRTC extension lacks offline API metadata.
- The writer and check file SHA-256 values are `dcb7268845b6c9faefe7764102ac60fb098054c23c28a4bee97c3c7af81d80e0` and `cd8abba9bd5353d643d4648df4eecd498a2e6577fdefadd1dfbb861831b5a30a`. These checks use a native filesystem and a separate disposable IndexedDB browser fixture. The lead owns the actual rebuilt Web export and persistence smoke check.

## Final check with local clients

Use `release` on the packaged World Web channel. Keep the launcher and one game page open. After returning to the station, give the browser time to synchronize. In another tab on that same origin, open `review.html`, select Read then Download. Use `test` only for an automated journal. [Current kit](Kit.md) · [Actual archive checks](../verification/local-archives.json) · [Touch sample from the shipped ZIP](../verification/web-archive-sample.html)

The 844×390 first-chapter route produced six shots, two hits and one kill. The 960×540 second-chapter route produced six shots before a manual restart and three after. Both exported successfully before any settings change. The same 960 profile then selected Simplified Chinese through the World menu and reloaded. The next export retained the previous 17 rows and added seven. A third-chapter approval request, a retry and Back yielded one panel return, zero playable entries and zero losses. The two touch profiles contribute three known outcomes, two menu exits and one manual restart. No stale, overlapping download is counted twice. Online summary delivery was not tested.

A second desktop export recorded the on-screen Xeno death in the first gallery, one reload, four shots, one kill and 200 damage. After a restart the next attempt ended at the menu. The local monitor detected the release profile, both attempt ends and one missing launch-end row, expected while the game was still open. These are controlled QA observations, never population statistics.

The offline reporting labels now follow the live station menu, including the South Yard, Central Dispatch and Eastgate Bridge, instead of older mission names. The last two objectives use the pass cylinder. This affects labels only. No changes to counters, identifiers, consent, storage, the in-game observer, the game ZIPs or the local HTML download page. The new kit passed the same 20 tests. Its CSV and JSON returned identical bytes on three reprocessed data sets. Browser checks covered the two bundled examples and five reports generated from isolated QA data at 390 and 1260 CSS pixels. Each report had zero scripts, no document overflow and no external requests. No raw session identifier was retained.

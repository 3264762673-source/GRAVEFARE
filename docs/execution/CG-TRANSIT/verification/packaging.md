# GRAVEFARE local client assembly

The PACKAGE tool runs on the integrated main checkout, starting at cd1b8a85.
The README language correction uses the integrated baseline adfe98d9.
CONFORM owns only the test directories below. The tests run in the foreground
and stop on normal return or Ctrl+C. No player, editor or preview runs here.

- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/wrap-01/` held the first non-playable signing fixture.
- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/wrap-02/` held the focused signature retry.
- `/Users/kl/Documents/类似doom/tmp/checks/CG-TRANSIT-1226/wrap-03/` held the unit fixtures, including the extracted signature test. The loopback handler was shut down and its thread joined. Each invocation removed its own tree before the next run. All three directories were confirmed absent at handoff.

## Integration handoff

Use the release that passed the pre-export review, export-safe lint and original
builder checks. Keep the matching game version, PCKs, archive receipts and
inspected icon directory together through the final verification. The official
World build remains the primary standalone playback candidate. The separate
client-only profile requires a host retest due to the existing [ordinary browser
bridge issue](../../../entry-1530-results.md#local-builds).

Run these single commands from the project root. Replace the capitalized
placeholders with absolute paths. WORK is an existing private directory under
the project’s ignored tmp tree. ICONS is the fresh output of the approved
station stamp tool. PAIR is a nonexistent sibling directory with a writable
parent. Use a separate PAIR if inspecting the other edition.

```sh
bash tools/field/insignia/render.sh ICONS
python3 -B tools/mercer/package_local.py --edition world --manifest WORLD/manifest.json --web WORLD/client --mac WORLD/client/native/macos-arm64 --icons ICONS --work WORK --out PAIR
python3 -B tools/mercer/package_local.py --edition world --manifest WORLD/manifest.json --web WORLD/client --mac WORLD/client/native/macos-arm64 --icons ICONS --work WORK --out PAIR --verify
```

For the alternative generated client-only build, supply its own source manifest
and CLI output roots. With separate exports WEB_BUILD and MAC_BUILD each own
an artifacts.json. With a combined build the two paths use one common parent.

```sh
python3 -B tools/mercer/package_local.py --edition client_only --manifest PAID_SOURCE/manifest.json --web WEB_BUILD/web --mac MAC_BUILD/native/macos-arm64 --icons ICONS --work WORK --out PAIR
```

Repeat the chosen command with `--verify` after handoff. Both successful
commands print `GRAVEFARE_LOCAL_PACKAGE` and `failures=0`, the edition, game
ID, byte counts and SHA-256 digests for both archives and their two actual
uncompressed PCKs, plus the three icon digests. PAIR contains only
`Gravefare-Mac-arm64.zip` and `Gravefare-Web.zip`.

## Verification boundaries

- World requires the real native descriptor and the official Web chunk manifest, inline loader, chunk digests, lengths and exact single-stream gzip expansion. The ZIP includes only the original transport chunks for that PCK. Uncompressed bytes are checked again from the ZIP. Client-only uses the original raw Web PCK and checks both CLI inventories. It keeps the SDK’s original regular console flags and excludes the World entry. Neither edition accepts an internal-test or dedicated-server channel.
- The PCK inspector reads the actual directory, project settings, script and asset remaps, campaign resources, voices, paired Web textures, SDK version, tuning, captions and nine runtime films. It compares the four transitions, their four tails and the optional replay against their project bytes. The previous exports predate these resources. They are negative fixtures. The World PCK retains the dormant session storage adapter. Only two locked CLI-bundled SDK Python files are allowed in the client-only PCK. These exceptions apply inside the immutable official packs. No game scripts or helper binaries are appended to them.
- Apple Silicon uses the installed signed Godot 4.7.2 debug template byte-for-byte, bundle ID `local.greyline.spanwatch`, executable `Gravefare.app/Contents/MacOS/Gravefare`, and the original quoted main-pack launcher. The outer app is signed ad hoc after assembly. The verifier checks strict deep signatures before packaging and after extraction, the arm64 Mach-O, inner CDHash, sealed icon and PCK hashes, modes, and all archive members. The old offline verifier expects a re-signed inner binary and a second language script. This package retains the single stock launcher. Apple notarization and Gatekeeper acceptance remain unclaimed.
- Both Mac and Web follow the [edition-specific language policy](../../../../localization/README.md). The native language argument sets the Host context. The game's `match_host` resolves automatic Chinese to English. With no explicit choice, a Chinese locale therefore starts in English. The World READMEs direct players to Settings → Gameplay → Language → 简体中文 for Simplified Chinese text with English voices. Client-only READMEs explain only the Host policy and its English fallback.
- Both archives include 16 notices. Godot LICENSE and COPYRIGHT are from the installed engine. The project supplies both netfox notices, five generated font notices, six project font notices including Korean and Thai, and the console Roboto Mono OFL. The original HTML, JS, WASM, worklets and splash are unchanged. Only the two Web icon members come from the reviewed stamp set. All ten native representations are checked.
- `tools/mercer/web_launcher.py` becomes `Gravefare-Web/web_launcher.py` with its fixed file inventory and hashes. The ZIP also includes `Play Web.command`, `README.txt`, and the static `client/review.html` from the approved tool. Only the allowlisted client files are served on IPv4 loopback. The server never handles a player profile or journal. Local export is user-initiated from the same browser origin. Changing the port changes browser storage.

## Smoke checks for the integration lead

Keep the actual builder’s mounted startup, isolation, authority, channel and
platform gates. Use the corresponding imported project and each actual Web
and Mac PCK. The [route guide](../../../entry-1530.md#exports) covers the separate
client-only deliveries and their per-target source roots.

```sh
python3 tools/check_client_dependencies.py --project PROJECT --godot "$GODOT_BIN" --pack PACK
python3 tools/check_test_isolation.py --project PROJECT --godot "$GODOT_BIN" PACK
python3 -I EXTRACTED/Gravefare-Web/web_launcher.py --no-browser --port 8128
```

The lead starts real clients only with the Studio window policy and isolated
HOME, G2_GODOT_HOME and browser storage. Check first playable input, pause
and quality changes, touch layout, chapter coverage, guarded access and replay.
For the Web client check `http://127.0.0.1:8128/`, isolation and asset requests,
then return to the station, allow storage sync and open
`http://127.0.0.1:8128/review.html` in the same private profile. Stop the
launcher with Ctrl+C and remove the private profile at the end of that check.
The unmodified pack_ticket host fixture checks the absent-host boundary.
Traversal fixtures that supply a test policy measure gameplay only.

## Local test evidence

`python3 -B tools/mercer/test_package_local.py` passed 14 tests in 7.016 s
on Darwin arm64, Python 3.13.15. The language regression checks both languages
of the generated README for each edition and platform, including the absence
of launch overrides. This check covers instruction text only. The repeat
used the same private wrap-03 directory and removed it on exit.
Static inputs came from the unchanged
`export/GRAVEFARE-GameWave-1.5.30/` fixtures. The original World loader used
33 chunks totalling 269,342,158 bytes and expanded to 356,980,160 bytes.
All four historical PCKs matched their expected identities and were rejected
as current counterparts for missing transition, replay and analytics files.
Synthetic ZIPs exercised both transport formats, CRC corruption, extra files,
link and overwrite refusal, HTTP MIME, origin isolation and opt-in page bytes.
The signed shell fixture contained non-playable data. A modified extracted
PCK failed strict verification. The first attempt identified a legitimate
empty CMS signature file. The next ZIP test also needed this exception.
Only the fixed ad-hoc CodeSignature member accepts zero length.
The focused repeat and full run passed.

The METRICS-WEB follow-up changed the companion page and its pinned digest.
The table below records the repaired sources. The focused
`LocalDelivery.test_two_web_formats_and_read_only_review` passed with both
synthetic transport layouts under the isolated metrics-web-02 directory.
The previous 14-test result applies to the earlier packaging revision.
The repaired helper looks up the exact application directory and warns
about open sessions. See [browser and journal checks](../analytics/dashboard.md#web-storage-follow-up-on-54ae268f).

| Source | SHA-256 |
| --- | --- |
| tools/mercer/package_local.py | `8b40e76120b1713677f2523d1ca067b82b753a8fcd67dd5362f016245d8d96b9` |
| tools/mercer/test_package_local.py | `29916d368016082db203b706b40aeb537079eb309f47b5691dfeb8458186ca32` |
| tools/mercer/web_launcher.py | `8c5955c60941aecd11a80c539d4213c97f2a5ba4b5f7f60dbcf6fe164a1f783d` |
| tools/field/local_review.html | `7203ba91ca449caa894269104874e43d70979614414a45602666743034b8dbf1` |

Actual exports, the final pair and playback remain with the lead. No live
purchase, entitlement, account, hosted Web validation, upload or public
release was attempted. Archive integrity gives no online performance or
first-play budget approval.

# Last Train Out audio audit · 2026-12-21

Local main at `4213f5d`. Scope covers source, assets and diagnostic runs. No gameplay, mix, media or test changes. No paid requests, commits or uploads. Existing session notes were untracked. Shared import activity produced unrelated working-tree changes during the audit. Leave them intact. Audio paths, tested scripts, project settings and bus layout matched HEAD at review.

## Decision

Reconcile the Windows branch of work with the current playback scenes and tests before tuning. Three tests already assume independent voices which the scene lacks. A failed observer can report empty cue lists even when a shot played. Keep the failing evidence. Do not infer lost shots from those counts.

## Inventory and provenance

- [Asset ledger](02-assets.tsv) covers all 1,025 WAV, OGG and MP3 files under audio/ (110,231,860 bytes including other modes and sources). Each decoded to finite, nonzero peak with libsndfile. SHA-256 identifies original bytes. 815 have import sidecars (742 WAV, 66 OGG, 7 MP3). 210 are ignored source media (200 MP3, 10 WAV). Sidecars do not establish inclusion in the five chapters or an exported pack. All 680 distinct literal audio paths scanned in game, audio, client, scenes and effects scripts/scenes/resources exist. Dynamic loads and export filtering require a separate check.
- Peaks are decoded sample peaks. Stereo balance is full-file L minus R RMS in dB. Six squad OGG files decode above 0 dBFS in floating point, with a maximum of +1.11 dBFS. No inference about campaign clipping. D47 handoff flags failures, D48 records deliveries. Check provenance and usage rights per selected PV source.
- SfxLibrary has 85 cue IDs. AudioDirector.field_takes supplies 14 overrides across five banks, including explosions. Hammer ×3, mill ×3 and spire ×3 are 24 kHz mono PCM16, respectively 265, 96 and 840 ms at source speed. Vault ×2 and cascade ×3 cover blasts. The local rebuild matched 30 files byte for byte across field_sfx and seven_impact.
- Windows describes 15 gun and 37 feedback revisions. Neither set can be authenticated from filenames. Missing here are the two listening packages, recordings, levels.json, recorded_guns.py, recorded_impacts.py, combat_layers.py, field_foley_layers.py, field_guns and field_impacts source and layer manifests, and sear.wav. Preserve the two Windows packages separately. The second before already includes revised guns. Compare before against final, using after only for intermediate history. Keep masters unaltered and apply one fixed gain per listening copy to target −20 LUFS.
- No local evidence of the documented Redline overclock files, --original-music switch, stereo_mix.gd, Music width 0.28 or global 3D pan 0.38 override. Local downstairs.ogg measures +2.224 dB, forty_eight +2.048 and reservation +2.043. The historical 49-file scan and output figures have a different scope. Check Music width and world positioning separately.

## Playback findings

1. GameRoot → AudioDirector. WeaponSystem emits weapon_fired before incrementing burst_shots. Bolter uses dbs_shot at −3 dB / 1.25× then −5 dB / 1.32× relative to the cue, with ak_tail on the first shot. Disabling impact_detail makes _field_player() null here, restoring the first-shot branch every round. The current foley test explicitly expects this. Heavy uses chaingun_spin_up at 1.90× and mill reports, rail uses spire and mp133_tail. Reflection selection follows weapon and burst state. Room-dependent changes need listening tests.
2. cue_played fires before the inert check, allocation and start. No trace_voices instrumentation found. Same-cue saturation reuses the oldest voice (dbs_shot cap 2). Pool pressure can steal equal or lower priority voices. Capture accepted shots, starts, reuse and waveform onsets independently.
3. WeaponSystem lines 930, 985–990 and 1074–1078 separate mag_out, mag_in and empty bolt. AudioDirector._on_reload_step maps bolter and rail to ak. heavy_minigun falls through to its own prefix without matching mag_out, mag_in or bolt cues. Check that weapon in isolation before adding audio. Confirm switching, cancelling, dash and restart leave no late action.
4. CombatRules.resolve emits surface_hit for props, hit_landed for enemies, then enemy_killed on lethal outcomes. impact_surface.gd resolves stone, metal and flesh, including shell regions and weak points. Handwork borrows Ratchet and Air from FieldSound. Both feed SFX directly. Hard accents have a 75 ms gap and 10 m reach. Busy scene voices can suppress them. FieldSound.Contact routes to Impacts. ImpactSound also manages directional player damage, fracture priority and scan effects. Check blade contact, execution and unlock separately.
5. AudioDirector._on_enemy_killed requests a nonpositional Impacts confirmation with a 30 ms minimum interval, plus spatial glitch and conditional debris. No local attacker filter in this handler. Test self-destruction, zero damage, two targets pierced in one tick and duplicate settlement before inferring any false or missing confirmations.
6. Weapons, Impacts (−4 dB), Enemies and UI (−1 dB) feed SFX. Music, SFX, Ambience and Voice feed Master directly. GameSettings reapplies five user gains (Music and Ambience 0.8, others 1.0 by default), overriding layout Voice +0.5 dB. FieldSound adds hard limiters only with a display (SFX −3 dB, 65 ms release and Master −2.5 dB, 140 ms). Headless captures omit both. Ambience uses beds and four 3D spots (unit 6 m, max 40 m), Enemies has twelve 3D nodes (7/55 m), Air uses 3.1/10 m. Machines are on SFX. Check close, lateral and distant threats against rain, machinery and mono fold-down.
7. MusicPlayer uses synchronized exploration/combat layers, overclock and stingers. Four chapter sets with clamped indexing plus V2 warrant checking the actual fifth chapter selection. Weapon/explosion/execution/overclock duck defaults are 2/6/5/3 dB with 25 ms attack, 120 ms hold and 350 ms release. FieldScore follows the film clock, trims gameplay music by default 30 dB and separates contact SFX. Check transitions, seeking and recovery under consecutive dialogue.

## English voice and PV

[Event ledger](02-events.tsv) matches the script to 52 Beat IDs and 11 field events. All 52 English fallback strings matched the catalog and had Chinese entries. 18 bound mono PCM16 takes fit the voices.gd static margins. The 11 prologue files are 44.1 kHz across 43.8 s of scenes. Seven later takes are 24 kHz. Preserve existing casting metadata and confirm rights before further production.

- Remaining time uses the cinematic delay of 110 ms (vitals 1.50 s). For unbound candidates this is a screening estimate. Live radio timing follows field_transmission.gd. Promise has 139.5 ms remaining against a 130 ms minimum. Knockback ends near 2.483 s, about 97 ms before the first tap. The knock.wav waveform has attacks at 2.58 and 3.59 s. Field Dawn reuses Rail/Knock at offset 2.50 without the squelch. Check the earlier sound in the full file before using it as an isolated effect.
- Of 28 matching unbound files, terminus, heat, above, cool, drawer, clock and waking overrun. Dark, steady and river leave less than 220 ms. Review wording, actor, pacing and timing with Story. Six absent IDs are howmany, alone, stand, refuse, left and return. Ten prompts require voice playback and interruption handling. Keep field.taps as an effect. Voice includes Dialogue and Squelch. Rail effects use SFX. Check pause, skip, language change and replay.
- For the proposed 30 s PV, align clean VO, radio treatment, weapons, impacts, knocks, ambience and music to a common start with a reference mix, scene IDs, rights and timecodes. Bus-only exports omit borrowed voices or include unrelated effects. Avoid summing SFX with its children. No stems delivered during this audit.

## Current verification

README specifies 4.7.2. project.godot declares 4.8. Used the locally available 4.8.stable.official.6b1d9928d and prepared cache, GREYLINE_EDITION=seven, fresh CHECK_OUT with isolated HOME, APPDATA and LOCALAPPDATA per test, headless Dummy, max 60 FPS, 2600-frame safety stop. No forced language. Both shift runs used film_audio=on chapter=1. Local logs under tmp/audio-review/<test>.<suffix>/log. All engine runs logged a macOS get_system_ca_certificates error. No clean engine sign-off.

| Test | Current observation |
| --- | --- |
| shift_audio.py --sources | 30 rebuilt files, 12 controls, zero failures |
| strike_meter.py --sources | 6 cases, zero failures |
| seven/voices, seven/foley | 570 and 43 checks respectively, zero assertion failures. Foley checks shared SFX routing |
| induction/field_echoes | 50 checks, 3 failures. Missing Mechanism and Surface at lines 124–126. Protected recovery, unlock and blade assertions also failed |
| seven/shift_returns | MASS_MIX_RESULT 80 checks, 26 failures. Missing Mechanism at line 42 breaks setup before listeners attach. Missing voice_db later. Also expects sear.wav |
| seven/shift_receipt | Missing Surface at line 65, null access at 73. No result marker |
| audio/aud01_playback_check, aud04_mix_check, aud06_impact_check | Markers 15/870/97 checks with zero assertion failures, invalid runs due to GameState and CombatEvents compilation errors |

Historical 645 checks, 34 starts, 11 confirmations and older mix levels have no current acceptance value. Missing induction scripts include field_outcomes, field_trigger_mix, field_feedback, field_trigger_modes and field_fracture. verify_audio.py still expects 32 root-folder lines. Review those assumptions against the current prologue folder and null streams.

## Next steps pending direction

- P0 recover Windows sources and tests or freeze this ledger as the baseline. Align scene ownership and probes, then isolate execution failures. Repeat single, four-round, full magazine, heavy, rail, reload cancel and material/kill checks in chapter one. Keep gameplay and event contracts unchanged.
- P1 run rendered real-time strike_layers, shift and day_audio checks, rendered AUD02/AUD05 timing, and device A/B for speech, side threats, sustained fire and limiter recovery. Use equal loudness, ears and phone speaker. Check the first two missing lines with Story before production.
- P2 refine room reflections, music transitions and voice continuity across chapters, then export PV stems against approved footage. No device listening, Windows A/B, rendered mix, Web or full campaign acceptance yet.

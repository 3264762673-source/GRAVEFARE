# Last Train Out • editable cinematic integration

Orders owns playback, cues, localization, pause, skip, camera handoff and completion. Game systems own combat, saves and access. No new gameplay parameters, clocks, save fields, network messages or entitlements. Preserve SDK 1.5.12 roles, game quality and camera-strength controls. Keep review media below the ignored docs tree outside game packs.

## One clock, three views

Use event 0 in `game/induction/orders.gd`. Keep `_front_frame(clock, sound)` and `FrontLine.sample(seconds, sound, camera)` in absolute seconds and maintain P14 through P16 continuity. Local frame n of P15 belongs to master frame 1533+n. Sample at frame midpoint and evaluate exact instants for audio and contact solving. Inspect 53.680, 54.690 and 54.740 independently. The last is a silent visor echo. Endpoints exclusive. Store eight extra frames each end separately.

CG-KNOCK owns `FrontLine/KnockStudy`, a Node3D instance of `res://game/induction/cg/KnockStudy.tscn` and `res://game/induction/cg/knock_study.gd`. Its two locked inspection Camera3D children `Side` and `Front` stay inactive in play, in fixed South Bank coordinates (+Y up, metres). Method `review_mode(clay: bool, impacts: bool) -> void` changes presentation only, default true materials and impacts. Method `contact_snapshot() -> Dictionary` reads actual geometry in plate space, including numeric `gap_mm`, `brace_mm`, `clock_s` and string `phase`. Distinguish true surface distance from target or joint estimates. No gameplay mutations.

CG-REEL uses these via dynamic calls in isolated checks, with the real orders controller as source. Render clean POV, clay POV and clay side/front without UI. Only copies get overlays. Report any interface change to both owners before implementing it.

CG-SOUND keeps Rail/Knock at local zero (master 51.100 s) and the bound child voice at 51.210 s. Preserve 110 ms of in-game lead time. E11 seeks to file time 2.500 s on boarding. Work at 48000 Hz stereo, 235200 samples per channel. Deliver `master/stems/{dialogue_dry,dialogue_wet,knocks,mix}.wav`, `master/subtitles/P15.en.srt` and `review/waveform.png` under `docs/execution/CG-1223/GRAVEFARE/SC00/P15/v001`. Runtime uses original game streams. CG-REEL accepts explicit review mix paths. No synthesized words, new knock sources or automatic candidate promotion.

The lead integrates and inspects full-resolution footage, fixed side contacts, source timing, lifecycle and restored control. Numerical results do not sign off performance.

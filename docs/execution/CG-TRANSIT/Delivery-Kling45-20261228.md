# GRAVEFARE Kling 4.5 transition delivery

Date: 2026-12-28 UTC

## Output

- 12 chapter-transition clips generated with `kling-v4.5-preview-i2v`
- First-pass settings: 480p, 16:9, one reference image per shot, 8-second target
- Local transition package: `export/GRAVEFARE-Kling45-Transitions-480p-20261228.zip`
- Combined promo package: `export/GRAVEFARE-Promo-Kit-20261228-Kling45.zip`

## Acceptance

All 12 clips were downloaded successfully. Metadata checks report 848x480 at 60 fps, with durations from about 7.0 to 8.03 seconds. First, middle and final frames were sampled for every clip. No grey block, collage layout, transparent placeholder or codec overlay was observed. T45-A is intentionally a helmet close-up on a cool studio background.

The Kling responses expose an audio track. The existing promo soundtrack remains the source of truth for final PV mixing.

## Release state

GameWave release `r_16705dc86962` / `0.1.21` is the public active release. The completed public operation is `f6adaa59-39b0-4730-9261-19de83322408`, with `status=published`, `channel=public` and `catalog_sync_status=ready`. The public client is https://static-s3.neon-arcade.ai/godot-pck-prod/g_c7deafff86c3/r_16705dc86962/client/index.html. The release manifest includes the verified `ios-arm64` and `android-arm64` `mobile-mid` package. No runtime assets were replaced by the promo package.

The publication receipt and package handoff are recorded in [the release report](../../launch-release-20261228.md).

# Last Train Out · Adaptive UI verification

Local review on 2026-12-29. Game ID `g_c7deafff86c3`. No cloud build, channel change, SDK upgrade, or store upload. The locally reproducible split build is based on 0.1.32. The project linked to the previously reported live 0.1.33 build was unavailable for comparison.

## Implementation

- `game/hud/adaptive_frame.gd` separates logical insets, the visible area of an aspect-fit movie, the room a panel can occupy, and drawable pixels. The HUD and touch placement share an objective width. Density only affects the map render target. The landscape requirement for combat stays in effect.
- Radio controls measure translated content, reserve the compass, and sample the imported icon sheet. The roster and subtitles have separate space. The review page measures its minimum size before being centered. Transit and ending overlays follow the actual video frame in the split project.
- Tap the small map to pause and inspect the route. Hold to face the current route. Tap the chart to expand or collapse it. The real pause panel and menu input remain in control. The overlay follows the same orthographic camera as the floor. The render target is bounded at 512 pixels wide on touch devices and 640 on desktop. No level geometry, navigation logic or saved control positions changed.
- Player readouts and lesson clearance scale together. Pickup notices allow room for the secondary trigger. The split build prepares existing music references on a direct chapter jump, even when the pack loader was bypassed in the editor.

## Local evidence

See [the comparison](../../export/Last-Train-Out-Adaptive-UI/Review.html) and [the verification manifest](../../export/Last-Train-Out-Adaptive-UI/Checks/verification.json). The log directory includes both initial failures and reruns. The manifest lists the final checks. The main workspace received the 18 applicable files. The split workspace received 21, including the two additional movie screens and the streamed chapter entry change. Main source translations and loader differences were preserved.

| Check | Result |
| --- | --- |
| Native gameplay | 2338×1080, a simulated 1920×1080 content area, 4K, 5120×1440, tablet, very narrow and tall layouts. The original frame is from the phone. New frames are native Godot draws on macOS |
| First chapter | Touch, drag cancellation, long press, skipping, replay log, menu return, score fallback without the optional detail asset |
| Remaining chapters | Local test admission fixture only. Touch and mouse runs passed 67 checks each including mobile carts, repair, route pins, map toggles and bounds. When concurrent packaging delayed rendering, two assertions read the previous frame. An explicit post-draw probe and fixed-step repeats both passed |
| Text | 15 translation catalogs in radio and mission map screens. Map controls checked at 100%, 120% and 135%. These tests do not change the host language selection policy |
| Mobile | All 311 inventory items verified. Each profile has 96 deferred packs and zero boot overlap. Low, mid and high PCK tests used isolated homes, loopback pack delivery, the real game startup, a scripted first win, score and menu return. ETC2 was decoded on the Mac |
| Web | The local desktop diagnostic sets mobile texture compression off in its temporary copy. 107 artifacts verified, including all 96 deferred packs. Chromium tested menus and settings at device scale factor 2 through 2338×1080, 2560×720, 1280×1280 and back |

## Remaining differences

Both the pre-edit and updated main developer project passed the gameplay checks and then aborted on process shutdown with `recursive_mutex lock failed` under the editor host and Dummy audio. The split candidate and all three packaged runs exited normally. The desktop Web diagnostic showed warmup stalls. No physical iOS or Android host, native surface outside the allocated game area, online ticket purchase or cloud release was tested.

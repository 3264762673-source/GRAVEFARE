# Player preferences

`PlayerPreferences` and `SettingsPanel` are optional client-side components.
Local settings do not require a network session. They ship in `gamewave_sdk`;
a project initialized from a current template already has them.

Account synchronization sends only through the current READY session. Leaving
stops its retries before transport disconnect; unconfirmed local edits remain
available for synchronization after reentry. No game-side departure hook is needed.
An old session's delayed cleanup cannot clear its replacement's synchronization status.

Recommended for playable clients with audio or keyboard controls, including
custom UIs. Follow [widget selection and shared styling](../docs/integration.md#optional-sdk-widgets)
for optional scope, theme overrides and the brief delivery note. Do **not** add
a language selector section to `SettingsPanel` or save a language preference in
`PlayerPreferences`: runtime language selection and in-game language switching
are owned by the GameWave platform host (see [local translations](../docs/i18n.md)).

Installing the SDK does not create a settings entry. When replacing template UI,
wire the chosen settings panel into the new UI or deliberately omit it.

For `PlayerControls`, bind the same InputMap names through the optional
`PlayerControlsConfig.*_action` fields; see [rebindable Character controls](../docs/character.md#use-the-games-rebindable-keyboard-actions).
No game-side key translation or controls reattachment is needed after rebinding.
The default physical-key arrays remain independent of InputMap until opted in.

Register game actions and audio buses before the first `load_and_apply()` call.
The smallest client integration is:

```gdscript
var preferences := PlayerPreferences.acquire()
preferences.load_and_apply()
var panel := SettingsPanel.new()
add_child(panel)
panel.bind(preferences)
# Wire a menu button to panel.open().
```

Controls are alphabetical by default. For game-specific sections and order,
call this once when creating the panel:

```gdscript
panel.set_action_groups({"Movement": [&"move_forward", &"move_back"]})
```

Unlisted actions appear under **Other controls**. Groups only change the UI;
the game may pass display labels in the third `load_and_apply()` argument.
To follow late host-language changes, call
`preferences.set_action_labels({&"move_forward": i18n.text("controls.forward", "Forward")})`
from the game's `i18n.language_changed` handler. This only replaces display labels;
the panel updates existing rows and the capture prompt without discarding a
pending key capture, changing keys or rewriting saved preferences.

Call `PlayerPreferences.acquire()` across scene changes; it returns the same
process-lifetime instance. Repeated `load_and_apply()` calls do not resnapshot
defaults or reapply the file. Extra display options are `hidden_actions`,
`labels` and `shown_buses` on the first load. The game owns the settings entry,
Theme, input actions, audio routing and its complete neutral input payload.

When `panel.blocks_gameplay_input` is true, gate every gameplay input event and
poll, and send a neutral payload in every input sampling period. Do this while
opening, capturing a key, closing and waiting for the opening/closing key or
button to be released. Network and physics frames continue. For example:

```gdscript
if panel.blocks_gameplay_input:
    session.set_input({"move": Vector2.ZERO, "jump": false, "interact": false})
    return
session.set_input({"move": Input.get_vector("left", "right", "up", "down"),
    "jump": Input.is_action_pressed("jump"),
    "interact": Input.is_action_pressed("interact")})
```

In this example `jump` and `interact` are **held** inputs (a bool that stays true while the
key is down, such as a jump that repeats while held), which may stay bool. A one-shot press
that must not be lost, for example a single jump, must instead be a counter input consumed
against a cursor, because a bool sampled once per network tick can miss a tap shorter than a
tick. When the panel blocks input, send the counter's current value, not 0 (see
[Movement data and one-shot inputs](../move_sync/README.md#movement-data-and-one-shot-inputs)).

The panel discovers actions with exactly one unmodified physical keyboard event and keeps
logical keyboard, mouse and controller secondary events. It shows Master and
existing Music/SFX buses by convention. Labels fall back to readable action
names; Godot 4.2 does not expose `InputMap.get_action_description()`.

Rebinding checks every non-`ui_*` gameplay action, including hidden, uneditable
and secondary keyboard events against the current InputMap. A shortcut with a
modifier also reserves its underlying key because Godot can activate an ordinary
key action while that modifier is held. UI navigation can share gameplay keys;
Escape is reserved for exit/cancel. Existing default overlaps are retained. A
conflicting saved override is ignored with a visible status. The panel accepts
single modifier keys such as Shift or Ctrl but ignores multi-key shortcuts.
Mouse and controller bindings remain usable but are not editable in this version.
Restore defaults changes only the shown actions' primary keys and audio buses;
hidden actions and secondary bindings remain game-owned. Single-action reset
and Restore defaults refuse new gameplay key conflicts before changing or
saving anything. Overlaps already present in the original InputMap remain
allowed. A conflict makes either reset return `false` with a visible status.
If a game removes or replaces an editable
action's primary event after initialization, rebinding and reset also fail
instead of saving a key that cannot be applied. Audio defaults retain their
original dB values, including values above 0 dB; the slider is
limited to 0–1, while Restore defaults reapplies the exact original dB value.
If a registered audio bus disappears at runtime, cloud application and Restore
defaults refuse the change until it returns; they preserve the pending values.
Outside key capture, keyboard navigation remains available inside the panel.
Key-capture instructions and conflict or storage errors stay above the controls.
Long feedback has its own small scroll region, so it remains readable without
hiding the settings on short windows. Settings rows and Restore defaults scroll
together; keyboard focus brings an off-screen button into view.

The storage namespace comes from `platform_sdk/game_id` or an explicit stable
`game_key` fallback. An invalid/missing ID keeps changes in memory and reports
that saving is unavailable. The ID is hashed for the file name. Changing it
creates a new namespace; the old file is not moved. A file with a future schema
version is never overwritten or deleted: edits work for the current run only and
the panel continues to show the warning. Web `user://` depends on browser data
retention. Account synchronization is optional and starts after entry, as below.
The template-only `gamewave-local` placeholder is scoped to the absolute project
directory so separate local games do not share settings. Moving that local
directory starts a new namespace; assign a real stable game ID before release.

## Game-specific settings

Use `panel.add_custom_section(control)` once for game-owned options such as
render quality. Supply an unparented `Control` (or a scene with a Control root).
The panel owns its lifetime and keeps the same instance below the standard rows
and above Restore defaults. Opening, rebinding, grouping and resetting do not
remove or duplicate it. Register before or after adding the panel to the tree;
adding the same instance again succeeds without changing anything. Invalid,
queued-for-deletion, ancestor or already-parented controls are rejected with
`false` and remain untouched. Registration is also rejected once the panel's own
destruction begins, or while it or any ancestor is queued for deletion.
During an ancestor's immediate `free()`, descendant exit callbacks may run before
the panel's destruction notification: registration can succeed, but the section
is then freed with the panel without mounting. Prefer `queue_free()` for UI teardown.
Registration transfers lifetime ownership immediately; mounting happens in the
next idle turn after the panel is ready. Registration from a section's `_ready`
or `_exit_tree` callback is supported. Put tree-dependent initialization in the
control's `_ready`; do not depend on its private parent path. Use
`control.queue_free()` to remove it.

For example, after binding the panel in the client UI:

```gdscript
var anti_aliasing := CheckButton.new()
anti_aliasing.text = i18n.text("settings.anti_aliasing", "Anti-aliasing")
anti_aliasing.button_pressed = get_viewport().msaa_3d != Viewport.MSAA_DISABLED
anti_aliasing.toggled.connect(func(enabled: bool) -> void:
    get_viewport().msaa_3d = Viewport.MSAA_2X if enabled else Viewport.MSAA_DISABLED)
panel.add_custom_section(anti_aliasing)
# Optional: restore this game setting after a successful SDK Restore defaults.
panel.defaults_restored.connect(func() -> void: anti_aliasing.button_pressed = false)
```

The section inherits the panel Theme and participates in its scrolling and input
blocking. Keep game controls responsive to narrow windows and localize their
labels with the [game translation guide](../docs/i18n.md). Game code owns values,
application, persistence and default policy. Device-specific graphics settings
normally belong in a game-owned local file, outside the SDK's audio/key account
sync. The example changes only the current viewport; add game-owned saving when
needed. No custom values are serialized by `PlayerPreferences`.

`defaults_restored` fires once after the panel applies the SDK defaults, provided
the panel still exists, remains bound to the same preferences and neither it nor
its ancestors are queued for deletion. It confirms application, not disk or cloud
persistence. It does not fire for a refused reset, a single-action reset or a
direct `preferences.reset()` call. Leave it unconnected to retain custom values.
Do not insert into `_rows` or re-register on every `opened` signal.

## Account sync after entry

The current World template enables account sync on both endpoints. Games keep
their action names, audio buses and settings UI; no game RPC or save adapter is
needed for preferences. For a custom entry, load preferences before starting the
client and pass the same instance bound to the panel:

```gdscript
# Client, after registering the game's InputMap actions and audio buses.
var preferences := PlayerPreferences.acquire()
preferences.load_and_apply()
var session := GameSession.start(self, {
    "player_scene": player_scene, "preferences": preferences,
})
```

In the dedicated-server branch, enable the matching capability:

```gdscript
var server := SessionServer.start(self, {
    "player_scene": player_scene, "preferences": true,
})
```

The server needs the normal [Storage configuration](../docs/storage.md#setup).
Sync begins only after the client reaches READY and never delays gameplay. The
SDK resolves the admitted account and owns the fixed `player_preferences` Store,
shared across Worlds in the same backend, game and Storage namespace.
Changing the Storage namespace requires migrating this Store too. The client
cannot select an account, Store name or key. Pure offline play and the main menu
use local settings; there is no pre-entry account request.

Settings use a separate optional Storage journal with the same credential owner,
namespace and verified account permissions. Their pending writes, failures and
request capacity do not enter World progress, transfer retirement or drain
confirmation. An unavailable settings save stays pending in the settings UI;
it cannot make a successful World save unconfirmed. Normal game Storage keeps
its existing confirmation rules. Sync adds backend requests and still shares
the backend's quotas and availability.

After a player disconnects, the service keeps the original unknown operation's
receipt-confirmation owner in this bounded optional journal. It queries one
retired operation at a time, at most four times per second, without replaying
its write or replying to a replacement player. A valid committed, rejected or
conflict receipt releases that operation's slot. Unknown or invalid receipts
retain it; backend recovery alone cannot confirm an unqueryable/expired receipt.
Source replacement or service shutdown retires this optional journal without
claiming those writes succeeded or delaying World closure.

Changes apply and save locally immediately. The SDK batches edits, merges only
changed fields with the current cloud record, and confirms the Storage write.
An untouched setting follows the cloud; a pending local edit wins for that field.
Restoring a default removes its override. The first account with no cloud record
can adopt the existing local settings. Different accounts have separate local
caches; switching accounts does not upload the previous account's settings.
Cloud keys are validated as a complete set, so legal swaps are not applied one
key at a time. Hidden actions and secondary bindings remain game-owned.

`sync_status` is empty when the active account is synchronized. Otherwise the
panel shows that account sync is pending; `storage_status` separately reports
local file failures. A read failure never initializes or replaces the cloud with
defaults. Offline changes stay pending on disk and retry after re-entry. Leaving
or closing before confirmation preserves the local edit, but another device
cannot see it until an entry successfully uploads it. Unknown, invalid or future
cloud schemas are preserved, not overwritten. A late reply from a retired
session or account cannot replace current edits.

Sync errors are optional-capability status, not session failures:

| Code | Meaning |
| --- | --- |
| `PREFERENCES_CONFIG_INVALID` | Invalid endpoint configuration; pass loaded preferences on the client and a boolean on the server. |
| `PREFERENCES_UNAVAILABLE` | The server has not enabled account settings. Local settings still work. |
| `PREFERENCES_TIMEOUT` | No reply arrived within the request budget; local edits remain pending. |
| `PREFERENCES_DATA_INVALID` | Unsupported schema, invalid values or unsafe key conflicts; existing data is preserved. |
| Storage result codes | Storage is unavailable, fenced, conflicted or unconfirmed; the SDK retries while connected. |

Optional gamepad/touch input and local action edges are documented in
[Character controls](../docs/character-controls.md). Retain action names and saved
keyboard overrides when adopting that preset.

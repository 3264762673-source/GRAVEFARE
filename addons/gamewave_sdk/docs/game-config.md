# Let the owner adjust game settings

Use Game Config for bounded gameplay settings the owner can change without
republishing, such as a round time limit or checkpoint interval. The platform widget
supplies the owner editor; the SDK distributes applied values to the running game. Your game
chooses which settings exist and how they affect gameplay.

**Before starting:** complete [platform integration](integration.md). The hosted
backend must support Game Config. Values are public game data, not secrets.
This capability is independent of player saves.

## Start with the template example

The initialized `godot-session` project already demonstrates this flow:

| File | Responsibility |
| --- | --- |
| `manifest.json` | Declares title, notice history and checkpoint interval settings |
| `client/session_root.gd` | Watches changes, opts the server in and acknowledges application |
| `client/session_hud.gd` | Displays the configured title and notice count |
| `server/session_storage.gd` | Uses the configured checkpoint interval |

Open **Game menu > Game configuration** in the GameWave Web or native platform
widget as the authenticated owner. The game HUD does not need a parameters button,
an editor scene, an ownership check or editor polling. SDK session entry does not
mount an additional editor. A standalone advanced host without the platform widget
may explicitly use `GameConfigPanel`; this is not an ordinary game integration step.

First change the existing session title in that widget and check it
appears for another player. Then add your own setting by following the same path.
Do not add a second owner panel or implement your own platform ownership check.

## Declare and consume a setting

1. Add a field to `manifest.json:game_config`, using the template's declaration
   shape. Give it a unique key, readable label, type, safe default and bounds or
   allowed choices. Update the contract version when the definition changes.
2. On the server, create `GameParameters.watch(self)` and subscribe to
   `changed(GameConfigSnapshot)` before starting SessionServer with
   `"parameters": true`. Queue a copy of the snapshot; apply the values at a safe
   gameplay boundary and acknowledge with
   `server.parameters_applied(snapshot.revision)`. Handle a null snapshot when
   the view retires. The template's entry script is the complete example.
3. Use the same host-scoped view wherever a value is needed. For example, in the
   client HUD after its existing `parameters` view has been assigned:

   ```gdscript
   var title: String = parameters.get_value("session_title", "My game")
   ```

   Refresh presentation on `changed`. The getter reads runtime values, not an
   unsubmitted editor draft. Give game rules an explicit application boundary;
   do not change predicted movement settings without a compatible sync design.

Supported field types are number, integer, boolean, string and enum, with at
most 32 fields and a 64 KiB declaration. Keep scripts/resources out of settings.
Explain immediate effects, such as shortening a round below its elapsed time.

## Versions and failures

The server sends the first snapshot when it admits the player. If it does not
arrive, `GameSession` waits for admission confirmation before the SDK starts
its fallback timer. Parameter delivery does not delay gameplay readiness.

Configuration is shared by game ID and contract version. Republishing an
unchanged definition retains owner edits. A new contract version starts with its
defaults; old runtimes keep their original contract. A game without a declaration
has no owner editor. Editing a value within the existing contract needs no publish.

A save conflict requires reloading the current values. An unconfirmed save must
be resolved through the editor's Resolve save action instead of submitting it
again. Saving a setting and applying it in a runtime are separate results.
For owner-side CLI management, use `gamewave games config --help`.

The SDK retries the initial managed read only for transient connection/timeouts
and HTTP 429/500/502/503/504, up to three attempts within one total budget
(default 15 seconds, including backoff). Each attempt uses a monotonic deadline
(default five seconds); initialization work before dispatch cannot consume it.
Permission, disabled, fencing and malformed responses remain terminal. Exhausted
reads still fail startup; games do not need to add retry loops or use defaults.
Watch keeps its 30-second long-poll budget, and application acknowledgements are
not automatically retried by the request adapter. Stopping or replacing the
runtime reader cancels its requests and prevents late publication.

An editor HTTP 403 suspends automatic editor polling for the current identity,
game and release. Changing that scope probes again; an explicit refresh can
discover newly granted access. This does not stop players receiving applied
values through their GameParameters view.

## Check the result

Launch as an authenticated owner and as another player: only the owner should
see editing controls. Change a value and confirm the actual server rule or
client display changes, including for a player who joins later. A failed read
of declared configuration must remain visible as startup failure; do not silently
substitute defaults. Local direct preview uses defaults and does not verify
backend updates or ownership permissions.

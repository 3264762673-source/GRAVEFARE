# Set up and tune walking Bots

Use Godot 4.7.2. This walkthrough uses local mock accounts first. The same controller supports owner settings and platform accounts when you host the World.

In a direct hosted World, the add-on uses the platform-provided admission endpoint, including internal HTTP. The game does not need to supply an endpoint or credentials. MPS sets each account’s lease deadline.

If admission completes with an unknown or incomplete reply, the SDK checks the
original operation on servers that support confirmation. It does not submit
another admission. A confirmed Bot uses normal entry and departure cleanup;
games need no recovery callback. Failed account returns retry until the original
usable deadline, with a first return still attempted when natural expiry triggers
departure. Expiry alone does not confirm a save or successful return.

Bots follow the same delivery setting as the game. Projects using `gamewave_sdk/delivery/enabled=true` use SessionTransport for the Bot’s MoveSync handshake and movement input. The same controller also works with the default delivery setting.

## Add it to a game

1. Start in a fresh `godot-session` project with the Server Bots add-on installed. From the game root, create the editable First 3D starter:

   ```sh
   python3 addons/gamewave_sdk/tools/setup_first_3d.py --project .
   ```

   If your game already has a registered Player3D scene, use its scene, State and Controls in the controller instead of running the starter setup.
2. Append the four objects in [fields.json](../examples/configurable/fields.json) to the project's `manifest.json` → `game_config.fields` array. Keep the game's existing fields and use a new `contract_version` (for example, change the starter's `"1"` to `"2"`). Publishing a new contract starts it with its declared defaults. Later edits to values in the panel take effect without publishing again.
3. Copy the [example controller](../examples/configurable/population.gd.txt) to your server code:

   ```sh
   mkdir -p server/bots
   cp addons/gamewave_server_bots/examples/configurable/population.gd.txt server/bots/population.gd
   ```

4. In the **server branch** of `game/first_3d/main.gd`, immediately before the existing `server = ...start(self, options)` line, add:

   ```gdscript
		var population_path := "res://server/bots/population.gd"
		var bot_rules: Timer
		if ResourceLoader.exists("res://addons/gamewave_server_bots/server_bots.gd") and ResourceLoader.exists(population_path):
			bot_rules = load(population_path).new()
			add_child(bot_rules)
			options["parameters"] = true
   ```

   Immediately after `server.failed.connect(_failure)`, add:

   ```gdscript
		if bot_rules != null:
			server.listening.connect(bot_rules.start_on.bind(server))
   ```

   The controller subscribes before server startup so it receives the initial settings. For a game that already applies Game Config, have its existing settings handler apply all rules before acknowledging the revision once. In that integration remove the example's own watch and acknowledgement. Change `_walk()` in your copied controller to give the Bots your own gameplay.

5. Add `server/bots/*` to each client preset's exclusions and include the controller and add-on in the server preset.

## Run locally

Import the project and generate its simulation catalog. If a fresh cache reports a font or theme import error, repeat the import after the first pass finishes.

```sh
godot --headless --path . --editor --import --quit
godot --headless --path . --script res://addons/gamewave_sdk/simulation/editor/generate_catalog.gd
```

Start the server, then run the client command in a second terminal:

```sh
godot --headless --path . -- --server --local-direct --port=7654
godot --path . -- --local-direct --port=7654 --local-user-id=1001
```

Wait for **Ready**. With the defaults, the client shows **Players: 1** and then **Players: 3** after both Bots enter. Each walks for about two seconds and stops. The server prints `POPULATION_BOT_READY` for each. Press **Leave**, wait for the three-second grace period, then **Join** to see them fill the World again.

## Tune the same example

On a hosted World, the server uses platform Bot accounts. The game owner needs Bot borrowing permission and can edit these settings in **Game menu → Game configuration**. Each World applies the settings to its own population. Game Config values are visible to clients.

| Owner setting | Default | What happens in each World |
| --- | --- | --- |
| Enable automatic Bots | On | Off returns existing Bots and releases any borrow still completing. On starts a fresh wait and reuses the other settings. |
| Maximum Bots per World | 2 | Lowering the limit returns excess Bots. Raising it allows more to join while attendance is low. |
| Fill below this many human players | 2 | With one human present, the World can fill. When a second joins, the server returns the Bots. |
| Wait before filling (seconds) | 0 | Low attendance must persist for this long. Reaching the threshold cancels the wait. |

An empty World borrows zero Bots. When the last human leaves, the add-on's default three-second grace applies. The rules respond to admitted humans; a full World still needs a free seat to admit someone.

## Try three scenarios

- **Quiet World.** After both Bots join, start a second client with `--local-user-id=1002` and the count settles at two humans. When that client leaves, the server can fill again on the next population check.
- **Smaller crowd.** On a hosted World with one human and two Bots, set the maximum to 1 and save. The count settles at two. Turning the switch off then leaves just the human. Turn it back on and one Bot can join after the wait. Keep the same contract version when editing values.
- **Wait longer.** Set the delay to 15 seconds and the human threshold to 3. If a third human joins during the wait, the pending fill is cancelled. When attendance next falls below three, a new 15-second wait begins.

Local direct preview reads the manifest defaults on startup and uses two mock accounts. To try different defaults locally, edit them and restart the server. Live owner edits use the hosted platform panel. The installed public SDK guide at `addons/gamewave_sdk/docs/game-config.md` covers permissions, revisions and application status.

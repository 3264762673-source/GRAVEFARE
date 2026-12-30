# Automatic World release updates

A compatible hosting page can show a publication countdown, safely leave the
old session and reopen the new client in the **same World**. The platform owns
this operation: it starts the successor only after confirmed player saves,
Host completion and provider retirement. For an empty upgrade, compatible
servers record the final shared save as confirmed, failed or unknown, along
with the original error code and the SDK Storage close status. A timeout can
mean a write committed before its receipt arrived. The next version loads
committed progress and may be missing recent changes. Target readiness is
reported separately after startup.

The game must enable its [world persistence policy](world-persistence.md#choose-the-game-level-world-policy)
to use `games world-update` or `games world-recover`. The first command maintains
a healthy World; recovery restores a retired/failed World from committed Storage.
Games with the policy disabled use ordinary server replacement and account saves,
without a World-save migration.

## Game server

An accepted World drain closes admission and gives the current server until the
command deadline to finish saves. Losing a gameplay listener during this window
does not cancel the save. If signaling renewal returns `409 RUNTIME_NOT_READY`
before the command arrives, the SDK checks World control once within the
remaining renewal budget. A late reply to this extra check cannot start saving.
An independent periodic control poll keeps its own deadline. An established player connection can survive this
signaling interruption. An explicit fence or `401 RUNTIME_AUTH_INVALID` for the current World assignment
retires the server immediately, even with connected players or an outstanding
control poll. The original deadline includes fractional seconds and the UTC
offset supplied by the platform. Native Storage checks the write gate again
before sending queued mutations. A write already sent keeps its original
operation and attempt IDs for receipt confirmation.

Keep the normal `GameSession.start()` client. In the authoritative scene,
connect a synchronous freeze hook for game-owned NPC/economy simulation and,
when shared Storage writes exist, bind a final save callback:

```gdscript
func start_server() -> void:
    server = SessionServer.start(self, {
        "player_scene": preload("res://game/Player.tscn"),
        "save": save_campaign,
    })
    server.quiescing.connect(freeze_battle)

func freeze_battle() -> void:
    battle.freeze() # Game rule: stop NPCs and reject new economy actions.

func save_campaign(budget_ms: int) -> SdkResult:
    return await campaign.flush(budget_ms) # Game code returns confirmed Storage result.
```

`save` is optional for games without shared data; it takes a millisecond budget
and returns `SdkResult`. It runs after all player Visits have closed and before
the SDK seals remaining Storage/leaderboard work, so use `save` only for shared
World data—never for per-player `user_<account>` saves (those belong in
`save_player`, which runs while the departing player's Visit still holds save
authority). The SDK shares one invocation
between concurrent close attempts and rejects completions after server
retirement, runtime replacement or the drain deadline. Each callback receives a
20-second budget. If it is still running when the SDK observation budget expires,
its result remains unknown. The SDK never starts an overlapping callback.

During a negotiated empty upgrade the SDK freezes the first observation and
rejects new Storage and leaderboard writes before waiting for outstanding
receipts. The platform seals the source generation's writes when it
acknowledges the report. A late callback cannot replace that report.
A missing negotiated report returns `WORLD_FINAL_SAVE_REQUIRED`. A missing or
mismatched receipt returns `WORLD_DRAIN_ACK_INVALID` and prevents completion.
With an older platform or for other drains, the following retry rules apply.

A completed failure (including `OUTCOME_UNKNOWN`) is retained by default, so
existing callbacks are never silently replayed, even when an older backend wire
error already carries `retryable = true`. An integration must first opt in with
`SessionServer.start(self, {"save": save_campaign, "save_retryable": true})`.
Only then may a resumable flush implementation return an error with
`retryable = true` when repeating its **entire**
frozen save pipeline is safe: resolve unknown writes using the original
operation/attempt IDs, reuse captured intents, and do not repeat rewards or other
non-idempotent gameplay effects. The SDK then retries after at least one second,
within the original server drain deadline. An authority, conflict or contract
rejection cannot be made retryable by this hint. For example:

```gdscript
func save_campaign(budget_ms: int) -> SdkResult:
    var result: SdkResult = await campaign.flush(budget_ms)
    # Game-owned check: all unconfirmed intents remain available for safe resume.
    if not result.ok and campaign.can_resume_frozen_flush():
        result.error.retryable = true
    return result
```

After the shared callback succeeds, repeated SDK close attempts can confirm the
same pending Storage receipts; writes remain sealed and known failures remain
blocking. A single committed receipt does not confirm the rest of a game save.
The new option is optional and defaults to `false`; non-boolean values are
rejected with `WORLD_SAVE_INVALID`. Ordinary game code needs no additional setting. The retained advanced Runtime hook
`bind_world_shared_save(save)` keeps its one-argument signature, including
existing subclass overrides; only SDK lifecycle assembly enables wrapper resume.
`WORLD_SAVE_OWNER_RETIRED` or `RUNTIME_TRANSPORT_RETIRED` keeps a retired owner
blocked, and `WORLD_DRAIN_DEADLINE` stops confirmation after the original drain
budget, including when it expires during the final Storage close after ACK.
The writer rechecks the active drain operation and runtime epoch immediately
before publishing; an earlier save or ACK is not authority to finish a retired
or expired operation. Legacy direct finish calls without an active managed drain
retain their old behavior. These errors never authorize reopening writes or
successful exit.
Already published packages retain their embedded SDK and need a new package to
receive this behavior. Do not start new gameplay or retry an unknown write with
a new operation or key.
It is separate from `MatchGame.save`, which remains the assigned Match contract.

`quiescing` fires before departing player capture. The SDK freezes its own
character/input graph and retires synchronized typed entities first. Stop
game-owned simulation synchronously in the signal handler; perform asynchronous
persistence in `save`. If a game using typed simulation needs a final entity
snapshot during `quiescing` or `save`, capture it from `EntitySync.state_retired`
(or before `quiescing`) rather than calling `SessionServer.entity_state()`, which
returns `null` once entities are retired. Preserve existing
Storage namespaces and game schemas across releases: the default World and its
saved data carry over to the new release ([Saved values outlive
releases](world-persistence.md#saved-values-outlive-releases)). See [player and world
persistence](world-persistence.md) and [Storage](storage.md).

## Publisher and hosting prerequisites

The platform and hosting page must support the World update protocol. The owner
requests an update for an exact runtime ID/epoch and a fixed published target
using the CLI `games world-update` command (see its `--help`). This is opt-in:
ordinary publication alone does not evict servers. A game publication pipeline
can issue the request automatically after its verified release is published.
Serialize publication through READY before activating another release for the
same game; the operation freezes runtime artifacts but does not lock the client
catalog. The first contract supports a non-routed public World with unchanged maps;
routed Worlds, topology changes and transfer-enabled runtimes are refused.

The server advertises support only after SessionServer binds its shared-close
barrier. A legacy server needs a one-time normal restart to adopt this SDK.
The Web bridge accepts update messages only from its accepted parent origin,
launch channel and current game/release. It calls `GameSession.leave()` and
reports a sanitized result. Applications must tolerate the session becoming
retired; use `is_instance_valid(session)` before accessing a stored Node.

The page follows the backend operation through COUNTDOWN, SAVING, STARTING and
READY. Only READY authorizes loading the exact target client/epoch; a local
leave reply alone cannot establish server retirement. Unresolved or terminal failed saves require
operator inspection; transient observation retries do not prove confirmation. This feature does not promise uninterrupted combat or
migrate incompatible save schemas automatically.

## Retired failed Worlds

A physically released FAILED/DRAINED instance uses the owner's separate
`games world-recover` operation. It freezes the observed runtime, epoch and
revision and resumes the same World from committed Storage values. Unknown final
saves require explicit owner acknowledgement and may lose unsaved progress.
Recovery cannot run against a merely expired lease or a pending provider release.
It retains failure evidence and creates a new epoch; old runtime and player
credentials cannot write or join that generation. This does not reset saves,
confirm an unknown write, or migrate game-owned schemas. The normal SDK save
barrier above remains required for a healthy World update.

For opt-in personal save handoff between incompatible releases, see
[player save upgrades](player-save-upgrades.md). Storage namespace isolation and
reward settlement are separate from a whole-World release update.

### Waiting for an account successor

During automatic account entry the SDK honors a bounded server retry hint only
for an already STARTING, save-fenced successor. The retry remains inside the
original entry deadline; occupied Worlds, unconfirmed saves and network failures
retain normal backoff. Older services without this optional hint remain compatible.

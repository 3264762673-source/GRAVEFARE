# Results and failures

For ordinary games, use SessionResult for session lifecycle and the typed
Storage/leaderboard results returned by GamePlayer. These are distinct result
families; do not assume a shared `.data` wrapper or `.error.code` on SessionResult.

```gdscript
var ended: SessionResult = await session.leave().wait_for_result()
if ended == null:
    return # Observer cancellation has no terminal result.
if not ended.ok:
    push_error(ended.code + ": " + ended.message())

var loaded: SdkStorageResult = await player.get_store("progress").get_entry()
if not loaded.ok:
    push_error(loaded.error.code)
elif loaded.record != null and loaded.record.found:
    decode_game_progress(loaded.record.value)
```

SessionResult exposes `.ok`, `.code`, `.details`, `.message()` and `.retryable`;
SessionOperation represents pending work; wait_for_result returns null after
observer cancellation. Cancellation does not undo a dispatched remote operation. `GameSessionContext` is a detached
identity/diagnostic view, not an authorization credential. GameConfigSnapshot and
Player data records also remain public typed values even if their implementation
files live in the platform addon. See [the gameplay API](../README.md).

## Build a result yourself

Some game hooks must return an `SdkResult`, for example the `save` option of
`SessionServer.start` (server side, in the file that starts the server). `server`, `_key()` and
`_state()` below are your own server and game code:

```gdscript
func save_shared_state(_budget_ms: int) -> SdkResult:
    var written: SdkStorageResult = await server.storage().get_store("world_progress").set_entry(_key(), _state())
    if not written.ok:
        return SdkResult.new(written.status_code, written.error) # the error is copied
    return SdkResult.new() # success: status 200, no error
```

| Constructor | Result |
| --- | --- |
| `SdkResult.new()` | Success (`status_code` 200, `error == null`) |
| `SdkResult.new(status, SdkError.new(code, message, details))` | Failure; `ok` is false exactly when `error` is set. `details` is optional and copied |
| `SdkDataResult.new(payload, status, error)` | The same with a Dictionary `payload` in `.data`; `SdkDataResult.success(payload)` and `SdkDataResult.failure(code, message)` are shorter |
| `SdkError.new(code, message, details)` | The error value; all three arguments are optional |

`save` must return an `SdkResult`, otherwise the drain reports `WORLD_SAVE_RESULT_INVALID`, and a
failed result makes the drain fail. Typed Storage results (`SdkStorageResult`) extend
`SdkDataResult` and are built by the SDK: read them, do not construct them.

## Troubleshoot by symptom

Start with the returned code and message. Record the operation, elapsed time,
SDK versions and any request ID provided by diagnostics. Never include tokens or
credentials. An error category alone does not establish the underlying cause.

| Symptom | Check first | Next action |
| --- | --- | --- |
| `start()` returns null | Player scene/configuration and SDK startup log; client `GameSession.last_start_error()` | Correct configuration before trying again |
| Connected, but input does nothing | `session.is_ready()`, current Character, Typed model/catalog and Player3D entry, suspended controls | Wait for readiness; keep one input owner; use the [3D example](first-3d-game.md) to isolate setup |
| Ready, but no visible player | `appearance_failed`, `profile_unavailable`, current Character and asset host/CORS | Fix the reported appearance failure; do not respawn repeatedly to retry downloads |
| Local works, hosted fails | Matching client/server release, game binding, transport and host diagnostics | Test hosted admission separately; a local fixture does not prove it |
| `WORLD_PREPARE_FAILED` | `result.message()` and `result.details.cause.code` | Preserve the game hook cause; use the Storage startup availability table |
| `WORLD_PREPARE_TIMEOUT` / `WORLD_PREPARE_RESULT_INVALID` | Hook deadline / return type | Return SessionResult within the budget; late success cannot reopen startup |
| `RECOVERY_DEADLINE_MISSED` during entry | Client startup frame gaps and request timing | Initial regional reads retry up to three times after significant local stalls; split heavy resource warmup across frames. If entry still fails, show the error and offer a fresh join after cleanup |
| Save cannot be read | Storage setup, login/access and the read error | Show unavailable; do not overwrite unread data with defaults |
| Every Storage call fails with `INVALID_ARGUMENT` "Unified launch configuration must select an absolute CLI executable path" | The file at `platform_sdk/gamewave_cli_path` (default `~/.local/bin/gamewave_cli`) | Install the CLI there or set `gamewave_cli_path` to its absolute path; see [Storage setup](storage.md#setup) |
| Write returns `OUTCOME_UNKNOWN` | `error.details.operation_id`: the id you stored for an earlier unknown write (the pending write was returned and your request was not sent), or a new one | Use its documented `resolve_write`; do not award/increment again. See [After an unknown write outcome](storage.md#after-an-unknown-write-outcome) for the receipt shapes |
| Leave fails or returns no result | SessionResult or observer cancellation | Show departure unconfirmed; local cleanup is not remote save confirmation |
| Start-round reply succeeds, arena is not playable | `session.rooms.run_ready` | Keep gameplay disabled until ready; do not issue repeated Start requests |
| Return accepted, lobby is not usable | `session.rooms.return_completed` | Wait for actual return or surface its failure |

`retryable` describes the result, not permission to replay every business action.
For an uncertain write, confirm the original operation. For a terminal session,
explicitly leave/clean it up before a user-requested fresh join. Do not add an
infinite retry loop or hide the original error behind a loading screen.

HTTP timeout/cancellation cleanup does not wait for a native background HTTP
worker. Requests still need game-loop progress, so synchronous resource warmup
can consume an entry budget. The SDK may retry initial regional reads up to three times
after local gaps of at least one second; it does not retry World entry commands
or writes through this policy, and the overall startup deadline still applies.
Existing games need a rebuilt release containing the updated SDK.

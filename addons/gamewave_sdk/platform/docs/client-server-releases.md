# Client and server releases

Use `GameSession` and `SessionServer` normally. Games do not compare release IDs
or implement platform retries. A running World retains its own server release
when a new client is published; public promotion does not replace that process.

World entry requires the same immutable client and server release until a
verified game RPC compatibility contract exists. Platform wire protocol versions,
manifest hashes and version labels alone do not prove compatibility. The backend
and SDK refuse a mismatch before gameplay with `WORLD_CLIENT_RELEASE_MISMATCH`.
The error supplies `refresh_after_world_update`: wait for the owner to finish the
World update, then refresh to load its client. Repeatedly retrying the same loaded
build cannot repair the mismatch. Same-release players can reconnect to the
original runtime after publication, subject to ordinary identity and epoch fences.

Owners update healthy public Worlds through the saved drain operation. Retired
FAILED/DRAINED Worlds have a separate explicit recovery operation that preserves
committed Storage keys and starts a new epoch. Unconfirmed final saves require an
owner acknowledgement and can lose unsaved progress. This operation neither
resets saves nor migrates game-owned schemas. Games still own save-format
migration when their schema changes.

Debug displays the loaded client and actual server separately. Missing optional
version diagnostics are shown as unreported. Open Match rooms retain their frozen
server policy; this World admission guard does not change Match lifecycle rules.

Advanced adapters supplying `game_id`/`release_id` to `world.enter` retain that
binding during response acceptance. Explicitly assigned World sessions with a
loaded release also check the grant's authoritative `release_id` before transport
preparation. Optional `server_version` diagnostics cannot replace missing identity.
Ordinary `GameSession` callers and the registered template need no changes.

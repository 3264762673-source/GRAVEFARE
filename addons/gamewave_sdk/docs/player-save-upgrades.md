# Continue a personal save after updating the client

This optional contract keeps old players on their original runtime while an
updated player moves to a new, incompatible server. It requires backend player
upgrades, isolated Storage and durable reward bridging. The ordinary client
caller remains `GameSession.start()`; the SDK resolves the authenticated account,
waits for its source save and enters the authorized new World. It does not ask
the game to coordinate Visits, replace the transport, reload another player or
copy a live shared simulation.
When an authenticated handoff replaces a previously selected World, retries use
the successor identity without retaining the predecessor's epoch or wake intent.

## Configure a new storage boundary

In the target project's `project.godot`, set:

```ini
[gamewave]
storage_namespace="campaign_v2"
```

Declare the same namespace in `manifest.json` under `world.storage`. The
publisher supplies exact predecessor release IDs and server PCK SHA-256 hashes,
personal store/key-prefix pairs, and any declared settlement outboxes. The
backend freezes this declaration with the release. A runtime credential can
access its own frozen namespace only; a request header cannot select another.
Old projects that omit the declaration retain their game/channel Storage.
The SDK accepts namespace verification only from a successful response with the
supported Storage protocol. A rejected probe never authorizes a later write;
retrying verifies the boundary again before dispatching a mutation.

A minimal manifest fragment for a legacy predecessor looks like this. Replace
`r_previous` and the all-zero digest with the immutable predecessor's actual
release and server artifact hash; use your game's existing store/field names.

```json
{
  "world": {
    "storage": {
      "namespace": "campaign_v2",
      "sources": [{
        "namespace": "",
        "release_id": "r_previous",
        "server_pck_sha256": "0000000000000000000000000000000000000000000000000000000000000000"
      }],
      "player_stores": [{"store": "profiles", "key_prefix": "user_"}],
      "reward_outboxes": [{
        "store": "campaign", "key_prefix": "battle_",
        "phase_field": "phase", "ready_value": "settling",
        "rewards_field": "rewards", "acknowledged_field": "paid",
        "epoch_field": "completed_epoch"
      }]
    }
  }
}
```

Omit `reward_outboxes` when the predecessor has no pending settlement protocol.
The target game must restore every declared personal store. Use a new namespace
for an incompatible shared-data schema; changing only the World ID is insufficient.

The SDK verifies the backend namespace before its first write. Missing or
mismatched support returns `STORAGE_NAMESPACE_UNSUPPORTED`; it never falls back
to legacy data. Deploy all backend writers and compatible host entry first,
then publish the opted-in game. This also applies to native clients. No source
server/client SDK replacement is required for an already supported confirmed
departure hook.

Games own schema conversion. The target reader must accept the declared source
profile and preserve every confirmed field and settlement marker. Restore errors
for an imported account must fail preparation; they must not create a default
character. Shared buildings, ownership and live combat remain in the predecessor
namespace/World. A new namespace has its own shared campaign; no live map is
cloned or merged.

## Read provenance and deliver predecessor rewards

The platform validates the frozen predecessor and copies the required personal
records before authorizing target admission. Games restore and validate their
profile schema through the existing account Store read; no separate migration
provenance request is required on the gameplay entry path. Missing source records
or conflicting target records block the platform handoff before entry.
For delayed predecessor rewards, use `reward.migration`, the account-bound context
already included in the delivery callback below; do not fetch it again.

The game registers its own durable-credit callback once after starting its
server:

```gdscript
# Server-only script or dedicated-server branch (see session.md)
var server: Node = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, {"player_scene": player_scene})
server.storage().configure_migration_rewards(_apply_confirmed_import)
```

The game supplies `_apply_confirmed_import(reward: StorageMigrationReward) ->
SdkResult`. This callback owns the profile schema and currency rules:

1. Use `reward.migration`, the account-bound context supplied with offline delivery; validate the source store/key, round and
   game-owned `value` before interpreting it.
2. Apply credit with the existing Storage CAS update. Persist a marker for
   `(source_namespace, source_key, source_epoch)` in the same account record.
   Imported markers cover rewards credited before departure but whose old
   outbox acknowledgement was lost. Keep the new campaign's markers separate.
3. Return success only after a confirmed record contains that marker. A replay
   with an existing marker succeeds without adding currency. A missing record,
   unknown result or malformed profile fails; never overwrite it with defaults.

The SDK discovers predecessor outboxes and retries the callback. The backend
first atomically saves the immutable account entitlement and acknowledges only
that account in the old outbox. Thus an offline migrated player cannot block
other players' settlement. The backend issues a five-minute opaque delivery capability bound to the immutable
reward/account and the current World assignment. Only a World belonging to the
latest target root can claim it. The SDK confirms delivery after the callback's
success and never acknowledges fields mutated by a callback. Old unbound
confirmation requests are rejected without consuming the entitlement. A crash between profile commit and delivery confirmation safely retries
the same entitlement. Closing/reconfiguring the Storage owner fences late
acknowledgements. A page cursor advances only after every item has a successful
callback and durable confirmation. A failed item retains the current page without blocking its other valid accounts.
Failure retries the current page; game credit
transforms must remain idempotent. These are server-only calls, not a client
currency API.

Apply the additive authorization schema and upgrade every backend node before
enabling migration routes. Keep those routes disabled during mixed backend
versions: old binaries cannot enforce Visit-bound reads. The SQL guard rejects
old unbound confirmation writes. The updated SDK rejects old envelopes without
an account-bound capability/context; pending rewards remain available for a
supported retry. Ordinary Storage, exact-release entry and old non-isolated
games retain their existing contracts.

## Failure and acceptance

`PLAYER_UPGRADE_SAVE_PENDING` preserves the operation for retry. Missing source
save confirmation, active private matches, conflicting target saves and invalid
source contracts block handoff. The archived source profile becomes read-only
only in the same transaction that creates the target copy. Its committed write
receipts remain recoverable; expiry or timeout is never a successful save.

The contract supports explicitly declared game/account stores. World-scoped
`world.*` records require a separate migration contract and are not silently
copied. Outboxes use the platform settlement-outbox v1 wire schema and at most 128 records per declared prefix.
The broker preserves the game's state except for the declared account-paid flag.

Test an old server/player continuing while another account saves and starts a
new native client. Verify confirmed progress, late source writes, dropped
responses, old/new campaign isolation, offline rewards, duplicate settlement,
second upgrades and same-version reentry. Local-direct, model or HTTP-only checks
do not establish hosted/desktop launcher acceptance.

## Explicit client compatibility

The default admission rule remains an exact immutable release match. A publisher
can declare `world.compatible_servers` only after testing both the RPC contract
and saved/shared-state semantics against the exact old server PCK digest. The
backend freezes that assertion on admission. SDK and native host accept its
attestation only for the loaded game/client and actual runtime release, physical
World and epoch. Release labels, SDK versions and diagnostics never substitute
for that proof. Missing, malformed or stale proofs keep the mismatch rejection.
A compatible client stays in its existing World; it does not start an import.
Mount Blade's schema/RPC-incompatible pair uses the import flow instead.

An isolated server advertises `world_player_upgrade_v1` only after its save
lifecycle is configured. The backend withholds gameplay grants until that
capability belongs to the current runtime epoch. Old releases with no storage
plan retain their existing namespace and admission behavior.

Controlled native entry accepts the game's optional World transfer lifecycle
flag during initial UDP World admission. The account upgrade remains a host-owned
profile operation; it does not grant a generic HTTP or transfer-ticket proxy.
Actual unsupported native transfer operations still fail explicitly.

## Upgrade failures

`PLAYER_UPGRADE_UNSUPPORTED` means the required handoff protocol is unavailable;
retry with a supported host/backend. `PLAYER_UPGRADE_RESPONSE_INVALID` and
`PLAYER_MIGRATION_CONTEXT_INVALID` reject malformed or incorrectly bound receipts;
retain the original save and report the failure instead of starting fresh.
`WORLD_PROFILE_INVALID` rejects invalid account history or World metadata before
entry. A controlled `HOST_OPERATION_NOT_ALLOWED` rejects unsupported request
scope, transport or fields; it never opens a general network proxy.


`WORLD_VISIT_REQUIRED` means an isolated migration query has no current verified
Visit. Use the SDK-owned persistence preparation path; do not manufacture a Visit
ID or read another account's receipt. `STORAGE_MIGRATION_UNSUPPORTED` means the
backend cannot serve this optional migration contract. Keep pending progress and
rewards intact until a supported backend/consumer is available; ordinary Storage
remains independent and no unbound migration fallback is permitted.

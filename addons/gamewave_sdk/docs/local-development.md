# Local gameplay with remote platform APIs

Use CLI `dev` to run the game's existing `GameSession.start()` and
`SessionServer.start()` callers against one local game server. Platform identity,
profile queries and authorized Storage/Leaderboard operations still use the
remote environment selected by CLI login. CLI help owns command syntax and
configuration; games do not need a second set of combat or networking rules.

Native clients connect through the existing local ENet transport. Browser clients
use WebRTC to the local native server; CLI hosts the page and relays Flat SDP/ICE
signaling. Browser platform requests can use the CLI's same-origin byte proxy;
the normal SDK protocol still owns every remote API path and response decoder.
Use matching project and SDK versions on client/server.

## Client environment labels

The optional `platform_sdk/environment` project setting supplies a deployment
label for telemetry. An explicit launch environment, including one supplied
by the Web bridge or a controlled native host, takes precedence. Region
continues to describe matchmaking or placement only. Direct loopback and local
development runs default to `local`. Hosted or remote games without an explicit
label omit it instead of guessing from the region or a placeholder URL.
Within the 16-tag limit, a deployment label and an anonymous observer ID
take priority when present. Other accepted tags fill the remaining slots in
merge order. Client errors keep the labels present at capture time.
The label is observational and grants no access. Existing games need no code
changes. Rebuild the client with the updated SDK to change its emitted tags.

## Host initialization

This is a host/tooling contract, not ordinary gameplay code. The host privately
supplies the selected account's upstream identity to the normal Platform entry:

```gdscript
var identity := await Platform.provide_identity(access_token, {
    "game_id": configured_game_id,
    "client_instance_id": process_instance_id,
})
if identity.ok:
    identity = await Platform.ensure_identity()
if not identity.ok:
    # Report this failure and stop startup; do not invent a local authenticated user.
    return
```

`ensure_identity()` performs only the shared Auth exchange. It does not select a
published release/region, initialize a Lobby socket, allocate a server or request
connection grants. Normal platform initialization uses the same Auth operation,
and normal credential renewal remains active. Failed or cancelled authentication
cannot publish a successful local entry. `provide_identity()` alone only supplies
the credential; it is not proof of authentication.

Explicit debug `--local-direct --local-platform` selects the existing local game
entry after this identity is available. Release Web development additionally
requires the CLI bootstrap to register the validated launch with
`platform/runtime/local_development.gd` after establishing platform identity.
Registration binds the loopback host, game, run nonce, principal, client instance
and session generation. Before supplying admission identity it synchronously
reads the existing Web Host status and snapshot, verifies their revision and
registered binding, and denies unavailable, retiring or rebound hosts even if
the SDK Auth cache has not observed them yet. Same-binding Host renewal remains
valid. Expired, retired or replaced sessions cannot provide
local admission identity. Invalid registration returns `DEV_LOCAL_AUTH_INVALID`;
missing or retired authorization returns `LOCAL_ENTRY_DISABLED`. Command-line
arguments and project settings alone do not authorize a release client. The entry uses the remote principal and
client incarnation for its local admission request, then follows the ordinary
MoveSync gameplay readiness checks. `--local-direct` alone retains the existing
offline fixture behavior and numeric local-user arguments.

The local identity is a development fixture, not production server-side client
authentication or a remote Runtime assignment. In the single-account local run,
`GamePlayer.get_profile()` reads the authenticated account's actual remote
profile through the normal SDK protocol. It refuses other accounts rather than
returning their appearance or silently substituting a default profile.

CLI 临时账号测试允许多个玩家共享本地服务端。CLI 使用开发者登录创建和校验
临时账号，各客户端分别调用正常身份初始化和续期，再由 SDK 读取自己的 Profile。
宿主将经过格式校验的角色快照按账号写入本次运行的私有文件；显式 debug
`--local-direct --local-platform --character-profiles=FILE` 下，服务端
`GamePlayer.get_profile()` 读取对应账号的快照。账号缺失、资料无效或 Runtime 已退出
均明确失败，分别返回 `PROFILE_UNAVAILABLE`、`PROFILE_INVALID` 或 `PROFILE_RETIRED`。
快照在客户端启动时读取，远端换装后重新启动 dev 更新；临时账号自身的有效期不会自动延长。
未指定快照文件时保留上述单账号读取行为；托管 Runtime 不使用本地快照。
普通游戏仍调用现有 GameSession、SessionServer 和 GamePlayer，无需处理凭证或文件。

## What this validates

Validate authoritative movement, combat, skills, damage, death, game entities and
same-server synchronization. The local game connection does not construct MPS
connection grants, Runtime bindings or World Visits. MPS control-plane protocol
changes are handled by the normal SDK; CLI does not maintain another copy.

Cloud game allocation, World Visit admission, cross-shard migration, dedicated
RoomRun and production Runtime authority are outside this dev acceptance scope.
Runtime-only configuration APIs require that authority; the unmanaged runtime
retains its existing manifest configuration defaults.
Games that require such startup contexts need a thin local gameplay entry using
the same game rules; an unsupported remote lifecycle operation must not be
reported as successful. Ordinary game code continues using GameSession,
SessionServer and GamePlayer.

Remote platform calls retain their normal permissions and real effects. Cloud
Storage requires a registered game and developer authority; this workflow does
not register/publish a game or provide save isolation. A draft game is not an
isolated copy of existing keys. Local gameplay success does not establish cloud
lifecycle, public TURN or deployed multiplayer acceptance.

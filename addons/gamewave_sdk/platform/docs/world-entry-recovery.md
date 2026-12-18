# Resume a pending World entry

Ordinary games keep their existing `GameSession.start(host, {"player_scene": Player})`
caller and readiness/failure handlers. No game-side heartbeat, reconnect loop or
new option is required. Rebuild the client with this SDK to receive the behavior;
an already published client does not change when SDK source is merged.

Default World entry uses a fixed ninety-second window shared by World metadata
resolution and runtime readiness. Readiness uses only the remaining time, so the
existing backend-owned startup replacement can complete after a slow first
attempt. Progress never renews the deadline or issues an extra grant. Control
recovery retains its own remaining thirty-second budget, including a resumed
client whose initial entry window has elapsed; the total GameSession startup
deadline still applies. An
explicit `grant_timeout_seconds` or selected runtime epoch keeps its previous
readiness deadline. Assigned sessions and admitted connections are unchanged.

Before admission, a client waiting for its World runtime can stop processing
frames for a long interval. When processing resumes after at least ten seconds,
the SDK retires the stale readiness request before its local deadline can finish
the entry. It restores authorized lobby control, re-enters the same World and
then requests fresh connection material. This does not classify the server as
failed or choose another shard. An explicitly selected runtime epoch stays pinned.

The original entry owns recovery, with at most three control-recovery rounds and
up to thirty seconds per round. The overall GameSession startup deadline still
applies. Existing connection, identity and membership checks remain authoritative.
Expired identity or denied authorization can still require user action.

This handling applies only to an owned, pending World readiness wait. It does not
restart an admitted connection, an assigned Match or an active room transfer.
Changing identity, cancelling entry or exhausting recovery prevents another round.
An advanced caller supplying `grant_timeout_seconds` retains its explicit deadline
instead of receiving this processing-gap recovery.

Keep gameplay disabled until the session reports ready. If the SDK reports a
terminal failure, show its error and complete `leave()` before starting a fresh
session. Do not turn a failure into a hidden infinite retry loop. The
[gameplay session guide](../../docs/session.md) provides the complete
minimal caller and departure handling.

A processing gap is an observation, not proof of why a WebView stopped polling.
Native process-suspension tests cover the SDK ordering boundary; they do not
establish browser throttling, production network or TURN behavior.

## Control service node replacement

An established World retains gameplay while the SDK reconnects the control
socket and confirms the current World snapshot. Transient connection or snapshot
failures can start another attempt within a 30-second monotonic retry window;
the final configured backoff is reused. Each in-flight request retains its own
timeout, so the window bounds new attempts rather than total completion time.
A transient 503 does not renew identity. A confirmed 403 or unsupported response
stops recovery; only a 401 may use the existing credential renewal path. Leaving,
shutdown and identity/provider/World replacement still fence late callbacks.
No additional game call, setting or retry loop is needed. Already exported game
clients need a rebuild with this SDK revision to acquire the behavior.

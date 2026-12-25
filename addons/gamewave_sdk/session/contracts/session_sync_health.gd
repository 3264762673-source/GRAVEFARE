## Detached snapshot of synchronization health. It is diagnostic state, not a
## session lifecycle state and never authorizes gameplay input.
class_name SessionSyncHealth
extends RefCounted

## Health state, the same value as [method GameSession.sync_health]: [code]HEALTHY[/code], [code]STALLED[/code], [code]PAUSED[/code] (legitimate map/room transitions), [code]RECOVERING[/code] (transport recovery or a known reliable byte-channel hole) or [code]UNKNOWN[/code] (before READY, without a sync stream, or after leaving READY).
var state := "UNKNOWN"
## Name of the active movement synchronization mode (as reported by the sync runtime); empty when there is none.
var mode := ""
## Last authority tick this client observed; [code]-1[/code] when none.
var authority_tick := -1
## Milliseconds since this client last observed the authority tick advance.
## Legitimate pauses reset the window and are not authority state age.
var progress_age_ms := -1
## Outstanding explicitly submitted Controls: only an advancing authority ACK
## renews this age. -1 means that no applicable input watch is active.
## @experimental: Typed simulation diagnostic; legacy MoveSync behavior is unchanged.
var input_progress_age_ms := -1
## The opt-in owner display guard is holding because owner State and input ACK
## both stopped advancing. The guard watches both streams for fresh progress.
var owner_dual_stall_held := false
## Last health sample's cause while STALLED: authority, input, or
## authority_and_input. Empty for every other health state.
## @experimental: Typed simulation diagnostic; legacy MoveSync behavior is unchanged.
var stall_reason := ""
## A current typed owner reached its bounded prediction frontier, or its
## checkpoint is outside that history window, and needs newer authority. This does not change readiness or mean transport failure.
## @experimental: Typed simulation diagnostic; legacy MoveSync behavior is unchanged.
var prediction_exhausted := false
## Configured stall threshold in seconds: how long the authority tick may stay unchanged before the state becomes [code]STALLED[/code] (the [code]sync_stall_seconds[/code] start option, default 3.0). It is not the time already stalled; see [member progress_age_ms].
var stall_seconds := 0.0
## Whether the session was READY when the sample was taken ([method GameSession.is_ready]).
var ready := false
## Whether connection recovery or a known reliable byte-channel recovery was active.
var recovering := false
## Reason for a [code]PAUSED[/code] state; empty in every other state.
var pause_reason := ""

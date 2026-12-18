# Vendored Netfox

GameWave SDK maintainers own the bundled Netfox upgrade and compatibility work.
Consumers install and version **only `gamewave_sdk`**; these directories are not
separate packages or releases.

- Upstream: https://github.com/foxssake/netfox
- Embedded downstream plugin version: **1.35.7**, in both plugin.cfg files.
- Original source import: upstream **v1.35.3**, commit
  `c7fc6ea52b4e9087c980d9ca1f8c3826e3a6caa4`. The downstream version was
  incremented for GameWave patches; it is not an upstream v1.35.7 tag.
- License: MIT; the original notices remain in `netfox/LICENSE`
  and `netfox.internals/LICENSE`.
- Import baseline: the Netfox tree recorded in GameWave SDK commit
  `a98f129f6ba9e821bc83458f6d4305d1357184b3`. This is a downstream baseline,
  not a claim that the vendor tree is byte-identical to an upstream tag.
- This migration changes hard-coded resource paths from `addons/netfox/` and
  `addons/netfox.internals/` to this directory. It does not change setting keys,
  class names, Autoload names or synchronization behavior.

For upgrades, compare against the recorded downstream baseline and upstream tag,
review retained GameWave patches, preserve licenses, then run import/export and
multiplayer acceptance through the main SDK. Update this provenance record and
ship one new GameWave SDK version. Never publish a separate vendored Netfox zip.

## Rollback SDK policy boundary

The dictionary history matches the original upstream source. The history
transmitter retains its pre-policy downstream implementation, including the
existing mixed-transport dispatcher, authenticated input forwarding, connected
peer checks and AOI acknowledgement retirement. It has no SDK publication,
receipt-validation or confirmation extension hooks.

MoveSync installs its indexed property histories and transmitter before the
rollback synchronizer enters the tree. The SDK transmitter directly overrides
the existing state-send and full/diff receive entries, reusing netfox's encoders,
property configuration and router adaptation. It owns coalescing, confirmation,
expiry rejection and reliable recovery. Compare those copied native entry and
encoding steps on netfox upgrades; this is still an internal compatibility
dependency, not a new game integration API. Other clock, interpolation and
lifecycle patches remain separate from this restoration.

## Typed MoveSync compatibility

The typed-specific changes to `network-time.gd` and
`rollback/network-rollback.gd` have been removed. Their bytes match the
pre-typed downstream baseline (`e2135c4e`); other pre-existing GameWave vendor
patches remain. This is not a claim of byte identity with upstream netfox.

`../move_sync/move_sync_prediction.gd` keeps its tested property histories,
recorder and input acknowledgements. Its replay bound uses the existing
`NetworkRollback.history_limit`, with no separate six-tick prediction cap. The native rollback window
runs unchanged. Its existing `after_loop` signal triggers the adapter's bounded
retained replay using the existing recorder and rollback dispatcher. No retained
signals, range extension or native cursor writes are added to netfox. Prediction
still composes netfox components; it does not use `RollbackSynchronizer` as a
complete replacement for the typed protocol.

`../move_sync/move_sync_clock_recovery.gd` installs frame/sync/panic hooks while
any MoveSync session is active (Typed, Snapshot, or native rollback through
`move_sync_rollback_rpc.gd`). It reanchors the existing clock and scheduling
fields together, before native stall handling, and on the next frame repairs the
tick-only reset of netfox's stall branch when a stall landed after its hook. That
repair relies on netfox advancing `_tick` and `_next_tick_time` together. These private fields are a pinned
compatibility dependency because this netfox version exposes no public atomic
reanchor operation. The adapter neither replaces scripts nor owns another clock;
retirement disconnects every hook. Review this dependency on netfox upgrades.

Keep `run_move_sync_prediction_test.py` (including mutation checks),
`run_typed_clock_map_test.py --mutation-check`, `run_stall_clock_repro.py --stall-mode delay`
(real two-process stalls in all three MoveSync paths), and real exported browser
stall/rejoin acceptance.
The scheduler model now separates native dispatch from retained replay; model
success alone does not establish engine or browser behavior.

### Detached owner presentation

The vendored `netfox/tick-interpolator.gd` exposes `sample_state(f)` for adapters
whose canonical State is separate from the displayed node. Native `_interpolate`
and detached sampling share one implementation. `set_state_pair(from, to)` accepts a canonical adapter's immutable completed
replay interval, and `clear_state()` retires it without changing field mapping.
Existing `push_state()` calls retain ordinary consecutive-tick interpolation.
Typed MoveSync uses this path rather than maintaining another field sampler.


The optional `corrected_previous` argument to `set_state_pair` is the new
replay's replacement for the old target at exactly the same tick. Configured
position fields accumulate only that replacement error. `sample_state` accepts
an optional correction weight from the adapter's existing frame elapsed time;
it limits moving error consumption to half the intrinsic frame displacement.
Stationary intervals consume the exponential correction without that movement
cap. Reset/teleport/clear and missing overlap discard the error. Native recording
has no correction fields by default and retains its existing behavior. Rotation,
discrete State and simulation properties are not modified by this position view.

## Clock patch boundary

The Netfox synchronizer and clock helpers are restored to their pre-sampling-repair
implementation, preserving the separate removal of the duplicate peer observer.
No wrapper or new base class is added inside the vendor directory. The SDK's
`../move_sync/move_sync_time_synchronizer.gd` inherits that existing script and
owns sampling, restart generations, numeric validation, feasibility filtering
and the complete clock/metric correction transaction. Its pong and legacy
initial-reply handlers override the existing RPCs with identical wire declarations;
ping replies and the legacy request responder remain inherited. These copied
private entries are a pinned compatibility dependency: reconcile them on vendor
upgrades. The vendor scheduler constructor is restored; its tick loop and
unrelated downstream instrumentation are preserved.

The registered World template selects the SDK adapter. A current CLI also
configures the standard synchronizer Autoload and SDK editor plugin during SDK
installation and updates; games do not run a separate migration command. The SDK
editor setup preserves SDK selection if the Netfox plugin re-registers its
standard path. Custom synchronizer registrations are not replaced. Direct
users of the original Netfox script keep its original behavior; they must select
or inherit the SDK adapter to opt into SDK policy.

SDK-owned connection replacement retires the client clock before the transport
releases the old peer. The sampler does not carry a second
connection-replacement observer. Its existing stop/start generation check
still retires sleeping loops, including immediate restarts. The SDK
sampling fixes below still validate the connection that owns each reply.

The SDK synchronizer installs its monotonic stepping clock in the existing
NetworkTime during Autoload entry, before game startup. This needs no additional
Autoload or per-project migration. The vendor synchronizer and clock helpers
retain their pre-sampling-repair behavior; the scheduler constructor is restored
without removing unrelated downstream instrumentation.

The scheduler's tick loop and rollback dispatch remain unchanged. The clock
sampling repair now lives entirely in `../move_sync/move_sync_time_synchronizer.gd`.
It uses internal monotonic clocks, immutable raw probe endpoints, residual
raw-to-server mapping correction and reciprocal RTT weights. Malformed remote
timestamps, including finite extremes outside the 100-year numeric envelope,
are discarded before they reach the sample buffer. Weighted arithmetic and the
final correction are validated before publishing clock or metrics. The public
SystemClock and SteppingClock raw methods retain Unix-epoch behavior; only SDK
instances use monotonic raw time. Stop retires samples, IDs are not reused on
restart, and callbacks require the current connected peer. Bootstrap uses those
same numbered ping/pong probes with retry; uncorrelated legacy initial replies
cannot modify a new client. The server retains its legacy initial responder.
Start/stop reset exposed metrics to zero until a new measurement. Remote endpoints
must be nonnegative and ordered, while negative mappings remain valid. RPC names,
annotations, arguments and relative remote timestamps remain unchanged, so old
and new peers interoperate. Old clients still retain their old local estimator.

This is a focused sampling repair, not restoration of the previously withdrawn
finite-state recovery/metrics patch. The SDK adapter remains responsible for
finite scheduling-origin recovery. Run `run_typed_clock_map_test.py
--mutation-check`, `run_clock_initial_rpc_test.py` for real ENet restart/late-reply
and legacy-responder checks, mixed old/new clock-peer checks, and actual ENet/WebRTC
acceptance when modifying this boundary. See the shipped
[clock measurement limitations](../docs/simulation-advanced.md#clock-measurement-limitations).

The fixed-step clock also exposes a read-only due-tick diagnostic for the
monitoring observer. It reads the existing scheduling deadline and does not
alter clock advancement, catch-up limits, recalibration or simulation callbacks.

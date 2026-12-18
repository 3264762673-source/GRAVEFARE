# Snapshot Interpolation and Smoothing Strategy

This strategy is the common Snapshot Interpolation approach for network synchronization. It has two stages:

1. `snapshot_buffer.gd` buffers state ordered by authoritative tick and interpolates continuously at a delayed render tick, according to the 2D/3D state type.
2. `exponential_smoother.gd` uses a frame-rate-independent exponential weight so the visual node keeps following the sampled result and absorbs jitter from discrete snapshots and small corrections.

## Default behavior

- Keeps at most 24 snapshots.
- Rejects duplicate, stale and out-of-order ticks.
- Deep-copies written state so later caller changes do not alter the history.
- Initialization must pass the server's authoritative simulation rate `tick_rate` (ticks per second, a finite positive number). There is no implicit 30Hz default.
- Debug and release builds both validate at runtime. An invalid rate raises an error and disables the buffer; it does not fall back to 30Hz or a minimum positive value.
- The default render delay is `clamp(rtt_ms * tick_rate / 1000.0 + 6, 6, 24)` ticks. A negative RTT is treated as 0.
- Outside the history range, sampling clamps to the earliest or latest state. It does not extrapolate.
- If the history is empty, either neighboring frame lacks the entity, or the entity state is not a Dictionary, the caller's `fallback` is returned (`{}` is allowed). The fallback is only a return value and never takes part in interpolation.
- If the entity exists in both frames and `generation` differs, the following state is returned directly. For example, with a previous frame at tick 10 and a following frame at tick 20, sampling tick 11 shows the following frame. It does not interpolate between generations and does not wait until tick 20. Sampling exactly tick 10 still shows that frame.
- `position`, `global_position`, `velocity` and `scale` use `Vector2.lerp()` or
  `Vector3.lerp()` according to the actual type.
- `rotation` and `global_rotation` support Node2D float angles and Node3D Vector3 Euler
  angles. Each component uses `lerp_angle()` along the shortest angular path. The older
  `heading`, `pitch` and `bank` fields behave the same way.
- `quaternion` uses `Quaternion.slerp()` on normalized values. A zero-length or
  non-finite quaternion never reaches node properties.
- `basis` / `global_basis` interpolate rotation and scale together through
  `Transform3D.interpolate_with()`. `transform` / `global_transform` use
  `interpolate_with()` of `Transform2D` or `Transform3D` according to the actual type,
  covering origin, rotation and scale.
- If previous is non-finite, the two frames have different types, or a Basis/Transform
  has a zero-length axis, a negative determinant, shear or another case that cannot be
  decomposed safely, the interpolation primitive is not called and the finite following
  authoritative value is kept. This can cause one snap, but it never makes the matrix
  decomposition fail or produces a wrong intermediate scale.
- If a float, Vector, Quaternion, Basis or Transform in following contains NaN/Inf (or is
  a zero-length Quaternion), that field is removed from the sampled result, so the
  application does not write it to a node. The exact-tick and generation-switch paths
  apply the same cleanup. Unrecognized discrete metadata still takes the following value.
- The visual follow weight is `1 - exp(-delta_seconds * response_rate)`, so a given response rate does not depend on the render frame rate.

## Usage example

```gdscript
const SnapshotBuffer = preload(
    "res://addons/gamewave_sdk/interpolation/snapshot_interpolation/snapshot_buffer.gd"
)
const ExponentialSmoother = preload(
    "res://addons/gamewave_sdk/interpolation/snapshot_interpolation/exponential_smoother.gd"
)

var interpolation: GameWaveSnapshotInterpolationBuffer

# server_tick_rate comes from the server handshake or shared configuration; pass 60.0 when the server runs at 60Hz.
func configure_interpolation(server_tick_rate: float) -> bool:
    interpolation = SnapshotBuffer.new(server_tick_rate)
    return interpolation.is_configured()

func receive_snapshot(server_tick: int, states: Dictionary) -> void:
    interpolation.push(server_tick, states)

func render_remote(
    model: Node3D,
    entity_key: String,
    fallback: Dictionary,
    network_tick: float,
    tick_fraction: float,
    rtt_ms: float,
    delta: float,
) -> void:
    var pose := interpolation.sample_for_clock(
        entity_key,
        network_tick,
        tick_fraction,
        rtt_ms,
        fallback,
    )
    if pose.is_empty():
        model.visible = false
        return
    model.visible = true
    model.position = ExponentialSmoother.smooth_vector3(
        model.position,
        pose.position,
        delta,
        12.0,
    )
    var target_rotation := Quaternion.from_euler(
        Vector3(pose.pitch, -pose.heading, pose.bank)
    )
    model.quaternion = ExponentialSmoother.smooth_quaternion(
        model.quaternion,
        target_rotation,
        delta,
        12.0,
    )
```

Call `configure_interpolation()` and check its return value before the first frame arrives and before rendering. If it fails, fix the configuration and create the buffer again. The `states` of each snapshot is the set of entities in that frame. A missing key means the entity does not exist in that frame, so the caller must restore full state from incremental snapshots first. When an entity is destroyed or leaves the AOI, pass `{}` to hide the model; to keep the current picture, pass the currently displayed state. The SDK does not decide entity lifetime.

A higher `response_rate` makes the visual node approach the sampled state faster. The example value `12` can be tuned to the game's feel. The response rate and the simulation tick rate are independent parameters.

## Tick rate contract and migration

The constructor is `SnapshotBuffer.new(tick_rate, max_history_frames = 24, minimum_delay_ticks = 6.0, maximum_delay_ticks = 24.0)`. The server snapshot tick, the client `network_tick` and `tick_fraction` must belong to the same authoritative simulation clock. `tick_rate` is neither the render FPS nor the snapshot send rate. The SDK does not negotiate the rate; the caller gets the same value from the handshake or shared configuration. Create the buffer again when switching rooms or changing the tick rate, so history from different clocks is never mixed.

A 100ms RTT adds 2, 3 and 6 ticks at 20, 30 and 60Hz. With the default base buffer of 6 ticks, the delay becomes 8, 9 and 12 ticks. The minimum and maximum delay are still in ticks: 6 ticks is 200ms at 30Hz and 100ms at 60Hz. To keep the same delay in milliseconds across rates, the caller should configure the bounds as `seconds * tick_rate`.

The old `SnapshotBuffer.new()` becomes `SnapshotBuffer.new(server_tick_rate)`; the old `new(3)` (capacity of 3 frames) becomes `new(server_tick_rate, 3)`. The former `rtt_delay_factor` parameter and `rtt_delay_ticks_per_ms` property are removed; they are computed from `tick_rate / 1000.0`.

### Invalid configuration

`0`, negative numbers, `NAN` and positive or negative infinity are all rejected explicitly, without relying on `assert()`. A GDScript constructor cannot return a failure value, so `new()` still returns an instance, but it calls `push_error()` and `is_configured()` is `false`:

- `tick_rate` is `0.0` (the unconfigured marker, not a usable rate). `push()` returns `false` and the history stays empty.
- `sample()` and `sample_for_clock()` return the caller's `fallback` directly and do not interpolate.
- `interpolation_delay_ticks()` and `target_tick()` return `NAN` as an explicit failure signal. When calling these numeric APIs directly, check `is_configured()` first or apply `is_finite()` to the result; prefer `sample_for_clock()` for rendering. `sample()` also returns the fallback when it receives a non-finite tick.
- `tick_rate` is read-only; any direct assignment raises an error and keeps the original value. Changing the rate or fixing an invalid configuration requires creating the buffer again. `clear()` only empties the history and does not change the configuration state.

## Local test

Run from the SDK root:

```bash
godot --headless --path . --script res://examples/godot/tests/move_sync/snapshot_interpolation_test.gd
```

The invalid-configuration and read-only-property cases in the test print the expected `push_error`. Judge a pass by the final check result and the process exit code; the expected rejections are not silent skips.

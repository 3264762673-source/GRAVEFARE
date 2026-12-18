# GameWave Interpolation and Smoothing

This directory holds interpolation and smoothing strategies that can be chosen independently. Each strategy lives in its own subdirectory so that the clock assumptions, buffering rules and visual parameters of different games do not couple to each other.

## Available strategies

| Subdirectory | Description |
| --- | --- |
| `snapshot_interpolation/` | Standard Snapshot Interpolation: an authoritative snapshot time buffer plus frame-rate-independent exponential smoothing. |

## Boundaries

- This directory only handles render sampling and visual follow-up after authoritative state arrives.
- Network protocol, snapshot transport, client prediction and rollback are not part of this directory.
- Strategies do not depend on Autoloads, `NetworkTime` or scene nodes directly. The caller passes in ticks, RTT, frame delta and state.
- A new strategy goes into a new sibling subdirectory, which records its clock unit, state format, default parameters and suitable scenarios.

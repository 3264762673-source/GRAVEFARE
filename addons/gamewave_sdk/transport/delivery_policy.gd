## Configurable bounded delivery over native ENet or WebRTC packets.
## New policies capture gamewave_sdk/delivery project defaults. Explicit field
## assignments override those defaults; configure copies the resolved policy.
class_name DeliveryPolicy
extends RefCounted

## Delivery guarantees selected by the caller.
enum Mode {
	## No acknowledgements or retransmission cache.
	UNRELIABLE,
	## Selective asynchronous batch acknowledgements and bounded retransmission.
	WINDOW_ACK,
	## Native ordered delivery, with bounded receive repair after bilateral support
	## negotiation. No window expiry or silent eviction of ordered messages.
	RELIABLE,
}

## Per-channel send codec. Receivers support all codecs in this wire revision.
enum Compression {
	## Resolve from the transport setting at registration (Zstd by default).
	INHERIT = -1,
	## Send uncompressed bytes.
	NONE = 0,
	## Use FastLZ when it reduces the complete message size.
	FASTLZ = 1,
	## Use Zstd when it reduces the complete message size.
	ZSTD = 2,
}

## Explicit per-channel override; INHERIT captures the transport default on registration.
var compression: Compression = Compression.INHERIT
# Internal framing allowance on an engine-owned policy copy; not application capacity.
var _message_framing_bytes := 0
# Internal opt-in for independently usable, replaceable snapshots on WebRTC.
var _pace_latest_snapshots := false

## Delivery mode. WINDOW_ACK does not guarantee delivery after expiration.
var mode: Mode = int(ProjectSettings.get_setting("gamewave_sdk/delivery/mode", Mode.WINDOW_ACK)) as Mode
## Maximum local age of an outgoing batch and an incomplete incoming batch.
var time_window_ms: int = int(ProjectSettings.get_setting("gamewave_sdk/delivery/time_window_ms", 1500))
## Retain only the latest N batch sequence numbers per peer and stream.
var batch_window: int = int(ProjectSettings.get_setting("gamewave_sdk/delivery/batch_window", 32))
## Minimum no-feedback retransmission interval. Selective repairs follow feedback scheduling.
## New batches never wait for an ACK.
var retry_ms: int = int(ProjectSettings.get_setting("gamewave_sdk/delivery/retry_ms", 200))
## Wait before reporting an observed incomplete batch, allowing short packet reordering.
var reorder_grace_ms: int = int(ProjectSettings.get_setting("gamewave_sdk/delivery/reorder_grace_ms", 50))
## Reserved compatibility setting; unobserved sequence gaps never request repair.
var reorder_batches: int = int(ProjectSettings.get_setting("gamewave_sdk/delivery/reorder_batches", 3))
## Bounded event-driven ACK scheduling and observed-hole reorder waiting, enabled by default.
## This does not change credit, data lifetime, wire format or native transport settings.
var adaptive_feedback: bool = bool(ProjectSettings.get_setting("gamewave_sdk/delivery/adaptive_feedback", true))
## Maximum application payload before compression and after decompression; defaults to 256 KiB.
var max_message_bytes: int = int(ProjectSettings.get_setting("gamewave_sdk/delivery/max_message_bytes", 262144))
## Maximum unacknowledged framed bytes per peer across window-ACK streams.
## Defaults to gamewave_sdk/delivery/max_inflight_bytes, or 1048576 (1 MiB) when unset.
var max_inflight_bytes: int = int(ProjectSettings.get_setting("gamewave_sdk/delivery/max_inflight_bytes", 1048576))
## Maximum observable WebRTC queued bytes before staging more packets in the SDK.
var native_buffer_bytes: int = int(ProjectSettings.get_setting("gamewave_sdk/delivery/native_buffer_bytes", 2700))
## Optional fixed per-peer framed-byte rate. Zero disables shaping (default).
## Positive configured stream rates share the smallest limit on their peer.
var bytes_per_second: int = int(ProjectSettings.get_setting("gamewave_sdk/delivery/bytes_per_second", 0))

## Validate configuration before changing a live stream.
func is_valid() -> bool:
	return compression in [Compression.INHERIT, Compression.NONE, Compression.FASTLZ, Compression.ZSTD] \
		and _message_framing_bytes in [0, 5] and mode in [Mode.UNRELIABLE, Mode.WINDOW_ACK, Mode.RELIABLE] and time_window_ms >= 50 and time_window_ms <= 30000 \
		and batch_window >= 1 and batch_window <= 256 and retry_ms >= 20 and retry_ms <= time_window_ms \
		and reorder_grace_ms >= 0 and reorder_grace_ms <= time_window_ms and reorder_batches >= 1 and reorder_batches <= 256 \
		and max_message_bytes >= 1 and max_message_bytes <= 262144 \
		and max_inflight_bytes >= 900 and max_inflight_bytes <= 1048576 \
		and native_buffer_bytes >= 900 and native_buffer_bytes <= 262144 \
		and (bytes_per_second == 0 or (bytes_per_second >= 900 and bytes_per_second <= 4194304))

## Return an owned configuration snapshot; later caller edits never change a live stream.
func copy() -> DeliveryPolicy:
	var result := DeliveryPolicy.new()
	result.compression = compression; result._message_framing_bytes = _message_framing_bytes
	result.mode = mode; result.time_window_ms = time_window_ms; result.batch_window = batch_window
	result.adaptive_feedback = adaptive_feedback
	result._pace_latest_snapshots = _pace_latest_snapshots
	result.retry_ms = retry_ms; result.reorder_grace_ms = reorder_grace_ms
	result.reorder_batches = reorder_batches; result.max_message_bytes = max_message_bytes
	result.max_inflight_bytes = max_inflight_bytes
	result.bytes_per_second = bytes_per_second; result.native_buffer_bytes = native_buffer_bytes
	return result

## Compare resolved policy values without allowing later caller mutation to alter registration.
func equivalent(other: DeliveryPolicy) -> bool:
	return other != null and compression == other.compression and mode == other.mode and time_window_ms == other.time_window_ms \
		and batch_window == other.batch_window and retry_ms == other.retry_ms \
		and reorder_grace_ms == other.reorder_grace_ms and reorder_batches == other.reorder_batches \
		and adaptive_feedback == other.adaptive_feedback and max_message_bytes == other.max_message_bytes \
		and max_inflight_bytes == other.max_inflight_bytes and native_buffer_bytes == other.native_buffer_bytes \
		and bytes_per_second == other.bytes_per_second and _pace_latest_snapshots == other._pace_latest_snapshots

# Internal wire ceiling includes only the fixed message envelope, never decompressed expansion.
func _wire_message_limit() -> int:
	return max_message_bytes + _message_framing_bytes

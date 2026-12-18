extends SceneTree
# Optional game-owned example. Run with --script from an initialized SDK project.
# Cache configured base values; apply current buffs at the point of use.

class Definition extends RefCounted:
	var kind: StringName
	var base_speed: float
	func _init(value: StringName, speed: float) -> void:
		kind = value
		base_speed = speed

class StaticMetadata extends RefCounted:
	var _base_speeds: Dictionary[StringName, float] = {}

	# Call when a complete configuration is accepted. Failed replacement leaves
	# the previous configuration intact; values are detached scalar snapshots.
	func replace(definitions: Array[Definition]) -> bool:
		var next: Dictionary[StringName, float] = {}
		for definition: Definition in definitions:
			if definition == null or definition.kind == &"" or next.has(definition.kind): return false
			if not is_finite(definition.base_speed) or definition.base_speed < 0.0: return false
			next[definition.kind] = definition.base_speed
		_base_speeds = next
		return true

	# NAN explicitly means absent/invalid. The caller must check is_finite
	# before using this result; there is no guessed speed for unknown content.
	func speed(kind: StringName, current_multiplier: float) -> float:
		if not _base_speeds.has(kind) or not is_finite(current_multiplier) or current_multiplier < 0.0: return NAN
		var value := _base_speeds[kind] * current_multiplier
		return value if is_finite(value) else NAN

	func size() -> int:
		return _base_speeds.size()

var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		printerr("STATIC_METADATA_FAILURE ", label)

func run() -> void:
	var bullet := Definition.new(&"bullet", 600.0)
	var ion := Definition.new(&"ion", 300.0)
	var metadata := StaticMetadata.new()
	check(metadata.replace([bullet, ion]), "accept complete configuration")
	check(metadata.size() == 2, "bounded by configured kinds")
	check(metadata.speed(&"bullet", 1.0) == 600.0, "ordinary speed")
	check(metadata.speed(&"bullet", 2.0) == 1200.0, "current buff applies immediately")
	check(metadata.speed(&"bullet", 1.0) == 600.0, "expired buff is not cached")
	check(metadata.speed(&"ion", 2.0) == 600.0, "weapon change selects its own base")
	check(metadata.speed(&"ion", 0.0) == 0.0, "zero multiplier is explicit")
	for index in range(1000):
		check(is_nan(metadata.speed(StringName("unknown_%d" % index), 1.0)), "unknown kind stays absent")
	check(metadata.size() == 2, "unknown queries cannot grow the cache")
	bullet.base_speed = 900.0
	check(metadata.speed(&"bullet", 1.0) == 600.0, "input mutation does not change the snapshot")
	check(metadata.replace([bullet, ion]) and metadata.speed(&"bullet", 2.0) == 1800.0, "explicit rebuild adopts new configuration")
	check(not metadata.replace([ion, ion]) and metadata.size() == 2, "duplicate configuration is atomic")
	for invalid: Definition in [null, Definition.new(&"", 1.0), Definition.new(&"bad", -1.0), Definition.new(&"bad", NAN), Definition.new(&"bad", INF)]:
		check(not metadata.replace([ion, invalid]) and metadata.speed(&"bullet", 1.0) == 900.0, "invalid configuration leaves old values intact")
	for multiplier: float in [-1.0, NAN, INF]:
		check(is_nan(metadata.speed(&"bullet", multiplier)), "invalid modifier is explicit")
	check(is_nan(metadata.speed(&"bullet", 1.7e308)), "overflow is explicit")
	var other := StaticMetadata.new()
	check(other.replace([Definition.new(&"bullet", 10.0)]) and metadata.speed(&"bullet", 1.0) == 900.0, "instances own independent snapshots")
	check(metadata.replace([ion]) and is_nan(metadata.speed(&"bullet", 1.0)), "replacement removes old kinds")
	check(metadata.replace([]) and metadata.size() == 0, "empty configuration clears the cache")
	print("STATIC_METADATA_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

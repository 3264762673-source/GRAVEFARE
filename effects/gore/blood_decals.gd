class_name GoreDecals
extends MultiMeshInstance3D
## Surface-aligned blood splats and pools drawn from one MultiMesh (the Compatibility
## renderer has no Decal). Ring buffer: when full, the oldest entry is overwritten.
## Custom data per instance: r = atlas cell, g = brightness, b = reveal (0..1), a = birth time
## on this node's clock (D54: the residue material erodes entries older than `lifetime`).

## Atlas cells (blood_splats.png, 4 x 2): 0-3 round splats, 4-5 directional sprays
## (travel direction along +U), 6 drip (drips run along +U), 7 pool.
const CELL_POOL := 7

## Distance from the surface along its normal (design: about 1 cm).
@export var surface_offset: float = 0.01
## Extra per-slot offset spread so overlapping splats do not z-fight.
@export var offset_spread: float = 0.006
## Pools sit slightly lower than splats so splats draw on top of them.
@export var pool_offset: float = 0.006
## Seconds a splat takes to spread to full size after landing.
@export var reveal_seconds: float = 0.1
## D54: seconds a splat or pool stays before it erodes away (0 = forever). GoreFX sets it from
## the effect quality (low quality halves it).
@export var lifetime: float = 0.0

var _capacity: int = 0
var _next: int = 0
var _used: int = 0
var _time: float = 0.0
var _generation: PackedInt32Array
var _birth: PackedFloat32Array
var _pending: Array[Dictionary] = []
var _anim: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


## Some static collision proxies stand proud of the visible instrument.
## A quad attached to the proxy would float in front of its moving parts.
static func is_protected_surface(body: Object) -> bool:
	return body is StaticBody3D and body.is_in_group(&"residue_exempt")


func _ready() -> void:
	if multimesh == null:
		multimesh = MultiMesh.new()
	multimesh.custom_aabb = AABB(Vector3(-1000, -200, -1000), Vector3(2000, 400, 2000))
	set_process(false)


## Number of splats and pools currently kept.
func count() -> int:
	if lifetime <= 0.0:
		return _used
	var live: int = 0
	for i: int in _used:
		if _time - _birth[i] < lifetime:
			live += 1
	return live


## D54: residue lifetime in seconds (0 = forever); pushed to the material as `lifetime`.
func set_lifetime(seconds: float) -> void:
	lifetime = maxf(seconds, 0.0)
	var mat: ShaderMaterial = material_override as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter(&"lifetime", lifetime if lifetime > 0.0 else 1.0e9)
		mat.set_shader_parameter(&"fade_seconds", clampf(lifetime * 0.1, 0.5, 4.0))


func capacity() -> int:
	return _capacity


## Reallocates the ring buffer (drops everything that was placed).
func set_capacity(value: int) -> void:
	value = maxi(value, 0)
	if value == _capacity:
		return
	_capacity = value
	multimesh.instance_count = 0
	multimesh.use_custom_data = true
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.instance_count = value
	_generation.resize(value)
	_generation.fill(0)
	_birth.resize(value)
	_birth.fill(-1.0e9)
	clear()


## Removes every splat and pool (and anything still scheduled).
func clear() -> void:
	_next = 0
	_used = 0
	_pending.clear()
	_anim.clear()
	if multimesh != null and multimesh.instance_count > 0:
		multimesh.visible_instance_count = 0
	set_process(false)


## Places a splat. along: travel direction (projected on the surface); zero = random spin.
## delay: game seconds before it appears (flight time of the spray).
func add_splat(position: Vector3, normal: Vector3, size_m: float, cell: int,
		along: Vector3 = Vector3.ZERO, delay: float = 0.0, shade: float = 1.0) -> void:
	if _capacity <= 0 or size_m <= 0.01:
		return
	if delay > 0.0:
		_pending.append({"t": _time + delay, "p": position, "n": normal, "s": size_m,
			"c": cell, "a": along, "h": shade})
		set_process(true)
		return
	_place(position, normal, size_m, cell, along, shade, reveal_seconds, 0.55, false)


## Places a pool that spreads from 30 % to full size over grow_seconds.
func add_pool(position: Vector3, normal: Vector3, size_m: float, grow_seconds: float,
		shade: float = 1.0) -> void:
	if _capacity <= 0:
		return
	_place(position, normal, size_m, CELL_POOL, Vector3.ZERO, shade, maxf(grow_seconds, 0.05), 0.3, true)


func _place(position: Vector3, normal: Vector3, size_m: float, cell: int, along: Vector3,
		shade: float, seconds: float, start_scale: float, is_pool: bool) -> void:
	var slot: int = _next
	_next = (_next + 1) % _capacity
	_used = mini(_used + 1, _capacity)
	_generation[slot] += 1
	var n: Vector3 = normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var basis: Basis = _surface_basis(n, along)
	var lift: float = pool_offset if is_pool else surface_offset + offset_spread * float(slot % 7) / 6.0
	var origin: Vector3 = position + n * lift
	_birth[slot] = _time
	multimesh.set_instance_transform(slot, Transform3D(basis.scaled_local(Vector3(size_m * start_scale, 1.0, size_m * start_scale)), origin))
	multimesh.set_instance_custom_data(slot, Color(float(cell), shade, 0.0, _time))
	multimesh.visible_instance_count = _used
	_anim.append({"slot": slot, "gen": _generation[slot], "t0": _time, "dur": seconds,
		"basis": basis, "origin": origin, "size": size_m, "from": start_scale, "cell": cell,
		"shade": shade, "pool": is_pool})
	set_process(true)


func _surface_basis(n: Vector3, along: Vector3) -> Basis:
	var t: Vector3 = along - n * along.dot(n)
	if t.length_squared() < 0.0001:
		var ref: Vector3 = Vector3.UP if absf(n.y) < 0.9 else Vector3.BACK
		t = ref.cross(n).normalized().rotated(n, _rng.randf() * TAU)
	else:
		t = t.normalized().rotated(n, _rng.randf_range(-0.25, 0.25))
	var z: Vector3 = t.cross(n).normalized()
	return Basis(t, n, z)


func _process(delta: float) -> void:
	_time += delta
	if not _pending.is_empty():
		var i: int = 0
		while i < _pending.size():
			var p: Dictionary = _pending[i]
			var due: float = p["t"]
			if due <= _time:
				_pending.remove_at(i)
				_place(p["p"], p["n"], p["s"], p["c"], p["a"], p["h"], reveal_seconds, 0.55, false)
			else:
				i += 1
	var j: int = 0
	while j < _anim.size():
		var a: Dictionary = _anim[j]
		var slot: int = a["slot"]
		var gen: int = a["gen"]
		if slot >= _capacity or _generation[slot] != gen:
			_anim.remove_at(j)
			continue
		var dur: float = a["dur"]
		var t0: float = a["t0"]
		var k: float = clampf((_time - t0) / dur, 0.0, 1.0)
		var eased: float = 1.0 - pow(1.0 - k, 3.0)
		var from: float = a["from"]
		var scale_now: float = lerpf(from, 1.0, eased)
		var size_m: float = a["size"]
		var basis: Basis = a["basis"]
		var origin: Vector3 = a["origin"]
		multimesh.set_instance_transform(slot, Transform3D(basis.scaled_local(Vector3(size_m * scale_now, 1.0, size_m * scale_now)), origin))
		var cell: int = a["cell"]
		var shade: float = a["shade"]
		multimesh.set_instance_custom_data(slot, Color(float(cell), shade, minf(1.0, eased * 1.2), _birth[slot]))
		if k >= 1.0:
			_anim.remove_at(j)
		else:
			j += 1
	var mat: ShaderMaterial = material_override as ShaderMaterial
	if mat != null and lifetime > 0.0:
		mat.set_shader_parameter(&"now", _time)
	# With a lifetime the clock keeps running while residue is shown (the material erodes it).
	if _pending.is_empty() and _anim.is_empty() and (lifetime <= 0.0 or _used == 0):
		set_process(false)

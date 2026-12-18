extends Node
## A game-owned 30 Hz combat loop, independent of MoveSync's network tick.
const Model := preload("top_down_model.gd")
const Target := preload("top_down_target.gd")
const TARGET := preload("TopDownTarget.tscn")
const INTERVAL := 1.0 / 30.0
class ShotClock extends RefCounted:
	var reference: EntityRef
	var remaining: float = 0.0
var server: SessionServer
var _running := false
var _generation := 0
var _elapsed := 0.0
var _target: EntityRef
var _spawning := false
var _clocks: Dictionary[String, ShotClock] = {}
var combat_ticks := 0
var accepted_hits := 0

func start(authority: SessionServer) -> void:
	stop()
	server = authority
	_running = true

func stop() -> void:
	_running = false
	_generation += 1
	_elapsed = 0.0
	_clocks.clear()
	if _target != null and is_instance_valid(server): server.despawn(_target)
	_target = null
	_spawning = false

func _physics_process(delta: float) -> void:
	if not _running or not is_instance_valid(server): return
	_elapsed += delta
	while _elapsed >= INTERVAL:
		_elapsed -= INTERVAL
		_tick()

func _tick() -> void:
	combat_ticks += 1
	if _target == null and not _spawning: _spawn_target()
	var victim := server.entity_state(_target) as Target.State if _target != null else null
	if _target != null and victim == null: _target = null
	var present: Dictionary[String, bool] = {}
	for player: GamePlayer in server.players():
		present[player.id] = true
		var character := server.character(player)
		var binding := EntitySync.find_on(character) if character != null else null
		var state := server.entity_state(binding.reference) as Model.State if binding != null else null
		if state == null: continue
		var clock: ShotClock = _clocks.get(player.id)
		# State copying can call game code. Refresh after that boundary, then
		# reuse this detached value only for the callback-free clock update.
		var clock_reference := binding.reference
		if clock == null or not clock.reference.equals(clock_reference):
			clock = ShotClock.new()
			clock.reference = clock_reference
			_clocks[player.id] = clock
		clock.remaining = maxf(0.0, clock.remaining - INTERVAL)
		if not state.fire_held or clock.remaining > 0.0 or victim == null: continue
		clock.remaining = 0.25
		# Game geometry: a segment/circle test, not a Godot physics body/query.
		var end := state.position + state.aim * 400.0
		if Geometry2D.get_closest_point_to_segment(victim.position, state.position, end).distance_squared_to(victim.position) > 16.0 * 16.0: continue
		_damage(_target, _generation)
	for account: String in _clocks.keys():
		if not present.has(account): _clocks.erase(account)

func _spawn_target() -> void:
	_spawning = true
	var generation := _generation
	var authority := server
	var state := Target.State.new()
	state.position = Vector2(320, 150)
	var result := await authority.spawn("main", TARGET, state).wait_for_result()
	if generation != _generation or not _running:
		if result.ok and is_instance_valid(authority): authority.despawn(result.entity)
		return
	_spawning = false
	if result.ok: _target = result.entity
	else: push_warning(result.code + ": " + result.message())

func _damage(target: EntityRef, generation: int) -> void:
	var result := await server.command(target, Target.Damage.new()).wait_for_result()
	if generation != _generation or not _running: return
	if result.ok: accepted_hits += 1
	elif result.code != "SYNC_ENTITY_STALE": push_warning(result.code + ": " + result.message())

func _exit_tree() -> void:
	stop()

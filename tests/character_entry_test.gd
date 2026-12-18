extends SceneTree
const Fixture := preload("player_fixture.gd")
## Bounded entry and presentation failure behavior, without transport timing.
class TestCharacter extends Player3D:
	var activations := 0
	var applied := false
	func _entry_motion_ready() -> bool: return applied
	func _activate_entry_motion() -> bool:
		activations += 1
		applied = true
		return true

class TestRuntime extends Node:
	var removals := 0
	func remove_player(_peer: int, code: String, _reason: String) -> void:
		assert(code == "CHARACTER_ENTRY_TIMEOUT")
		removals += 1

func _initialize() -> void: run.call_deferred()
func run() -> void:
	var actor := Fixture.create(TestCharacter.new()) as TestCharacter
	root.add_child(actor)
	actor._entry.enabled = true
	actor._entry.phase = CharacterEntry.Phase.LOADING
	actor.applied = false
	actor._entry._started = Time.get_ticks_msec() - 100
	actor.profile_status = "ready"
	actor.set_process(false)
	actor._entry.set_process(false)
	var key := CharacterEntry.appearance_key(actor.description)
	actor._entry.confirm("stale appearance", false)
	actor._entry.confirm(key, true)
	assert(actor.activations == 0 and not actor.is_gameplay_ready())
	assert(not actor.has_method("_move_tick") and not actor.applied)
	assert(actor.play_action("gw:punch") == ERR_UNAVAILABLE)
	actor._entry.confirm(key, false)
	actor._entry.confirm(key, false)
	assert(actor.activations == 1)
	var runtime := TestRuntime.new()
	root.add_child(runtime)
	actor._entry._server_step(runtime)
	assert(actor.is_gameplay_ready() and runtime.removals == 0)
	actor._entry.loaded(CharacterDescription.default_avatar())
	actor._entry.confirm(key, false)
	assert(actor.activations == 1 and actor.is_gameplay_ready())
	actor.free()
	var expired := Fixture.create(TestCharacter.new()) as TestCharacter
	root.add_child(expired)
	expired._entry.enabled = true
	expired._entry.phase = CharacterEntry.Phase.LOADING
	expired.profile_status = "ready"
	expired._entry._started = Time.get_ticks_msec() - ceili(expired.entry_timeout_seconds * 1000.0) - 1
	expired._entry.confirm(CharacterEntry.appearance_key(expired.description), false)
	assert(expired.activations == 0)
	expired._entry._server_step(runtime)
	expired._entry.confirm(key, false)
	assert(expired.activations == 0 and runtime.removals == 1 and not expired.is_gameplay_ready())
	expired.free()
	runtime.free()
	var visual := Character.new()
	visual.defer_entry_fallback = true
	root.add_child(visual)
	var successes: Array[bool] = []
	visual.loaded.connect(func(_d: CharacterDescription) -> void: successes.append(true))
	assert(await visual.load_description(null) != OK)
	assert(visual._view is CharacterLoadingView and successes.is_empty())
	visual.install_entry_fallback()
	assert(visual._view is CharacterLoadingView and visual.socket("RightHand") == null and successes.is_empty())
	var old := visual._view
	visual.install_entry_fallback()
	assert(visual._view == old and visual.socket("RightHand") == null and successes.is_empty())
	var invalid := CharacterDescription.from_wire({"kind":"factory", "model_id":"missing", "parameters":{}})
	assert(await visual.load_description(invalid) != OK and visual._view == old)
	var selected := CharacterDescription.from_wire({"kind":"factory","model_id":"gw.tank.v1","parameters":{"body_color":"ff0000"}})
	assert(await visual.load_description(selected) == OK)
	assert(successes.size() == 1 and visual._view != old)
	visual.queue_free()
	await process_frame
	print("CHARACTER_ENTRY_PASS failure fallback late_success deadline idempotence movement combat")
	quit()

extends SceneTree
## Exercise the real presentation clock and the player's defence timer.
## gate_camera.gd covers the live CombatEvents and deferred final-kill order.

const Util = preload("res://tests/doom/check_util.gd")
var u: Util
var feel: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	feel = load("res://game/feedback/v2_feel_director.gd").new()
	root.add_child(feel)
	await process_frame
	feel.set_process(false)
	_expect(1.0, "normal start")
	# The hit writer ended its own effect between the elite kill and the
	# deferred final beat. The second write must own its new value.
	feel._impact(0.05, "elite_kill")
	_expect(0.05, "elite hit")
	Engine.time_scale = 1.0
	feel._begin_time_effect(0.2, 0.12, "final_kill")
	_expect(0.2, "deferred final beat")
	_advance(0.10)
	_expect(0.2, "final holds for real seconds")
	_advance(0.03)
	_expect(1.0, "final restores the clock")
	# Two beats can also arrive in the opposite order in one frame.
	feel._begin_time_effect(0.2, 0.12, "final_kill")
	feel._impact(0.05, "execution_contact")
	_expect(0.05, "stronger contact")
	_advance(0.14)
	_expect(1.0, "overlap releases once")
	# A stronger or equal existing effect belongs to its original writer.
	for rate: float in [0.0, 0.02, 0.05]:
		Engine.time_scale = rate
		feel._impact(0.05, "elite_kill")
		_expect(rate, "preserve external start %s" % rate)
		_advance(0.3)
		feel.reset()
		_expect(rate, "preserve external expiry and reset %s" % rate)
	Engine.time_scale = 0.25
	feel._impact(0.05, "execution_contact")
	_advance(0.07)
	_expect(0.25, "cinematic clock survives contact")
	Engine.time_scale = 1.0
	feel._impact(0.05, "elite_kill")
	Engine.time_scale = 0.01
	_advance(0.2)
	_expect(0.01, "external takeover")
	feel.reset()
	_expect(0.01, "reset after takeover")
	Engine.time_scale = 1.0
	feel._impact(0.05, "elite_kill")
	paused = true
	_advance(0.01)
	_expect(1.0, "pause releases the owned effect")
	feel._impact(0.05, "elite_kill")
	_expect(1.0, "paused input cannot start another beat")
	u.check(paused, "menu retains pause")
	paused = false
	feel._impact(0.05, "elite_kill")
	feel.reset()
	_expect(1.0, "reset releases its own effect")
	_dodge_overlap()
	feel._impact(0.05, "elite_kill")
	root.remove_child(feel)
	_expect(1.0, "removing the director releases the clock")
	feel.free()
	u.finish("FEEL_CLOCK_RESULT")


func _dodge_overlap() -> void:
	# Exercise both expiry orders using the player's own unscaled defence
	# timer. The last 20 ms of a dodge can overlap a 50 ms impact.
	var actor: Node3D = load("res://game/player/Player.tscn").instantiate()
	root.add_child(actor)
	for lead: float in [0.02, 0.23]:
		actor._start_slowmo(0.4, 0.25)
		actor._update_defence(lead * Engine.time_scale)
		_expect(0.4, "dodge owns the clock")
		feel._impact(0.05, "elite_kill")
		_expect(0.05, "impact inside dodge")
		actor._update_defence(0.04 * Engine.time_scale)
		_advance(0.06)
		if lead < 0.1:
			_expect(0.4, "ongoing dodge resumes")
			actor._update_defence(0.25 * Engine.time_scale)
		u.check(not actor.defence_slowmo_active, "player released the dodge")
		_expect(1.0, "no expired dodge left behind")
	actor.free()
	Engine.time_scale = 1.0


func _advance(real_seconds: float) -> void:
	feel._process(real_seconds * Engine.time_scale)


func _expect(rate: float, label: String) -> void:
	u.check(is_equal_approx(Engine.time_scale, rate), label + " at %s" % Engine.time_scale)

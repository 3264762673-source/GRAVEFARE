extends Node
## AUD-02 audition scene for the music layers. Keys:
##   1 / 2   chapter 1 / chapter 2 (restarts explore through CombatEvents.level_started)
##   E C O   request explore / combat / overclock directly (waits for the bar line)
##   A       fake enemy engages (enemy_state_changed chase) -> combat
##   K       fake enemy dies (enemy_state_changed dead) -> explore after calm_delay
##   X / Z   overclock_started / overclock_ended through CombatEvents
##   M       main-menu theme      V  victory stinger (level_finished)   D  death stinger
##   S       stop
## Events go through the real CombatEvents autoload, so this exercises the same path as
## the game. Presentation only.

const UiKit = preload("res://ui/ui_kit.gd")

@export var player_path: NodePath = ^"MusicPlayer"

@onready var _player: MusicPlayer = get_node(player_path) as MusicPlayer
@onready var _label: Label = $UI/Panel/Label

var _fake_enemy: Node3D


func _ready() -> void:
	# The game's UiKit theme carries the CJK body font (the project default theme does not).
	($UI/Panel as Control).theme = UiKit.theme()
	_fake_enemy = Node3D.new()
	_fake_enemy.name = "FakeEnemy"
	add_child(_fake_enemy)
	_emit(&"level_started", [&"demo", 1])


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_1:
			_emit(&"level_started", [&"demo_c1", 1])
		KEY_2:
			_emit(&"level_started", [&"demo_c2", 2])
		KEY_E:
			_player.request_layer(&"explore")
		KEY_C:
			_player.request_layer(&"combat")
		KEY_O:
			_player.request_layer(&"overclock")
		KEY_A:
			_emit(&"enemy_state_changed", [_fake_enemy, &"chase"])
		KEY_K:
			_emit(&"enemy_state_changed", [_fake_enemy, &"dead"])
		KEY_X:
			_emit(&"overclock_started", [])
		KEY_Z:
			_emit(&"overclock_ended", [])
		KEY_M:
			_player.request_layer(&"menu", true)
		KEY_V:
			_emit(&"level_finished", [{}])
		KEY_D:
			_emit(&"player_died", [&"demo"])
		KEY_S:
			_player.stop_music()


func _process(_delta: float) -> void:
	var levels: Dictionary = _player.voice_levels()
	var lines: PackedStringArray = [
		"AUD-02 音乐试听（Music bus）",
		"1/2 章节   E/C/O 探索/战斗/暴走   A 敌人追击  K 敌人死亡",
		"X/Z 暴走开始/结束   M 主菜单   V 结算   D 死亡   S 停止",
		"",
		"章节 %d   当前层 %s   等待切换 %s（距下一小节 %.2f 秒）" % [
			_player.current_chapter(), _player.current_layer(), _player.pending_layer(),
			_player.seconds_to_next_bar()],
		"交战敌人 %d" % _player.engaged_count(),
	]
	for voice: StringName in levels:
		lines.append("  %-10s %6.1f dB  %s" % [voice, float(levels[voice]),
			"播放中" if _player.is_playing_voice(voice) else "停止"])
	_label.text = "\n".join(lines)


func _emit(signal_name: StringName, args: Array) -> void:
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus == null:
		return
	bus.callv(&"emit_signal", [signal_name] + args)

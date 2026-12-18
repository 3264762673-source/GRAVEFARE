extends Node3D
## AUD-03 audition scene (audio/ambience/AmbienceDemo.tscn). Keys:
##   1 / 2      chapter 1 / chapter 2 bed + spots (CombatEvents.level_started)
##   B          play a spot sound of the current chapter (cycles families)
##   Tab        select enemy: scroller / keyboard / colossus
##   I A W T H X E K   idle, alert(chase), windup, attack, hurt(stagger), executable,
##                     enemy_attack (keyboard: glitch bolt), killed
##   F / G / P  enemy_cue heavy_step / wall_impact / pack_broken (keyboard: keyboard_broken)
##   R          toggle protagonist root / sudo
##   Q S O V U J N D   protagonist lines: start, kill, overclock, execution, hurt,
##                     weapon, secret, death
##   Z          reset (level_started again)
## All events go through the real CombatEvents autoload. Presentation only.

const UiKit = preload("res://ui/ui_kit.gd")
const KINDS: Array[StringName] = [&"scroller", &"keyboard", &"colossus"]

@onready var _ambience: AmbiencePlayer = $AmbiencePlayer as AmbiencePlayer
@onready var _voices: EnemyVoices = $EnemyVoices as EnemyVoices
@onready var _voice: VoicePlayer = $VoicePlayer as VoicePlayer
@onready var _label: Label = $UI/Panel/Label
@onready var _enemies: Array[Node3D] = [$Enemies/Scroller as Node3D, $Enemies/Keyboard as Node3D, $Enemies/Colossus as Node3D]

var _selected: int = 0
var _spot_index: int = 0
var _subtitle: String = ""
var _last_enemy_sound: String = ""


func _ready() -> void:
	($UI/Panel as Control).theme = UiKit.theme()
	_voice.protagonist_override = &"root"
	_voice.line_started.connect(_on_line_started)
	_voices.voice_played.connect(func(kind: StringName, family: StringName, _at: Vector3) -> void:
		_last_enemy_sound = "%s / %s" % [kind, family])
	_emit(&"level_started", [&"demo_c1", 1])


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var enemy: Node3D = _enemies[_selected]
	match key.keycode:
		KEY_1:
			_emit(&"level_started", [&"demo_c1", 1])
		KEY_2:
			_emit(&"level_started", [&"demo_c2", 2])
		KEY_B:
			var families: Array[AmbienceSound] = _ambience.spots_for(maxi(1, _ambience.chapter))
			if not families.is_empty():
				var family: AmbienceSound = families[_spot_index % families.size()]
				_spot_index += 1
				# The demo has no power boxes; play sparks without the anchor requirement.
				var required: bool = family.anchor_required
				family.anchor_required = false
				_ambience.play_spot(family.id)
				family.anchor_required = required
		KEY_TAB:
			_selected = (_selected + 1) % _enemies.size()
		KEY_I:
			_set_state(enemy, &"idle")
		KEY_A:
			_set_state(enemy, &"chase")
		KEY_W:
			_set_state(enemy, &"windup")
		KEY_T:
			_set_state(enemy, &"attack")
		KEY_H:
			_set_state(enemy, &"stagger")
		KEY_X:
			_set_state(enemy, &"executable")
		KEY_E:
			_emit(&"enemy_attack", [enemy, &"glitch_bolt" if KINDS[_selected] == &"keyboard" else &"slap"])
		KEY_K:
			enemy.call(&"set_alive", false)
			_set_state(enemy, &"dead")
			_emit(&"enemy_killed", [enemy, null])
			enemy.call(&"set_alive", true)
		KEY_F:
			_emit(&"enemy_cue", [enemy, &"heavy_step" if KINDS[_selected] == &"colossus" else &"keyboard_broken"])
		KEY_G:
			_emit(&"enemy_cue", [enemy, &"wall_impact"])
		KEY_P:
			_emit(&"enemy_cue", [enemy, &"pack_broken"])
		KEY_R:
			_voice.protagonist_override = &"sudo" if _voice.protagonist() == &"root" else &"root"
		KEY_Q:
			_voice.say(&"start", true)
		KEY_S:
			_voice.say(&"kill", true)
		KEY_O:
			_emit(&"overclock_started", [])
		KEY_V:
			_voice.say(&"execution", true)
		KEY_U:
			_voice.say(&"hurt", true)
		KEY_J:
			_emit(&"pickup_collected", [&"weapon_ak74n", 1])
		KEY_N:
			_emit(&"secret_found", [0])
		KEY_D:
			_voice.say(&"death", true)
		KEY_Z:
			_emit(&"level_started", [&"demo_c%d" % maxi(1, _ambience.chapter), maxi(1, _ambience.chapter)])


func _process(_delta: float) -> void:
	var lines: PackedStringArray = [
		"AUD-03 环境音／敌人发声／主角语音 试听",
		"1/2 章节底噪   B 点状环境音   Tab 选敌人（当前：%s）" % KINDS[_selected],
		"I 闲置  A 发现(追击)  W 前摇  T 攻击  H 受击  X 重伤  E 攻击事件  K 击杀",
		"F 落脚/键盘碎  G 撞墙  P 服务器包碎   R 切主角（当前：%s）" % _voice.protagonist(),
		"Q 开局  S 击杀嘲讽  O 暴走  V 处决  U 重伤  J 新武器  N 暗门  D 死亡  Z 重置",
		"",
		"章节 %d   底噪 %s   目标音量 %.1f dB" % [_ambience.chapter, _bed_name(), _ambience.bed_target_db(maxi(1, _ambience.chapter))],
		"最近敌人发声：%s" % _last_enemy_sound,
		"字幕：%s" % _subtitle,
	]
	_label.text = "\n".join(lines)


func _set_state(enemy: Node3D, state: StringName) -> void:
	enemy.set(&"state", state)
	_emit(&"enemy_state_changed", [enemy, state])


func _bed_name() -> String:
	var stream: AudioStream = _ambience.current_bed()
	return stream.resource_path.get_file() if stream != null else "-"


func _on_line_started(protagonist: StringName, _line_id: StringName, text: String) -> void:
	_subtitle = "%s：%s" % [protagonist, text]


func _emit(signal_name: StringName, args: Array) -> void:
	var events: Node = get_node_or_null(^"/root/CombatEvents")
	if events == null:
		return
	events.callv(&"emit_signal", [signal_name] + args)

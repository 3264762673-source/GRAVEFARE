extends Node3D
## Two counter-rotating shutters ride the existing chest clock. The centre
## stud and the tall fixed needle stay visible between them at full travel.

const Passenger = preload("res://game/greyline/through/passenger_detail.gd")
const REST: float = -38.0
const RECEIVING: float = -7.0
const REPLY: float = 34.0
const CHILD: float = 10.0

# Line fractions from the recorded takes, including Orders' voice lead-in.
# First syllable, second accent, last syllable, angle above the horizontal.
const CUES: Dictionary[StringName, Vector4] = {
	&"call": Vector4(0.034, 0.72, 0.91, RECEIVING),
	&"flood": Vector4(0.024, 0.43, 0.79, RECEIVING),
	&"promise": Vector4(0.024, 0.29, 0.75, REPLY),
	&"route": Vector4(0.038, 0.40, 0.91, REPLY),
	&"asking": Vector4(0.046, 0.54, 0.88, RECEIVING),
	&"rising": Vector4(0.044, 0.42, 0.70, RECEIVING),
	&"winch": Vector4(0.033, 0.33, 0.66, REPLY),
	&"arrival": Vector4(0.046, 0.30, 0.56, REPLY),
	&"passenger": Vector4(0.030, 0.39, 0.85, RECEIVING),
	&"window": Vector4(0.028, 0.42, 0.78, CHILD),
	&"listen": Vector4(0.186, 0.42, 0.54, REPLY),
	&"escape": Vector4(0.106, 0.33, 0.56, RECEIVING),
	&"rear": Vector4(0.033, 0.53, 0.79, REPLY),
	&"count": Vector4(0.022, 0.42, 0.80, RECEIVING),
	&"correction": Vector4(0.026, 0.25, 0.50, CHILD),
	&"terminus": Vector4(0.030, 0.23, 0.49, REPLY),
	&"dark": Vector4(0.023, 0.38, 0.74, RECEIVING),
	&"heat": Vector4(0.028, 0.44, 0.76, REPLY),
	&"two": Vector4(0.024, 0.54, 0.83, REPLY),
	&"asks": Vector4(0.031, 0.31, 0.63, CHILD),
	&"vent": Vector4(0.035, 0.38, 0.74, RECEIVING),
	&"down": Vector4(0.029, 0.34, 0.79, REPLY),
	&"steel": Vector4(0.034, 0.36, 0.66, RECEIVING),
	&"above": Vector4(0.027, 0.40, 0.87, REPLY),
	&"cool": Vector4(0.028, 0.47, 0.69, REPLY),
	&"stairs": Vector4(0.030, 0.22, 0.49, CHILD),
	&"welcome": Vector4(0.031, 0.29, 0.79, RECEIVING),
	&"returning": Vector4(0.026, 0.35, 0.67, RECEIVING),
	&"late": Vector4(0.031, 0.22, 0.61, REPLY),
	&"here": Vector4(0.027, 0.32, 0.57, CHILD),
	&"ticket": Vector4(0.024, 0.37, 0.78, RECEIVING),
	&"home": Vector4(0.021, 0.16, 0.34, 23),
}

@export_range(0.0, 1.5, 0.01) var lamp_energy: float = 1.05
## Only the film actor has a dedicated glass material. The portrait keeps
## its own looping performance and the shared enamel remains untouched.
@export var dial: MeshInstance3D
@onready var _relay: ShaderMaterial = $Plate/Shutters.material_override
@onready var _glass: ShaderMaterial = dial.material_override if dial else null
@onready var _lit: float = _glass.get_shader_parameter(&"light_gain") if _glass else 0.0
var _dimming: bool = false


func frame(id: StringName, t: float) -> void:
	var through: bool = Passenger.CUES.has(id)
	if (not through and not CUES.has(id)) or not is_finite(t):
		reset()
		return
	var cue: Vector4 = Passenger.CUES[id] if through else CUES[id]
	var time: float = clampf(t, 0.0, 1.0)
	if id == &"home" and _glass:
		# The English line ends at 3.63 s including the dialogue lead.
		# The shutter spring outlasts the filament by a few frames.
		cue = Vector4(0.048, 0.367, 3.63 / 5.2, 23)
		var fade: float = smoothstep(cue.z, 4.02 / 5.2, time)
		_set_dial(fade)
	elif _dimming:
		_set_dial(0.0)
	var open: float = smoothstep(cue.x - 0.02, cue.x + 0.09, time)
	var accent: float = smoothstep(cue.y - 0.045, cue.y + 0.045, time)
	var charge: float = 0.76 + 0.22 * (1.0 - smoothstep(cue.x + 0.08, cue.x + 0.19, time))
	charge += 0.24 * accent * (1.0 - smoothstep(cue.y + 0.055, cue.y + 0.18, time))
	var stop: float = cue.w
	var settle: float = minf(cue.z + 0.18, 1.0)
	if cue.w == CHILD:
		# Hear the first phrase in the driver's register. Half-lift on the
		# child's second phrase, keeping the contact through Seven's pause.
		stop = lerpf(RECEIVING, cue.w, smoothstep(cue.y - 0.02, cue.y + 0.14, time))
		settle = minf(cue.z + 0.36, 1.0)
	elif id == &"home":
		# Let the spring wind down with the hand, well after the last word.
		settle = 0.79
	var release: float = smoothstep(cue.z, settle, time)
	var rebound: float = 4.0 * (1.0 - smoothstep(cue.x + 0.09, cue.x + 0.15, time))
	var angle: float = lerpf(REST, stop + rebound, open * (1.0 - release))
	var glow: float = charge * open * (1.0 - release * release)
	if id in [&"code", &"answerme"]:
		var seconds: float = time * (3.7 if id == &"code" else 4.1) + (0.04 if id == &"answerme" else 0.0)
		for tick: float in [2.66, 2.9, 3.2]:
			var width: float = 0.27 if tick > 3.0 else 0.13
			var swing: float = smoothstep(tick - 0.04, tick, seconds) - smoothstep(tick, tick + width, seconds)
			angle += 16.0 * swing
			glow = maxf(glow, swing * 0.86)
	_drive(angle, glow)
	show()


func reset() -> void:
	if _dimming:
		_set_dial(0.0)
	if visible:
		_drive(REST, 0.0)
		hide()


func _set_dial(fade: float) -> void:
	_dimming = fade > 0.0
	_glass.set_shader_parameter(&"light_gain", _lit * (1.0 - fade))


func _drive(degrees: float, glow: float) -> void:
	var angle: float = deg_to_rad(degrees)
	_relay.set_shader_parameter(&"drive", Vector3(cos(angle), sin(angle), glow * lamp_energy))

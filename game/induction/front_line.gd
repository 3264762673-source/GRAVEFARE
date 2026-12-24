extends Node3D
## Crane to shoulder to helmet. No combat bodies or gameplay hits.
## The same clock drives foot travel, the rifle, impacts and the camera.
const Limbs = preload("res://game/seven/performance/limb_pose.gd")
const BURSTS: Array[float] = [0.46,0.63,0.79,1.12,1.28,1.44,1.6,2.48,2.64,2.8,3.12,3.28,3.44,
	4.52,4.68,5.53,5.7,6.08,6.25,7.54,7.7,8.16,8.33,8.49,9.56,9.72,10.28,10.44,10.6,11.17,11.33,11.65,11.81]
@export var night: Environment
const HELMET := 5.53
const HIT := 11.91
const WAKE := 13.8
const COVER_START := 1.3
const COVER_END := 3.12
const DARK := HIT + 0.86
const DARK_RATE := (WAKE - DARK) / (5.5 - (13.95 - WAKE))
var _trauma := AudioStreamPlayer.new()


# Keep the authored animation, radio and visor marks in scene seconds.
static func advance(t: float, dt: float) -> float:
	for span: Vector3 in [Vector3(COVER_START,COVER_END,0.5), Vector3(DARK,WAKE,DARK_RATE)]:
		if t < span.x:
			if t + dt <= span.x:
				return t + dt
			dt -= span.x - t
			t = span.x
		if t < span.y:
			var remaining := (span.y - t) / span.z
			if dt <= remaining:
				return t + dt * span.z
			dt -= remaining
			t = span.y
	return t + dt


# Finn and Hayes are still firing at the cut. They go silent behind the shutter.
const DOWN := [12.93,4.35,13.02,3.12,5.54,8.54]
# Physical press, release, timeout. The receiver and film mix share these edges.
const PTT := [[28.74,34.46,35.26],[36.37,40.52,41.40]]
const FAILURES := [18.88,20.14,18.05,20.86,19.73,25.32]
const IMPACTS := [1.65,3.49,4.35,6.82,8.54,9.56,10.65]
# At 0.95 s the right blade crosses the visor on this rig.
const SWEEP := HIT - 0.95
const Sweep = preload("res://effects/cg_shore/sweep_contact.gd")
const Volley = preload("res://effects/cg_shore/crossfire.gd")
var _blade := Sweep.new()

@onready var _casts: Array[Node3D] = [$Finn, $Brute, $Left, $Middle, $Right, $Bell, $Hayes, $Flank, $Hunter, $Reed, $Price, $Mason]
@onready var _brute: Skeleton3D = $Brute/Model/Armature/Skeleton3D
@onready var _guns: Array[Node3D] = [$Rifle, $BellGun, $HayesGun, $ReedGun, $PriceGun, $MasonGun]
var _arms: Array = []
var _events := 0
var _breathing := false
var _steps := 0
var _sparks: Array[MeshInstance3D] = []
const BOOTS := [59.18, 59.54, 59.87, 60.22, 60.56, 60.9, 61.27, 61.66, 62.07, 62.54, 63.08]
@onready var _shots: AudioStreamPlayer = $Shots
@onready var _crash: AudioStreamPlayer = $Crash
var _poses: Array[AnimationPlayer] = []
var _impact := false
var _heard := 0


const Pack = preload("res://assets/models/V2-XENO/V2-XENO.tscn")
const Heavy = preload("res://assets/models/V2-BRUTE/V2-BRUTE.tscn")
const Spit = preload("res://assets/models/V2-SPITTER/V2-SPITTER.tscn")
const Sac = preload("res://assets/models/V2-BLOATER/V2-BLOATER.tscn")
const TYPES := [Sac,Heavy,Spit,Pack,Heavy,Sac,Pack,Spit]
const CLIPS := [&"run",&"walk",&"walk",&"chase",&"walk",&"run",&"chase",&"walk"]
const SECTORS := [1.7,-3.94,4.34,-2.3,2.75,-5.82]
const DEPTH := [-6.2,-7.1,-6.6,-7.5,-7.7,-6.1]
var _flashes: Array[MeshInstance3D] = []
var _rounds: Array[MeshInstance3D] = []
var _clock := -1.0
var _smoke := ShaderMaterial.new()
var _plume := MeshInstance3D.new()
var _cinders: Array[MeshInstance3D] = []


@onready var _ward: Node3D = $Ward
@onready var _rig: Skeleton3D = $Ward/Model/Armature/Skeleton3D
@onready var _stance: AnimationPlayer = $Ward/AnimationPlayer
var _hands: Array = []


# The first ten metres are a running approach. The remaining strides cut
# laterally behind the squad, returning to the blade mark at contact.
const CADENCE := 0.31
const FIRST_STEP := 0.14


func route(t: float) -> Vector3:
	if t < HELMET:
		var lane := -3.72-.53*sin(t*1.07)
		return Vector3(lerpf(lane,-1.55,smoothstep(3.1,HELMET,t)),0.,.72+(HELMET-t)*2.13)
	var x := -1.55
	x += 3.18*smoothstep(HELMET,7.54,t)-3.06*smoothstep(7.54,10.02,t)
	var z := .72-1.37*sin((t-HELMET)*1.29)
	return Vector3(x,0,z)*(1.-smoothstep(10.02,HIT-.08,t))


func stride(t: float) -> float:
	return PI*(t-FIRST_STEP)/CADENCE


func helmet_travel(t: float, strength: float) -> Vector3:
	var phase := stride(t)
	var motion := strength*(1.-smoothstep(10.92,HIT,t))
	return route(t)+motion*Vector3(.048*cos(phase),-.043*sin(2.*phase)-.08,.024*sin(phase))


func crane(t: float) -> Transform3D:
	var u := t / 3.12
	var eye := Vector3(11.0-12.8*u,7.8-3.45*u,-26.5+10.4*u)
	var aim := Vector3(0.0,1.49,-2.3)
	if t >= COVER_START and t < COVER_END:
		# Track across Finn and Hayes from just behind their firing line.
		u = (t-COVER_START)/(COVER_END-COVER_START)
		eye = Vector3(0.1+1.65*u,1.68, -0.75)
		aim = Vector3(2.85+0.55*u,1.26,-4.85)
	if t >= 3.12:
		u = (t-3.12)/(HELMET-3.12)
		var close := smoothstep(.18,1.,u)
		eye = route(t-.10)+Vector3(-1.66+.84*close,1.51+.52*close,3.55-2.53*close)
		eye.y += .028*sin(stride(t)*2.)
		aim = route(t)+Vector3(-.08-.28*close,1.05+.39*close,-1.27)
	return Transform3D(Basis.looking_at(aim-eye,Vector3.UP),eye)


# Sample the marine's own skeleton, then lock each planted ankle to a beach
# coordinate. The airborne boot folds behind before passing the planted one.
func _run_pose(t: float, target: Vector3, kick: float) -> void:
	_stance.seek(fposmod(t*.71,_stance.current_animation_length),true)
	$Ward/Model/Armature/Skeleton3D/Plate/Pennant.run(t,stride(t))
	var origin := route(t)
	var heading := (route(t+.04)-route(t-.04)).normalized()
	var phase := stride(t)
	var yaw := atan2(-heading.x,-heading.z)
	var aim := atan2(origin.x-target.x,origin.z-target.z)
	_ward.position = origin
	_ward.rotation = Vector3(0.,yaw,0.)
	var hips := _rig.find_bone(&"Hips")
	var to_rig := _rig.global_transform.affine_inverse()*global_transform
	var warning := smoothstep(1.02,1.33,t)*(1.-smoothstep(1.68,2.01,t))
	var shoulder := smoothstep(1.28,1.63,t)*(1.-smoothstep(1.84,2.26,t))
	var dip := .050*sin(2.*phase)+.11*sin(PI*smoothstep(3.35,4.38,t))+.043*shoulder
	var center := origin+_ward.basis*Vector3(.054*cos(phase-.82),1.11-dip,.025)
	var correction := to_rig*center-_rig.get_bone_global_pose(hips).origin
	_rig.set_bone_pose_position(hips,_rig.get_bone_pose_position(hips)+correction)
	_rig.set_bone_pose_rotation(hips,(_rig.get_bone_rest(hips).basis.get_rotation_quaternion()*Quaternion(Vector3.UP,.12*cos(phase))).normalized())
	for side in 2:
		var leg: RefCounted = _hands[side+3]
		var cycle := fposmod((t-FIRST_STEP)/CADENCE-side,2.)
		var plant := t-cycle*CADENCE
		var swing := clampf((cycle-.71)/1.29,0.,1.)
		var reach := plant+.35*CADENCE+2.*CADENCE*smoothstep(0.,1.,swing)
		var axis := (route(reach+.01)-route(reach-.01)).normalized()
		var across := axis.cross(Vector3.UP)
		var sole := route(reach)+across*(.17 if side==0 else -.17)
		var lift := sin(PI*swing)
		# The dry end of SouthSurf is 28 mm below the plane. The two boots
		# have distinct bind-space ankle heights. Keep toes in that pose.
		sole += Vector3.UP*((.2146 if side==0 else .2094)+.296*lift)-axis*.17*lift
		var bend := to_rig.basis*(axis+across*(.09 if side==0 else -.09))
		leg.solve(_rig,to_rig*sole,bend.normalized()*100.,1.)
		var ankle: int = leg.end
		var foot := _rig.get_bone_global_rest(ankle).basis.orthonormalized()
		var parent := _rig.get_bone_global_pose(leg.hinge).basis.orthonormalized()
		var pitch := -.69*lift*(1.-swing)
		var align := atan2(-axis.x,-axis.z)-yaw
		foot = Basis(Vector3.UP,align)*Basis(Vector3.RIGHT,pitch)*foot
		_rig.set_bone_pose_rotation(ankle,(parent.inverse()*foot).get_rotation_quaternion())
		_rig.reset_bone_pose(_rig.find_bone(&"RightToeBase" if side==0 else &"LeftToeBase"))

	# Lead the right shoulder with the left. Align the actual clavicle line
	# from this clip sample before applying lag to the loaded upper spine.
	var across: Vector3 = _rig.get_bone_global_pose(_hands[1].top).origin-_rig.get_bone_global_pose(_hands[2].top).origin
	across = to_rig.basis.inverse()*across
	var twist := wrapf(aim-atan2(-across.z,across.x)-.63,-PI,PI)
	var lag := .061*cos(phase-.66)
	_turn_bone(_rig,&"Spine01",Vector3(.07,.57*twist+lag,.048*sin(phase-.55)))
	_turn_bone(_rig,&"Spine",Vector3(.083-.057*kick,.43*twist-.65*lag,.039*sin(phase)-.096*shoulder))
	_turn_bone(_rig,&"LeftShoulder",Vector3(.022,-.482,0.))
	_turn_bone(_rig,&"Head",Vector3(-.413,.52+.54*warning,-.035*warning))


# One shared finish per species. Keep the imported rig and gameplay skins untouched.
const SHELL_MAPS := [
	preload("res://game/induction/creatures/xeno_shell.res"),
	preload("res://game/induction/creatures/brute_shell.res"),
	preload("res://game/induction/creatures/spitter_shell.res"),
	preload("res://game/induction/creatures/bloater_shell.res")
]
const ORGAN := [Vector3(2.9,.38,.06),Vector3(3.4,.58,.09),Vector3(.48,1.12,.085),Vector3(.92,.16,.018)]
var _shells: Dictionary = {}
var _shell_meshes: Dictionary = {}
var _cold_shell: ShaderMaterial
var _shore_time := -1.0
@onready var _shore_layers: Array[AudioStreamPlayer] = [$PackCalls, $ShoreAir, $Comms]


func _fit_carapace(actor: Node3D) -> void:
	var kind := -1
	var model := actor.scene_file_path
	for scene: PackedScene in [Pack, Heavy, Spit, Sac]:
		if scene.resource_path == model:
			kind = [Pack, Heavy, Spit, Sac].find(scene)
			break
	if kind < 0:
		return
	var piece := actor.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	if not _shells.has(kind):
		var stock := piece.get_active_material(0) as StandardMaterial3D
		var skin := ShaderMaterial.new()
		skin.shader = preload("res://game/induction/creatures/tidal_shell.gdshader")
		skin.set_shader_parameter(&"hide_map",stock.albedo_texture)
		skin.set_shader_parameter(&"relief",SHELL_MAPS[kind])
		skin.set_shader_parameter(&"organ",ORGAN[kind])
		_shells[kind] = skin
	piece.set_surface_override_material(0,_shells[kind])
	if kind == 0:
		_shell_meshes[actor] = piece
		if _cold_shell == null:
			_cold_shell = _shells[kind].duplicate()
			_cold_shell.set_shader_parameter(&"charge",0.0)


func _ready() -> void:
	_trauma.stream = preload("res://audio/last_train/trauma.res")
	_trauma.bus = &"SFX"
	add_child(_trauma)
	_build_wings()
	_stance.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_stance.play(&"stance")
	$SevenGun/RifleHands.fit(_rig)
	_hands = [_rig, Limbs.Chain.new(_rig,&"RightHand"), Limbs.Chain.new(_rig,&"LeftHand"),
		Limbs.Chain.new(_rig,&"RightFoot"), Limbs.Chain.new(_rig,&"LeftFoot")]
	_smoke.shader = preload("res://game/induction/surf_blast.gdshader")
	var quad := QuadMesh.new()
	quad.material = _smoke
	_plume.mesh = quad
	_plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_plume)
	for i in 28:
		var chip: MeshInstance3D = $Trace.duplicate()
		add_child(chip)
		_cinders.append(chip)
	for i in 70:
		var source: PackedScene = Pack if i < 30 else TYPES[(i-30)%8]
		var bug: Node3D = source.instantiate()
		add_child(bug)
		_casts.append(bug)
		bug.scale = Vector3.ONE * (0.94 + 0.16 * sin(i*8.7))
	for i in 6:
		var flash: MeshInstance3D = $Fleck.duplicate()
		var tracer: MeshInstance3D = $Trace.duplicate()
		add_child(flash)
		add_child(tracer)
		_flashes.append(flash)
		_rounds.append(tracer)
	for i in 12:
		var spark: MeshInstance3D = $Trace.duplicate()
		add_child(spark)
		spark.hide()
		_sparks.append(spark)
	for body: Node3D in _casts:
		_fit_carapace(body)
		var pose: AnimationPlayer = body.get_node("AnimationPlayer")
		pose.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_poses.append(pose)
	for slot: int in [0,5,6,9,10,11]:
		_uniform(_casts[slot],_arms.size())
		var rig: Skeleton3D = _casts[slot].get_node("Model/Armature/Skeleton3D")
		_arms.append([rig, Limbs.Chain.new(rig, &"RightHand"), Limbs.Chain.new(rig, &"LeftHand"),
			Limbs.Chain.new(rig, &"RightFoot"), Limbs.Chain.new(rig, &"LeftFoot")])


func hold(on: bool) -> void:
	for layer in _shore_layers:
		layer.stream_paused = on
	$Volley.stream_paused = on
	$Counterfire.stream_paused = on
	_shots.stream_paused = on
	_trauma.stream_paused = on
	_crash.stream_paused = on
	$Impact.stream_paused = on
	$Breath.stream_paused = on
	$Boots.stream_paused = on


func stop() -> void:
	$ImpactFX.clear()
	$Firelight.light_energy = 0.0
	$KnockStudy.reset()
	_shore_time = -1.0
	for layer in _shore_layers:
		layer.stop()
	hide()
	$Volley.stop()
	$Counterfire.stop()
	_clock = -1.0
	_shots.stop()
	_trauma.stop()
	_crash.stop()
	$Impact.stop()
	$Breath.stop()
	$Boots.stop()
	_steps = 0
	hold(false)
	_events = 0
	_breathing = false
	_heard = 0
	_impact = false


func _pose(slot: int, at: Vector3, clip: StringName, time: float, loop: bool = true) -> void:
	var model := _casts[slot]
	if _shell_meshes.has(model):
		var piece: MeshInstance3D = _shell_meshes[model]
		var finish: ShaderMaterial = _cold_shell if clip == &"hit_front" else _shells[0]
		if piece.get_surface_override_material(0) != finish:
			piece.set_surface_override_material(0,finish)
	model.position = at
	if slot not in [0,5,6,9,10,11]:
		# Their authored forward is -Z. Face the lens, not the horizon.
		model.rotation = Vector3(0.0, atan2(at.x, at.z), 0.0)
	var player := _poses[slot]
	if player.current_animation != clip:
		player.play(clip)
	var length := player.current_animation_length
	player.seek(fposmod(time, length) if loop else clampf(time, 0.0, length), true)


func _rush(seconds: float, punch: float) -> Vector3:
	var sprint := smoothstep(6.1, HIT - 0.21, seconds)
	var charge := Vector3(-1.42 + 1.04 * sprint, 0.0, -7.8 + 5.96 * sprint)
	charge.z -= 6.0 * (1.0 - smoothstep(0.0, 6.1, seconds))
	charge.z -= punch * 0.075
	# Close the last half step under the windup. Blend from the moving
	# stance in local bone space so a seek lands on exactly the same claw.
	var lunge := smoothstep(SWEEP + 0.41, HIT, seconds)
	charge += Vector3(0.20, 0.0, 0.37) * lunge
	var weight := smoothstep(SWEEP, SWEEP + 0.24, seconds)
	if weight < 1.0:
		_pose(1, charge, &"walk", 0.6 * seconds + sprint * 2.1)
	if weight > 0.0:
		var stride: Array[Transform3D] = []
		if weight < 1.0:
			for bone in _brute.get_bone_count():
				stride.append(_brute.get_bone_pose(bone))
		_pose(1, charge, &"attack_sweep", seconds - SWEEP, false)
		for bone in stride.size():
			_brute.set_bone_pose(bone, stride[bone].interpolate_with(_brute.get_bone_pose(bone), weight))
		_casts[1].rotation.y += 0.56 * lunge
		_blade.seat(seconds - HIT, self, _brute)
	return charge + Vector3(0.12, 1.58 + 0.04 * sin(seconds * 5.0), 0.11)


func _swarm(t: float) -> Vector3:
	var focus := Vector3.ZERO
	var shifts := [0.0,1.83,3.68,6.31,8.66]
	for i in 5:
		var slot: int = [2,3,4,7,8][i]
		var end: float = [1.65,3.49,4.35,6.82,9.56][i]
		var x: float = [-1.12,0.55,-3.14,3.52,1.56][i]
		var z: float = [-4.95,-5.3,-4.55,-4.35,-2.96][i]
		var elapsed := t - end
		var leap := i >= 2
		var killed := elapsed - (0.0 if not leap else (1.73 if i == 2 else 1.09))
		var fall := smoothstep(0.0,0.53,killed)
		var jump := smoothstep(-0.66,0.15,elapsed) if leap else 0.0
		var at := Vector3(x + 0.26*sin(minf(t,end)*3.1+i), 0.0, z+2.52*minf(0.0,elapsed))
		at.y += 1.22*sin(PI*jump)
		if leap:
			var flank := -1.0 if i == 2 else 1.0
			at.x += flank*(1.65*(1.0-jump)+0.51*jump)
			at.z += 0.54*jump
		at.z -= 0.91*fall
		if killed >= 0:
			_pose(slot,at,&"hit_front",killed,false)
			var root := _casts[slot]
			root.rotation.x = 1.55*fall
			root.rotation.z = (0.73 if i % 2 else -0.47)*fall
			root.position.y = 0.11*fall
		elif jump > 0.0:
			_pose(slot,at,&"pounce",elapsed+0.61,false)
		else:
			_pose(slot,at,&"chase",t*1.16+i*0.31)
		var change: float = shifts[i]
		var weight := 1.0 if i == 0 else smoothstep(change, change + 0.52, t)
		focus = focus.lerp(at + Vector3.UP * 1.02, weight)
	return focus


# A two-stride displacement into each actor's existing final mark.
# Finn closes the gap alongside Hayes. Ward steps up at the shoulder cut.
const MOVE_AT := [6.52, 0.41, 3.64, 0.02, 1.52, 2.75, 3.52]
const APPROACH := [
	Vector3(1.06,0,-0.75), Vector3(-1.26,0,0.49), Vector3(1.26,0,-1.10),
	Vector3(0.62,0,1.15), Vector3(-0.85,0,-0.91), Vector3(-1.18,0,0.47), Vector3(0.14,0,0.53)
]
const DUCK_AT := [8.06, 2.28, 5.41, 1.52, 3.29, 4.18, 3.53]
const DUCK_DEPTH := [0.46,0.46,0.33,0.25,0.44,0.39,0.26]
const BAND_MASK := preload("res://game/induction/ShoulderBands.res")
const BAND_COLORS := ["69c7dc","e5a04a","a6bf81","92a6c9","ce7256","d3c7a5"]
var _band_materials: Array[StandardMaterial3D] = []
var _wings_settled := false
var _wing_poses: Array[AnimationPlayer] = []
var _wing_chains: Array = []


func _uniform(actor: Node3D, id: int) -> void:
	var mesh := actor.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	if _band_materials.is_empty():
		var original := mesh.get_active_material(0) as StandardMaterial3D
		for tone: String in BAND_COLORS:
			# Keep the stock armour and lighting. Only the two shoulder bands take paint.
			var paint := Image.create(2, 2, false, Image.FORMAT_RGBA8)
			paint.fill(Color(tone))
			var marked := original.duplicate() as StandardMaterial3D
			marked.detail_enabled = true
			marked.detail_mask = BAND_MASK
			marked.detail_albedo = ImageTexture.create_from_image(paint)
			_band_materials.append(marked)
	mesh.set_surface_override_material(0, _band_materials[id % _band_materials.size()])


# Bring both grip sockets within arm reach before solving the wrists.
func _fit_stock(gun: Node3D, parts: Array, weight: float = 1.0) -> void:
	var rig: Skeleton3D = parts[0]
	var offset := Vector3.ZERO
	var relative := rig.global_transform.affine_inverse() * gun.global_transform
	for hand in [1, 0]:
		var arm: RefCounted = parts[hand+1]
		var shoulder := rig.get_bone_global_pose(arm.top).origin
		var elbow := rig.get_bone_global_pose(arm.hinge).origin
		var wrist := rig.get_bone_global_pose(arm.end).origin
		var reach := (elbow.distance_to(shoulder)+elbow.distance_to(wrist))*0.97
		var socket: Node3D = gun.get_node("Grip" if hand == 0 else "Support")
		var span := relative * socket.position + offset - shoulder
		offset += span.limit_length(reach) - span
	gun.global_position += rig.global_basis * offset * weight


func _turn_bone(rig: Skeleton3D, key: StringName, angles: Vector3) -> void:
	var id := rig.find_bone(key)
	var frame := rig.get_bone_global_pose(id).basis.orthonormalized()
	var local := frame.inverse() * Basis.from_euler(angles) * frame
	rig.set_bone_pose_rotation(id,(rig.get_bone_pose_rotation(id) * local.get_rotation_quaternion()).normalized())


# Solve from absolute film time so scrubbing and replay never integrate a step twice.
func _advance(actor: Node3D, parts: Array, id: int, t: float, kick: float) -> float:
	var rig: Skeleton3D = parts[0]
	var phase := clampf((t-MOVE_AT[id])/(1.19+0.09*(id%3)),0.0,1.0)
	var action := sin(PI*phase)
	var slide: Vector3 = APPROACH[id]
	var center := slide*(1.0-phase)
	# A second, shorter displacement lets Finn pivot across the exposed flank.
	var pivot := smoothstep(8.51,9.21,t) if id==0 else 0.0
	var escape := Vector3(-0.58,0.0,0.18) if id==0 else Vector3.ZERO
	center += escape*(1.0-pivot)
	actor.position += center
	var duck := smoothstep(DUCK_AT[id],DUCK_AT[id]+0.32,t)*(1.0-smoothstep(DUCK_AT[id]+0.77,DUCK_AT[id]+1.22,t))
	var depth: float = DUCK_DEPTH[id]*duck + action*(0.153+0.046*cos(phase*TAU*4.0))
	var sway := action*0.075*sin(phase*TAU*2.0)
	depth += 0.08*sin(PI*pivot)
	var offset := Vector3(sway,-depth,0.06*kick-0.04*duck)
	var hips := rig.find_bone(&"Hips")
	var feet: Array[Transform3D] = []
	for leg in [parts[3],parts[4]]:
		feet.append(rig.get_bone_global_pose(leg.end))
	var to_bone := rig.global_basis.inverse()*global_basis
	rig.set_bone_pose_position(hips,rig.get_bone_pose_position(hips)+to_bone*offset)
	for side in 2:
		var foot: Transform3D = feet[side]
		var lead := (0 if slide.x<0.0 else 1)
		var step := phase*4.0 - (0.0 if side==lead else 1.0)
		var travel := 0.5*(smoothstep(0.,1.,step)+smoothstep(2.,3.,step))
		var lift := sin(PI*clampf(step,0.,1.))+sin(PI*clampf(step-2.,0.,1.))
		var pivot_step := clampf(pivot*2.0-side,0.0,1.0)
		var stride := slide*(phase-travel)+escape*(pivot-smoothstep(0.,1.,pivot_step))
		foot.origin += to_bone*(stride+Vector3.UP*(lift*0.145+sin(PI*pivot_step)*0.12))
		parts[side+3].plant(rig,foot)
	var look := smoothstep(0.08,0.48,t)*(1.0-smoothstep(1.09,1.58,t)) if id==0 else 0.0
	var search := 0.17*sin(2.8*t+id*1.92)+0.21*action*sin(phase*TAU)
	if id == 0:
		search += 0.55*smoothstep(7.74,8.23,t)*(1.0-smoothstep(8.89,9.47,t))
	if id < DOWN.size():
		search *= 1.0-smoothstep(DOWN[id]-.25,DOWN[id],t)
	_turn_bone(rig,&"Spine",Vector3(0.24*duck+0.12*action-0.085*kick,search+look*.32,sway+duck*.13))
	_turn_bone(rig,&"Head",Vector3(-duck*.16,search*.65+look*.79,.04*kick))
	return depth


func _cover(i: int, t: float, target: Vector3, punch: float) -> void:
	var slot: int = [0,5,6,9,10,11][i]
	var start: Vector3 = [Vector3(1.35,0,-2.98),Vector3(-3.03,0,-4.13),Vector3(3.36,0,-3.95), Vector3(-2.3,0,-7.1), Vector3(2.75,0,-7.3), Vector3(-5.82,0,-5.65)][i]
	var since: float = t - DOWN[i]
	var fall := smoothstep(0.0,0.77+0.09*sin(i*3.7),since)
	fall += 0.025*sin(24.0*maxf(0.0,since-0.77))*exp(-8.0*maxf(0.0,since-0.77))
	var drop := smoothstep(0.11,0.61,since)
	var brace := smoothstep(-0.48,-0.08,since)
	_pose(slot,start,&"stance",minf(t,DOWN[i])*(0.68+0.07*i)+i*0.31)
	var marine := _casts[slot]
	var yaw: float = [0.5,-0.44,0.57,0.32,-0.33,0.31][i]
	var side := -1.0 if i in [0,2,4] else 1.0
	marine.rotation = Vector3(1.48*fall-0.14*brace*(1.0-fall), yaw*(1.0-fall),side*(0.20*fall+(0.22+0.09*i)*sin(fall*PI)))
	marine.position = start + Vector3(side*(0.18+0.065*i)*fall,-0.035*fall-0.12*sin(PI*fall),0.29*fall)
	var depth := _advance(marine,_arms[i],i,minf(t,DOWN[i]),punch*(1.0-brace)) if since < 0.0 else 0.0
	var gun := _guns[i]
	var hand := marine.transform * Vector3(-0.16,1.49+0.018*sin(minf(t,DOWN[i])*3.4)-0.19*brace-depth,-0.79+0.083*punch)
	var aim := Basis.looking_at(target-hand,Vector3.UP).rotated(marine.basis.x,0.075*punch)
	var rest := start + Vector3(-0.74*side if i else -0.74,0.12,1.36)
	var grip := hand.lerp(rest,drop) + Vector3.UP * (0.22*sin(PI*drop))
	gun.transform = Transform3D(aim.slerp(Basis.from_euler(Vector3(0.0,1.02,1.5)),drop).scaled(Vector3.ONE*1.32),grip)
	var rig: Skeleton3D = _arms[i][0]
	if since < 0.22:
		_fit_stock(gun,_arms[i],1.0-smoothstep(0.06,0.22,since))
	# Fingers leave the stock first. The wrists land on the wet sand
	# at different times, while the elbows stay outside the breastplate.
	for arm in 2:
		var chain: RefCounted = _arms[i][arm+1]
		var socket: Node3D = gun.get_node("Grip" if arm == 0 else "Support")
		var side_x := 1.0 if arm == 0 else -1.0
		var rest_point := marine.position + Vector3(side_x*(0.72+0.09*i), 0.14, 1.08+0.39*arm)
		var release := smoothstep(0.1+arm*0.07,0.87,since)
		var point := socket.global_position.lerp(to_global(rest_point),release)
		var pole := Vector3(-32*side_x,-29,-9)
		chain.solve(rig,rig.to_local(point),pole,0.93)
		if fall > 0.50:
			var leg: RefCounted = _arms[i][arm+3]
			var heel := rig.get_bone_global_pose(leg.end).origin
			var ground := marine.position + Vector3(side_x*(0.27+i*0.04),0.19,0.10*arm)
			var land := smoothstep(0.50,1.0,fall)
			leg.solve(rig, heel.lerp(rig.to_local(to_global(ground)),land))


func _debris(t: float) -> void:
	var age := 2.0
	var base := Vector3.ZERO
	for i in IMPACTS.size():
		if t >= IMPACTS[i]:
			age = t-IMPACTS[i]
			var slot: int = [2,3,5,7,7,8,8][i]
			var origin := _casts[slot].position
			base = Vector3(origin.x,1.14,origin.z+0.21)
			if IMPACTS[i] >= HELMET:
				base = Volley.CHIPS[roundi(IMPACTS[i]*1000.0)]
	for i in _sparks.size():
		var shard := _sparks[i]
		shard.visible = age < 0.37 and $ImpactFX.gain > 0.0 and (t < HELMET or $ImpactFX.detail)
		if not shard.visible:
			continue
		var angle := 0.37+i*2.4
		var velocity := Vector3(sin(angle)*3.1,cos(angle)*2.25+1.1,sin(angle*2.2))
		var direction := velocity+Vector3.DOWN*age*10.0
		shard.transform = Transform3D(Basis.looking_at(direction,Vector3.UP),
				base+velocity*age+Vector3.DOWN*age*age*5.0)
		shard.scale = Vector3(1.1,1.1,0.14*(1.0-age/0.38))


func footsteps(t: float) -> void:
	while _steps < BOOTS.size() and t >= BOOTS[_steps]:
		if t-BOOTS[_steps] < 0.1:
			$Boots.pitch_scale = 0.92 + (_steps%3)*0.068
			$Boots.play()
		_steps += 1


func _weapon(t: float, camera: Transform3D, age: float, target: Vector3, punch: float) -> void:
	var gun: Node3D = $SevenGun
	var drop := smoothstep(HIT-0.03,HIT+0.32,t)
	var lift := smoothstep(56.8,58.75,t)*(1.0-smoothstep(58.81,59.64,t))
	gun.visible = drop < 1.0 or lift > 0.0
	var at := camera * Vector3(0.18,-0.29-0.48*drop*(1.0-lift),-0.24+0.05*punch)
	if t >= HELMET and t < HIT:
		var phase := stride(t)
		var weight := (1.-smoothstep(10.92,HIT,t))*(1.-.55*punch)
		at += camera.basis*Vector3(.045*cos(phase),.029*sin(phase*2.-.6),.027*sin(phase))*weight
	var aim := Basis.looking_at(target-at,Vector3.UP) if t < HIT else camera.basis
	gun.transform = Transform3D(aim.rotated(camera.basis.x,punch*0.055),at)
	_ward.visible = t < HELMET
	if _ward.visible:
		_run_pose(t,target,punch)
		$SevenGun/RifleHands.aim(gun,_rig,_hands,to_global(target),punch)
	$SevenGun/RifleHands.perform(t,age,_ward.visible)
	var mouth := to_local($SevenGun/Muzzle.global_position)
	var hot := 1.0-smoothstep(0.014,0.079,age)
	var pov := t >= HELMET
	var from := mouth
	if pov:
		var shot := roundi((t-age)*1000.0)
		if age < 0.15:
			target = Volley.TO[shot]
			from = Volley.FROM[shot]
		$ImpactFX.fire(mouth,hot,age,shot,t-HIT,_blade.plane())
		hot *= $ImpactFX.gain
	$Firelight.position = mouth
	$Firelight.light_energy = 4.0*hot
	$SevenGun/Spark.visible = hot > 0.0 and not pov
	$SevenGun/Spark.scale = Vector3(.47,.47,1.8)*maxf(hot,0.01)
	$Rifle/Flash.visible = false
	var flight := Volley.FLIGHT if pov else 0.062
	$Trace.visible = age < flight and $ImpactFX.gain > 0.0
	if $Trace.visible:
		var beam := target-from
		var basis := Basis.looking_at(beam,Vector3.UP)
		var half := minf(0.18,0.39/beam.length()) if pov else 0.18
		basis.z *= beam.length()*2.0*half
		basis.x *= $ImpactFX.gain
		basis.y *= $ImpactFX.gain
		$Trace.transform = Transform3D(basis,from+beam*lerpf(half,1.0-half,age/flight))
	$Fleck.visible = not pov and age >= 0.046 and age < 0.145
	if $Fleck.visible:
		$Fleck.position = target + Vector3(.4,1.7,.4)*(age-0.05)
	$Shore.frame(t,hot,_casts)


func sample(seconds: float, sound: bool, camera: Transform3D) -> void:
	$ImpactFX.clear()
	$ImpactFX.configure(seconds >= HELMET)
	$ImpactFX.rifle_spray(seconds)
	show()
	var age := 1.0
	for shot: float in BURSTS:
		if shot > seconds:
			break
		age = seconds-shot
	var punch := smoothstep(0.0,0.036,age)*(1.0-smoothstep(0.036,0.15,age))
	for species: int in _shells:
		var pulse := .94 + .09*sin(seconds*5.3+species)
		_shells[species].set_shader_parameter(&"charge",pulse*(1.-smoothstep(HIT,HIT+.75,seconds)))
	var t := minf(seconds,HIT+0.9)
	var flank := _swarm(t)
	var lead := _rush(t,punch)
	$Brute.visible = seconds < WAKE
	var target := flank.lerp(lead, smoothstep(9.87, 10.35, t))
	$Port.frame(seconds)
	_line(seconds,sound)
	_weapon(seconds,camera,age,target,punch)
	$KnockStudy.perform(seconds,camera,$Finn/Model/Armature/Skeleton3D,$SevenGun/Support)
	_debris(seconds)
	if not sound:
		return
	# These stereo takes follow the shot, including the reverse shore camera.
	# A jump into the middle never replays the start of the assault.
	var cut := (_shore_time < COVER_END and seconds >= COVER_END) or (_shore_time < WAKE and seconds >= WAKE)
	if _shore_time < DARK and seconds >= DARK and seconds < WAKE:
		_trauma.play((seconds-DARK)/DARK_RATE)
	if cut or _shore_time < 0.0 or seconds < _shore_time or seconds-_shore_time > 0.45:
		for layer in _shore_layers:
			if seconds < layer.stream.get_length():
				layer.play(seconds)
			else:
				layer.stop()
	_shore_time = seconds
	while _events < IMPACTS.size() and seconds >= IMPACTS[_events]:
		if seconds-IMPACTS[_events] < 0.11:
			$Impact.play()
		_events += 1
	if not _breathing and seconds >= WAKE:
		_breathing = true
		if seconds < WAKE+0.3:
			$Breath.play()
	while _heard < BURSTS.size() and seconds >= BURSTS[_heard]:
		if seconds - BURSTS[_heard] < 0.1:
			_shots.play()
		_heard += 1
	if not _impact and seconds >= HIT:
		_impact = true
		if seconds < HIT + 0.26:
			_crash.play()


# Five successive ranks close on six fields of fire. Dead attackers stay
# on the sand. The last rank breaks through during the visor blackout.
func _line(seconds: float, sound: bool) -> void:
	var t := minf(seconds, WAKE+0.35)
	# Outlying packs fold inward through the gaps behind both wings.
	for i in 40:
		var id := 42+i
		_casts[id].visible = seconds < WAKE
		if seconds >= WAKE:
			continue
		var side := 1.0 if i%2 else -1.0
		var depth := 11.0+1.77*(i%7)+0.35*i
		var rush := clampf((t-0.05*i)/10.0,0.0,1.0)
		var pos := Vector3(side*(6.2+fmod(3.28*i,17.3)-4.2*rush),0,-depth+10.4*rush)
		pos.x += 0.26*sin(t*3.5+i)
		pos.y = -0.20*smoothstep(6.0,13.0,-pos.z)
		_pose(id,pos,CLIPS[i%8],t*1.12+i*0.37)
	for lane in 6:
		var pick := 0
		for rank in 5:
			var id := 12 + rank * 6 + lane
			var bug := _casts[id]
			var breach: bool = rank == 2 and lane >= 3
			var end: float = DOWN[lane] if breach else (0.72+lane*0.19+rank*1.95)
			if lane >= 3 and rank < 2:
				end = 0.53 + 0.11*lane + rank*1.26
			var alive: bool = rank >= 3 and end >= DOWN[lane]
			if alive and seconds >= WAKE:
				bug.hide()
				continue
			bug.show()
			var age := t-end
			var speed := 1.66 + 0.2*sin(id)
			var flight := smoothstep(-0.65,0.0,age) if breach else 0.0
			var z: float = DEPTH[lane] - (0.0 if breach else 2.1+0.7*cos(id))
			var x: float = SECTORS[lane]
			var advance := minf(t,end)
			var spread := (x*0.075 + 0.22*sin(id*3.7)) * maxf(0.0,-age)
			x += spread + (0.17*sin(advance*4.3+id)+0.86*cos(id*2.4))*(1.0-flight)
			z += minf(0.0,age)*speed
			if alive:
				z += minf(4.4,maxf(0.0,age)*1.28)
				x += signf(x)*maxf(0.0,age)*0.72
			var at := Vector3(x,0.75*sin(PI*flight),z)
			var death := age - (0.57 if breach else 0.0)
			if not alive and death >= 0.0:
				var fall := smoothstep(0.0,0.51,death)
				# Let the wash cover the fallen outer ranks instead of leaving claws above the surf.
				var sink := smoothstep(6.5,8.6,-z)*smoothstep(.32,1.72,death)
				at += Vector3(0.5*sin(id),0.10,-0.7)*fall - Vector3.UP*sink*.93
				_pose(id,at,&"hit_front",death,false)
				bug.rotation.x = 1.55*fall
				bug.rotation.z = sin(id*5.3)*fall
			elif flight > 0.0:
				_pose(id,at,&"pounce",age+0.65,false)
			else:
				_pose(id,at,&"chase",t*(1.03+0.12*cos(id))+id*0.31)
			if age >= 0.0:
				pick = mini(rank+1,4)
		var target := _casts[12+pick*6+lane].position + Vector3.UP*1.14
		if lane == 0:
			# Finn swings left to cover the opening before the Hunter lands.
			var track := smoothstep(7.74,8.23,t)*(1.0-smoothstep(8.89,9.40,t))
			target = target.lerp(_casts[1].position+Vector3.UP*1.45,track)
		var period := 0.69 + 0.031*lane
		var cycle := fposmod(t+lane*0.19,period)
		var since := cycle - minf(2.0,floor(cycle/0.145))*0.145
		var firing: bool = t < minf(DOWN[lane]-0.26,HIT+0.33)
		var hot := 1.0-smoothstep(0.015,0.105,since) if firing else 0.0
		_cover(lane,t,target,hot)
		var muzzle := to_local(_guns[lane].get_node("Muzzle").global_position)
		var beam := target-muzzle
		var flash := _flashes[lane]
		var tracer := _rounds[lane]
		flash.visible = hot > 0.0 and $ImpactFX.gain > 0.0
		tracer.visible = firing and since < 0.079 and $ImpactFX.gain > 0.0
		if flash.visible:
			var aim := Basis.looking_at(beam,Vector3.UP)
			flash.transform = Transform3D(aim.scaled(Vector3.ONE*(0.75+hot)),muzzle)
			aim.z *= beam.length()*0.27
			tracer.transform = Transform3D(aim,muzzle+beam*lerpf(0.14,0.86,since/0.079))
		if firing and sound and since < 0.08 and t-since > _clock and cycle < 0.14:
			$Volley.pitch_scale = 0.78+0.063*lane
			$Volley.play()
	_wings(seconds)
	_barrage(seconds,sound)
	_clock = seconds


# Shore batteries walk their fire along the second rank, then fall silent.
func _barrage(t: float, sound: bool) -> void:
	var age := 2.0
	var at := Vector3.ZERO
	for hit: Vector3 in [Vector3(-7.4,0.57,-10),Vector3(6.8,2.39,-10.6),
			Vector3(-8.6,4.03,-8.4),Vector3(7.5,6.44,-8.1),Vector3(-4.5,9.13,-8.9)]:
		if t >= hit.y:
			age = t-hit.y
			at = Vector3(hit.x,0.12,hit.z)
			if sound and _clock < hit.y and age < 0.12:
				$Counterfire.play()
	$BlastLight.position = at + Vector3.UP*1.7
	if t - age >= HELMET:
		$ImpactFX.battery(at,age)
	$BlastLight.light_energy = 18.0*(1.0-smoothstep(0.04,0.53,age))*$ImpactFX.gain
	_plume.visible = age < 1.7
	if _plume.visible:
		# Keep the plume but sample the unlit smoke when flashes are disabled.
		_smoke.set_shader_parameter(&"age",lerpf(maxf(age,0.82),age,$ImpactFX.gain))
		_plume.rotation.y = atan2(-at.x,-at.z)
		var size := 1.0+4.8*smoothstep(0.0,0.32,age)+1.7*age
		_plume.scale = Vector3(size,size,1.0)
		_plume.position = at + Vector3(-age*0.92,size*0.47+0.56*age,0)
	for i in _cinders.size():
		var chip := _cinders[i]
		var v := Vector3(sin(i*2.4)*5.0,3.8+5.2*absf(cos(i*3.7)),cos(i*2.4)*5.0)
		var pos := at + age*(v+Vector3.DOWN*age*8.0)
		chip.visible = age < 0.91 and pos.y > 0.0 and $ImpactFX.gain > 0.0 and (t < HELMET or $ImpactFX.detail)
		if chip.visible:
			var axis := Basis.looking_at(v+Vector3.DOWN*age*16.0,Vector3.UP)
			axis.z *= 0.36*(1.0-age)
			chip.transform = Transform3D(axis,pos)


# Secondary emplacements outside Seven's squad. Their fire recedes as
# the line folds. The vitals overlay tracks only the original seven.
const Marine = preload("res://assets/models/V2-MARINE/V2-MARINE.tscn")
const Bolter = preload("res://assets/models/V2-BOLTER/V2-BOLTER.tscn")
var _guards: Array[Node3D] = []
var _rifles: Array[Node3D] = []
var _wing_fire: Array[MeshInstance3D] = []
var _wing_trace: Array[MeshInstance3D] = []
var _fog: Array[ShaderMaterial] = []
var _spray := MultiMesh.new()
var _wake: MultiMeshInstance3D
var _foam := ShaderMaterial.new()


func _build_wings() -> void:
	_wake = MultiMeshInstance3D.new()
	_wake.name = "BowWaves"
	_wake.visible = false
	var mesh := QuadMesh.new()
	mesh.subdivide_width = 31
	mesh.subdivide_depth = 2
	_foam.shader = preload("res://game/induction/bow_wave.gdshader")
	mesh.material = _foam
	_spray.transform_format = MultiMesh.TRANSFORM_3D
	_spray.mesh = mesh
	_spray.instance_count = 70
	_wake.multimesh = _spray
	_wake.custom_aabb = AABB(Vector3(-33,-2,-40),Vector3(66,5,40))
	_wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_wake)
	for i in 14:
		var guard: Node3D = Marine.instantiate()
		var gun: Node3D = Bolter.instantiate()
		var flash: MeshInstance3D = $Fleck.duplicate()
		var tracer: MeshInstance3D = $Trace.duplicate()
		add_child(guard)
		add_child(gun)
		add_child(flash)
		add_child(tracer)
		_guards.append(guard)
		_rifles.append(gun)
		_wing_fire.append(flash)
		_wing_trace.append(tracer)
		var player: AnimationPlayer = guard.get_node("AnimationPlayer")
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		player.play(&"stance")
		_uniform(guard,i+2)
		_wing_poses.append(player)
		var rig: Skeleton3D = guard.get_node("Model/Armature/Skeleton3D")
		_wing_chains.append([rig,Limbs.Chain.new(rig,&"RightHand"),Limbs.Chain.new(rig,&"LeftHand"),
			Limbs.Chain.new(rig,&"RightFoot"),Limbs.Chain.new(rig,&"LeftFoot")])
	for i in 5:
		var bank := MeshInstance3D.new()
		bank.name = "SaltMist%d" % (i + 1)
		bank.add_to_group(&"scene_surface_exempt")
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://game/induction/salt_mist.gdshader")
		mat.set_shader_parameter(&"drift",i*4.8)
		var card := QuadMesh.new()
		var h := 4.0+i*1.8
		card.size = Vector2(172,h)
		card.material = mat
		bank.mesh = card
		bank.position = Vector3(0,h*.5-1.,-12.-i*9.5)
		bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(bank)
		_fog.append(mat)


func _wings(t: float) -> void:
	var count := 0
	_foam.set_shader_parameter(&"clock",t)
	if t < WAKE:
		for id in range(12,_casts.size()):
			var bug := _casts[id]
			var pos := bug.position
			if pos.z > -6.3 or pos.z < -26. or bug.basis.y.y < .52:
				continue
			pos.y = -.06+.09*sin(pos.z*1.54-t*2.32+pos.x*.23)
			var size := smoothstep(6.3,9.3,-pos.z)
			_spray.set_instance_transform(count,Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*size),pos))
			count += 1
	_spray.visible_instance_count = count
	_wake.visible = count > 0
	for mat in _fog:
		mat.set_shader_parameter(&"clock",t)
	if t >= WAKE and _wings_settled:
		return
	_wings_settled = t >= WAKE
	for i in 14:
		var side := 1.0 if i%2 else -1.0
		var origin := Vector3(side*(7.5+1.13*i),0,-1.8-3.7*absf(cos(i*1.71)))
		var end := 5.15+fmod(i*3.79,6.1)
		var fall := smoothstep(end,end+0.86,t)
		var age := fposmod(minf(t,end)+i*.231,.48+.04*(i%4))
		var live := t < end and age < .106
		var guard := _guards[i]
		var rifle := _rifles[i]
		var target := origin+Vector3(sin(minf(t,end)*1.5+i)*3.2-side*2.,1.,-13.)
		guard.rotation = Vector3(fall*1.51,-atan2(target.x-origin.x,13.),side*.32*fall)
		guard.position = origin+Vector3(.31*side*fall,0,.43*fall)
		var pose := _wing_poses[i]
		pose.seek(fposmod(i*.31+minf(t,end)*(.74+.09*(i%4)),pose.current_animation_length),true)
		var kick := (1.-smoothstep(0.,.13,age))*(1.-fall)
		var parts: Array = _wing_chains[i]
		var role := 1+(i*3)%5
		var action_time: float = t*DOWN[role]/end
		var depth := _advance(guard,parts,role,action_time,kick) if t < end else 0.0
		rifle.transform = guard.transform*Transform3D(Basis(Vector3.RIGHT,.08*kick).scaled(Vector3.ONE*1.32),Vector3(-.16,1.49-depth,-.79+.08*kick))
		var rig: Skeleton3D = parts[0]
		_fit_stock(rifle,parts)
		for arm in 2:
			var socket: Node3D = rifle.get_node("Grip" if arm == 0 else "Support")
			parts[arm+1].solve(rig,rig.to_local(socket.global_position),Vector3(-32 if arm == 0 else 32,-29,-9),.93)
		_wing_fire[i].visible = live and $ImpactFX.gain > 0.0
		_wing_trace[i].visible = live and $ImpactFX.gain > 0.0
		if live:
			var start := rifle.transform*Vector3(0,.11,-.58)
			_wing_fire[i].position = start
			var aim := Basis.looking_at(target-start,Vector3.UP)
			aim.z *= 2.4
			_wing_trace[i].transform = Transform3D(aim,start.lerp(target,.12+age*7.))

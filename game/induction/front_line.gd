extends Node3D
## A single take in Seven's helmet. No combat bodies or gameplay hits.
## The same clock drives foot travel, the rifle, impacts and the camera.
const Limbs = preload("res://game/seven/performance/limb_pose.gd")
const BURSTS: Array[float] = [0.46,0.63,0.79,1.12,1.28,1.44,1.6,2.48,2.64,2.8,3.12,3.28,3.44,
	4.52,4.68,5.53,5.7,6.08,6.25,7.54,7.7,8.16,8.33,8.49,9.56,9.72,10.28,10.44,10.6,11.17,11.33]
const HIT := 11.91
const WAKE := 13.8
const DOWN := [9.56,4.35,6.82]
const IMPACTS := [1.65,3.49,4.35,6.82,8.54,9.56,10.65]
# At 0.95 s the right blade crosses the visor on this rig.
const SWEEP := HIT - 0.95

@onready var _casts: Array[Node3D] = [$Finn, $Brute, $Left, $Middle, $Right, $Bell, $Hayes, $Flank, $Hunter]
@onready var _brute: Skeleton3D = $Brute/Model/Armature/Skeleton3D
@onready var _guns: Array[Node3D] = [$Rifle, $BellGun, $HayesGun]
var _arms: Array = []
var _events := 0
var _breathing := false
var _steps := 0
var _sparks: Array[MeshInstance3D] = []
const BOOTS := [39.18,39.54,39.87,40.22,40.56,40.9,41.27,41.66,42.07,42.54,43.08]
@onready var _shots: AudioStreamPlayer = $Shots
@onready var _crash: AudioStreamPlayer = $Crash
var _poses: Array[AnimationPlayer] = []
var _impact := false
var _heard := 0


func _ready() -> void:
	for i in 12:
		var spark: MeshInstance3D = $Trace.duplicate()
		add_child(spark)
		spark.hide()
		_sparks.append(spark)
	for body: Node3D in _casts:
		var pose: AnimationPlayer = body.get_node("AnimationPlayer")
		pose.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		_poses.append(pose)
	for slot: int in [0,5,6]:
		var rig: Skeleton3D = _casts[slot].get_node("Model/Armature/Skeleton3D")
		_arms.append([rig, Limbs.Chain.new(rig, &"RightHand"), Limbs.Chain.new(rig, &"LeftHand"),
			Limbs.Chain.new(rig, &"RightFoot"), Limbs.Chain.new(rig, &"LeftFoot")])


func hold(on: bool) -> void:
	_shots.stream_paused = on
	_crash.stream_paused = on
	$Impact.stream_paused = on
	$Breath.stream_paused = on
	$Boots.stream_paused = on


func stop() -> void:
	hide()
	_shots.stop()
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
	model.position = at
	if slot not in [0,5,6]:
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
		var jump := smoothstep(-0.61,0.05,elapsed) if leap else 0.0
		var at := Vector3(x + 0.26*sin(minf(t,end)*3.1+i), 0.0, z+2.52*minf(0.0,elapsed))
		at.y += 0.85*sin(PI*jump)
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


func _cover(i: int, t: float, target: Vector3, punch: float) -> void:
	var slot: int = [0,5,6][i]
	var start: Vector3 = [Vector3(1.35,0,-2.98),Vector3(-3.03,0,-4.13),Vector3(3.36,0,-3.95)][i]
	var since: float = t - DOWN[i]
	var fall := smoothstep(0.0,0.77,since)
	fall += 0.025*sin(24.0*maxf(0.0,since-0.77))*exp(-8.0*maxf(0.0,since-0.77))
	var drop := smoothstep(0.11,0.61,since)
	var brace := smoothstep(-0.48,-0.08,since)
	_pose(slot,start,&"stance",minf(t,DOWN[i])*0.36)
	var marine := _casts[slot]
	var yaw: float = [0.5,-0.44,0.57][i]
	var side := -1.0 if i == 0 else 1.0
	marine.rotation = Vector3(1.48*fall-0.14*brace*(1.0-fall), yaw*(1.0-fall),side*(0.21*fall+0.22*sin(fall*PI)))
	marine.position = start + Vector3(side*0.18*fall,-0.035*fall-0.12*sin(PI*fall),0.29*fall)
	var gun := _guns[i]
	var hand := marine.transform * Vector3(0.19,1.44+0.018*sin(minf(t,DOWN[i])*3.4)-0.19*brace,-0.46+0.065*punch)
	var aim := Basis.looking_at(target-hand,Vector3.UP).rotated(marine.basis.x,0.075*punch)
	var rest := start + Vector3(-0.74,0.12,1.36)
	var grip := hand.lerp(rest,drop) + Vector3.UP * (0.22*sin(PI*drop))
	gun.transform = Transform3D(aim.slerp(Basis.from_euler(Vector3(0.0,1.02,1.5)),drop).scaled(Vector3.ONE*1.32),grip)
	var rig: Skeleton3D = _arms[i][0]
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
			var slot: int = [2,3,5,6,7,0,8][i]
			var origin := _casts[slot].position
			base = Vector3(origin.x,1.14,origin.z+0.21)
	for i in _sparks.size():
		var shard := _sparks[i]
		shard.visible = age < 0.37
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
	var lift := smoothstep(36.8,38.75,t)*(1.0-smoothstep(38.81,39.64,t))
	gun.visible = drop < 1.0 or lift > 0.0
	var at := camera * Vector3(0.18,-0.29-0.48*drop*(1.0-lift),-0.24+0.05*punch)
	var aim := Basis.looking_at(target-at,Vector3.UP) if t < HIT else camera.basis
	gun.transform = Transform3D(aim.rotated(camera.basis.x,punch*0.055),at)
	var mouth := to_local($SevenGun/Muzzle.global_position)
	var hot := 1.0-smoothstep(0.014,0.079,age)
	$Firelight.position = mouth
	$Firelight.light_energy = 4.0*hot
	$SevenGun/Spark.visible = hot > 0.0
	$SevenGun/Spark.scale = Vector3(.47,.47,1.8)*maxf(hot,0.01)
	$Rifle/Flash.visible = t < 9.35 and fposmod(t,0.51) < 0.078
	$Trace.visible = age < 0.062
	if $Trace.visible:
		var beam := target-mouth
		var basis := Basis.looking_at(beam,Vector3.UP)
		basis.z *= beam.length()*0.36
		$Trace.transform = Transform3D(basis,mouth+beam*lerpf(0.18,0.82,age/0.062))
	$Fleck.visible = age >= 0.046 and age < 0.145
	if $Fleck.visible:
		$Fleck.position = target + Vector3(.4,1.7,.4)*(age-0.05)
	$Shore.frame(t,hot,_casts)


func sample(seconds: float, sound: bool, camera: Transform3D) -> void:
	show()
	var age := 1.0
	for shot: float in BURSTS:
		if shot > seconds:
			break
		age = seconds-shot
	var punch := smoothstep(0.0,0.036,age)*(1.0-smoothstep(0.036,0.15,age))
	var t := minf(seconds,HIT+0.9)
	var flank := _swarm(t)
	var lead := _rush(t,punch)
	$Brute.visible = seconds < WAKE
	var target := flank.lerp(lead, smoothstep(9.87, 10.35, t))
	for i in 3:
		_cover(i,t,lead,punch)
	_weapon(seconds,camera,age,target,punch)
	_debris(seconds)
	if not sound:
		return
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

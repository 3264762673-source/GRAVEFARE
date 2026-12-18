## Optional block-rig combat clips. The game owns hit windows and damage.
## +Z is the rig's forward direction; poses use local Euler degrees.
class_name CharacterCombatMotions
extends RefCounted
## Adds the combat motion clips and durations to [param definition]. Call before characters using it are created.
##
## Adds boxing guards, alternating punches, horizontal light and heavy sword sweeps, pistol recoil, forward staff casting, dual blades, light and heavy hit reactions and four directional dodges; clips installed earlier are kept. Install on both client and server before the Character's [code]_ready()[/code]. Installing clips does not enable combat rules.
## Stances: [code]combat:idle_fists[/code], [code]combat:idle_blade[/code], [code]combat:idle_gun[/code], [code]combat:idle_staff[/code], [code]combat:idle_dual[/code] (the moving dual-blade stance).
## Actions: [code]combat:punch[/code], [code]combat:punch_left[/code], [code]combat:slash[/code], [code]combat:cleave[/code], [code]combat:shoot[/code], [code]combat:cast[/code], [code]combat:reload[/code], [code]combat:dual_cross[/code] (0.50 s, both blades slash together), [code]combat:dual_right[/code] and [code]combat:dual_left[/code] (0.56 s, optional alternating cuts), [code]combat:hit_light[/code] (0.28 s), [code]combat:hit_heavy[/code] (0.46 s), [code]combat:dodge[/code] (forward), [code]combat:dodge_back[/code], [code]combat:dodge_left[/code], [code]combat:dodge_right[/code] (0.50 s each).
## Schedule one damage window per accepted action (two visual blades do not imply two hits); dodge clips grant neither displacement nor invulnerability. Choose the dodge direction relative to the actor's facing in game code. The rig faces +Z; authored poses expect a staff with a +Y shaft and an X=180-degree grip, a two-hand pistol with a +Z barrel and an X=90-degree grip, and swords and the dual cross-slash with +Y blades and X=90-degree grips. These are adapter conventions, not profile fields; the SDK does not force a midpoint staff grip.
static func install(definition: CharacterDefinition) -> void:
	var preserved:=definition.block_motions.keys()
	# Both punches share one planted lead stance; switching hands never mirrors the feet.
	var legs:={"Pelvis":Vector3(0,4,0),"RightLeg":Vector3(-8,8,2),"RightShin":Vector3(14,0,0),"RightFoot":Vector3(-6,0,0),"LeftLeg":Vector3(10,-8,-2),"LeftShin":Vector3(8,0,0),"LeftFoot":Vector3(-18,0,0)}
	var guard:=_pose(legs,{"RightLeg":Vector3(10,8,2),"RightShin":Vector3(8,0,0),"RightFoot":Vector3(-18,0,0),"LeftLeg":Vector3(-8,-8,-2),"LeftShin":Vector3(14,0,0),"LeftFoot":Vector3(-6,0,0),"RightHand":Vector3(0,8,0),"LeftHand":Vector3(0,-8,0),"Torso":Vector3(3,8,0),"Head":Vector3(0,-12,0),"RightArm":Vector3(-52,-16,-20),"RightForearm":Vector3(-110,0,0),"LeftArm":Vector3(-60,14,18),"LeftForearm":Vector3(-100,0,0)})
	var blade:=_pose(legs,{"Torso":Vector3(2,6,0),"Head":Vector3(0,-10,0),"RightArm":Vector3(-38,12,4),"RightForearm":Vector3(-52,0,0),"LeftArm":Vector3(-25,18,10),"LeftForearm":Vector3(-95,0,0),"LeftHand":Vector3(0,-10,10)})
	# Authored two-hand grip: the support wrist stays beside the firing wrist.
	var gun:=_pose(legs,{"Torso":Vector3(3,-8,0),"Head":Vector3(-2,4,0),"RightArm":Vector3(-60,-45,-4),"RightForearm":Vector3(-35,0,0),"RightHand":Vector3(3.06,-4.25,52.13),"LeftArm":Vector3(-48.3,43,7.7),"LeftForearm":Vector3(-47.7,0,0),"LeftHand":Vector3(4.23,7.39,-44)})
	# Carry beside the hip; raise and aim only during the cast. The adapter keeps
	# its +Y shaft / 180-degree X grip, including the calibrated release pose.
	var staff:=_pose(legs,{"Torso":Vector3(2,5,0),"Head":Vector3(0,-9,0),"RightArm":Vector3(-8,-5,3),"RightForearm":Vector3(-18,0,0),"RightHand":Vector3(-158,0,0),"LeftArm":Vector3(-6,8,-5),"LeftForearm":Vector3(-10,0,0),"LeftHand":Vector3.ZERO})
	_stance(definition,"combat:idle_fists",guard)
	_stance(definition,"combat:idle_blade",blade)
	_stance(definition,"combat:idle_gun",gun)
	_stance(definition,"combat:idle_staff",staff)
	# Wind-up -> hip/shoulder drive -> contact -> recoil -> guard. The game owns hit timing.
	_add(definition,"combat:punch",.48,[
		_f(0,guard),
		_f(.16,guard,{"Torso":Vector3(2,18,1),"Pelvis":Vector3(0,9,0),"Head":Vector3(0,-27,0),"RightArm":Vector3(-48,-10,-16),"RightForearm":Vector3(-116,0,0)}),
		_f(.31,guard,{"Torso":Vector3(7,-22,-3),"Pelvis":Vector3(0,-12,0),"Head":Vector3(-3,28,0),"RightArm":Vector3(-88,8,-4),"RightForearm":Vector3(-8,0,0),"RightHand":Vector3(0,72,-4),"LeftArm":Vector3(-66,26,12),"LeftForearm":Vector3(-106,0,0),"LeftHand":Vector3(0,-14,-8),"RightLeg":Vector3(6,16,2),"RightShin":Vector3(16,0,0),"RightFoot":Vector3(-22,-20,5)}),
		_f(.40,guard,{"Torso":Vector3(6,-20,-2),"Pelvis":Vector3(0,-10,0),"Head":Vector3(-2,26,0),"RightArm":Vector3(-87,8,-3),"RightForearm":Vector3(-12,0,0),"RightHand":Vector3(0,64,-4),"LeftArm":Vector3(-66,24,12),"LeftForearm":Vector3(-106,0,0)}),
		_f(.64,guard,{"Torso":Vector3(3,-2,0),"Pelvis":Vector3(0,1,0),"Head":Vector3(0,1,0),"RightArm":Vector3(-64,-8,-15),"RightForearm":Vector3(-94,0,0),"RightHand":Vector3(0,24,0)}),
		_f(1,guard)])
	_add(definition,"combat:punch_left",.48,[
		_f(0,guard),
		_f(.12,guard,{"Torso":Vector3(3,2,0),"Head":Vector3(0,-6,0),"LeftArm":Vector3(-57,12,16),"LeftForearm":Vector3(-108,0,0)}),
		_f(.29,guard,{"Torso":Vector3(5,24,2),"Pelvis":Vector3(0,8,0),"Head":Vector3(-2,-28,0),"LeftArm":Vector3(-88,-6,4),"LeftForearm":Vector3(-6,0,0),"LeftHand":Vector3(0,-68,4),"RightArm":Vector3(-62,-25,-14),"RightForearm":Vector3(-110,0,0),"RightHand":Vector3(0,14,8),"LeftLeg":Vector3(-10,-8,-2),"LeftShin":Vector3(18,0,0),"LeftFoot":Vector3(-8,0,0)}),
		_f(.39,guard,{"Torso":Vector3(5,22,1),"Pelvis":Vector3(0,7,0),"Head":Vector3(-2,-27,0),"LeftArm":Vector3(-86,-6,4),"LeftForearm":Vector3(-10,0,0),"LeftHand":Vector3(0,-60,4),"RightArm":Vector3(-62,-24,-14),"RightForearm":Vector3(-110,0,0)}),
		_f(.64,guard,{"Torso":Vector3(3,12,0),"Head":Vector3(0,-16,0),"LeftArm":Vector3(-65,8,14),"LeftForearm":Vector3(-88,0,0),"LeftHand":Vector3(0,-22,0)}),
		_f(1,guard)])
	# Both blades sweep across the frontal plane; no overhead/vertical strike.
	_add(definition,"combat:slash",.72,[
		_f(0,blade),
		_f(.23,blade,{"Torso":Vector3(2,24,0),"Pelvis":Vector3(0,12,0),"Head":Vector3(-1,-32,0),"RightArm":Vector3(-50,66,3),"RightForearm":Vector3(-10,0,0),"LeftArm":Vector3(-30,16,8),"LeftForearm":Vector3(-100,0,0)}),
		_f(.40,blade,{"Torso":Vector3(3,-14,-1),"Pelvis":Vector3(0,-8,0),"Head":Vector3(-1,21,0),"RightArm":Vector3(-58,-8,0),"RightForearm":Vector3(-2,0,0),"LeftArm":Vector3(2,-8,-5),"LeftForearm":Vector3(-75,0,0),"LeftHand":Vector3(0,10,0),"RightShin":Vector3(20,0,0),"RightFoot":Vector3(-12,-8,0)}),
		_f(.51,blade,{"Torso":Vector3(3,-28,-1),"Pelvis":Vector3(0,-12,0),"Head":Vector3(-1,35,0),"RightArm":Vector3(-52,-50,-3),"RightForearm":Vector3(-8,0,0),"LeftArm":Vector3(18,-12,-12),"LeftForearm":Vector3(-65,0,0),"LeftHand":Vector3(0,8,-5)}),
		_f(.73,blade,{"Torso":Vector3(2,-10,0),"Head":Vector3(0,14,0),"RightArm":Vector3(-35,-20,-2),"RightForearm":Vector3(-32,0,0),"LeftArm":Vector3(-2,8,0),"LeftForearm":Vector3(-82,0,0)}),
		_f(1,blade)])
	_add(definition,"combat:cleave",.88,[
		_f(0,blade),
		_f(.28,blade,{"Torso":Vector3(2,30,0),"Pelvis":Vector3(0,14,0),"Head":Vector3(-2,-38,0),"RightArm":Vector3(-48,72,4),"RightForearm":Vector3(-12,0,0),"LeftArm":Vector3(-32,18,8),"LeftForearm":Vector3(-100,0,0)}),
		_f(.39,blade,{"Torso":Vector3(2,26,0),"Pelvis":Vector3(0,12,0),"Head":Vector3(-2,-34,0),"RightArm":Vector3(-50,68,3),"RightForearm":Vector3(-10,0,0),"LeftArm":Vector3(-30,16,8),"LeftForearm":Vector3(-95,0,0)}),
		_f(.49,blade,{"Torso":Vector3(4,-18,-1),"Pelvis":Vector3(0,-10,0),"Head":Vector3(-2,26,0),"RightArm":Vector3(-58,-12,0),"RightForearm":Vector3(-2,0,0),"LeftArm":Vector3(6,-10,-6),"LeftForearm":Vector3(-75,0,0),"LeftHand":Vector3(0,10,0),"RightShin":Vector3(22,0,0),"RightFoot":Vector3(-14,-8,0)}),
		_f(.61,blade,{"Torso":Vector3(4,-32,-1),"Pelvis":Vector3(0,-14,0),"Head":Vector3(-1,40,0),"RightArm":Vector3(-50,-58,-4),"RightForearm":Vector3(-10,0,0),"LeftArm":Vector3(22,-14,-12),"LeftForearm":Vector3(-65,0,0),"LeftHand":Vector3(0,8,-5)}),
		_f(.82,blade,{"Torso":Vector3(3,-12,0),"Head":Vector3(0,16,0),"RightArm":Vector3(-32,-22,-2),"RightForearm":Vector3(-36,0,0),"LeftArm":Vector3(-2,8,0),"LeftForearm":Vector3(-85,0,0)}),
		_f(1,blade)])
	_add(definition,"combat:shoot",.38,[
		_f(0,gun),_f(.16,gun),
		_f(.25,gun,{"Torso":Vector3(0,-8,0),"RightArm":Vector3(-66,-45,-4),"RightForearm":Vector3(-38,0,0),"RightHand":Vector3(9.70,-7.29,51.09),"LeftArm":Vector3(-52.2,42.7,8),"LeftForearm":Vector3(-56.2,0,0),"LeftHand":Vector3(13.45,10.10,-42.02)}),
		_f(.45,gun,{"Torso":Vector3(2,-8,0),"RightArm":Vector3(-62,-45,-4),"RightForearm":Vector3(-36,0,0),"RightHand":Vector3(5.27,-5.26,51.78),"LeftArm":Vector3(-49.6,42.9,7.8),"LeftForearm":Vector3(-50.5,0,0),"LeftHand":Vector3(7.3,8.29,-43.34)}),
		_f(.76,gun),_f(1,gun)])
	_add(definition,"combat:cast",.95,[
		_f(0,staff),
		_f(.28,staff,{"Torso":Vector3(-2,16,0),"Pelvis":Vector3(0,8,0),"Head":Vector3(-2,-24,0),"RightArm":Vector3(-62,-8,-3),"RightForearm":Vector3(-35,0,0),"RightHand":Vector3(1.21,.81,-13.31),"LeftArm":Vector3(-48,24,12),"LeftForearm":Vector3(-105,0,0),"LeftHand":Vector3(64.43,16.17,-42.53)}),
		_f(.48,staff,{"Torso":Vector3(5,-12,-2),"Pelvis":Vector3(0,-6,0),"Head":Vector3(-2,18,0),"RightArm":Vector3(-78,-8,-3),"RightForearm":Vector3(-12,0,0),"RightHand":Vector3(-4.51,-3.54,28.96),"LeftArm":Vector3(-72,12,6),"LeftForearm":Vector3(-16,0,0),"LeftHand":Vector3(82.72,2.84,-178.65)}),
		_f(.62,staff,{"Torso":Vector3(5,-12,-2),"Pelvis":Vector3(0,-6,0),"Head":Vector3(-2,18,0),"RightArm":Vector3(-78,-8,-3),"RightForearm":Vector3(-12,0,0),"RightHand":Vector3(-4.51,-3.54,28.96),"LeftArm":Vector3(-72,12,6),"LeftForearm":Vector3(-16,0,0),"LeftHand":Vector3(82.72,2.84,-178.65)}),
		_f(.80,staff,{"Torso":Vector3(3,-4,0),"Pelvis":Vector3(0,2,0),"Head":Vector3(0,2,0),"RightArm":Vector3(-48,-8,0),"RightForearm":Vector3(-28,0,0),"RightHand":Vector3(-50,0,8),"LeftArm":Vector3(-25,12,3),"LeftForearm":Vector3(-38,0,0),"LeftHand":Vector3(8,4,-8)}),_f(1,staff)])
	_add(definition,"combat:reload",1.4,[
		_f(0,gun),
		_f(.20,gun,{"RightArm":Vector3(-40,-15,8),"RightForearm":Vector3(-65,0,0),"Head":Vector3(10,0,0)}),
		_f(.48,gun,{"RightArm":Vector3(-40,-15,8),"RightForearm":Vector3(-65,0,0),"LeftArm":Vector3(-45,-30,-10),"LeftForearm":Vector3(-70,0,0),"Head":Vector3(10,0,0)}),
		_f(.68,gun,{"RightArm":Vector3(-45,-10,6),"RightForearm":Vector3(-55,0,0),"LeftArm":Vector3(-55,-25,-10),"LeftForearm":Vector3(-50,0,0)}),_f(1,gun)])
	var dual:=_pose(legs,{"Torso":Vector3(2,0,0),"Head":Vector3.ZERO,"RightArm":Vector3(-38,16,4),"RightForearm":Vector3(-52,0,0),"LeftArm":Vector3(-38,-16,-4),"LeftForearm":Vector3(-52,0,0)})
	_stance(definition,"combat:idle_dual",dual)
	_add(definition,"combat:dual_right",.56,[
		_f(0,dual),
		_f(.22,dual,{"Torso":Vector3(2,22,0),"Pelvis":Vector3(0,10,0),"Head":Vector3(0,-30,0),"RightArm":Vector3(-50,62,3),"RightForearm":Vector3(-10,0,0),"LeftArm":Vector3(4,-6,-12),"LeftForearm":Vector3(-30,0,0)}),
		_f(.38,dual,{"Torso":Vector3(3,-14,-1),"Pelvis":Vector3(0,-8,0),"Head":Vector3(0,22,0),"RightArm":Vector3(-58,-8,0),"RightForearm":Vector3(-2,0,0),"LeftArm":Vector3(10,-8,-15),"LeftForearm":Vector3(-35,0,0)}),
		_f(.51,dual,{"Torso":Vector3(3,-24,-1),"Head":Vector3(0,28,0),"RightArm":Vector3(-52,-45,-3),"RightForearm":Vector3(-8,0,0),"LeftArm":Vector3(14,-8,-15),"LeftForearm":Vector3(-32,0,0)}),
		_f(.76,dual,{"Torso":Vector3(2,-6,0),"Head":Vector3(0,10,0),"RightArm":Vector3(-34,-12,0),"RightForearm":Vector3(-38,0,0)}),_f(1,dual)])
	# Hands remain separated; compensated wrists cross the blade tips ahead of them.
	_add(definition,"combat:dual_cross",.50,[
		_f(0,dual),
		_f(.20,dual,{"Torso":Vector3(-2,0,0),"Pelvis":Vector3(-2,0,0),"Head":Vector3(-2,0,0),"RightArm":Vector3(-66,48,10),"RightForearm":Vector3(-22,0,0),"LeftArm":Vector3(-58,-48,-10),"LeftForearm":Vector3(-24,0,0),"RightHand":Vector3(-4.18,53.70,-45.67),"LeftHand":Vector3(-8.03,-55.46,50.17)}),
		_f(.37,dual,{"Torso":Vector3(6,0,0),"Pelvis":Vector3(2,0,0),"Head":Vector3(-3,0,0),"RightArm":Vector3(-68,-18,-8),"RightForearm":Vector3(-8,0,0),"RightHand":Vector3(-33.49,-71.54,41.89),"LeftArm":Vector3(-54,18,8),"LeftForearm":Vector3(-16,0,0),"LeftHand":Vector3(-35.46,77.25,-48.61)}),
		_f(.47,dual,{"Torso":Vector3(7,0,0),"Head":Vector3(-3,0,0),"RightArm":Vector3(-62,-24,-10),"RightForearm":Vector3(-10,0,0),"RightHand":Vector3(-30.66,-74.64,46.53),"LeftArm":Vector3(-48,24,10),"LeftForearm":Vector3(-20,0,0),"LeftHand":Vector3(-25.60,77.06,-53.92)}),
		_f(.72,dual,{"Torso":Vector3(3,0,0),"Head":Vector3(-1,0,0),"RightArm":Vector3(-38,-18,-6),"RightForearm":Vector3(-40,0,0),"RightHand":Vector3(-37.83,-47.83,29.84),"LeftArm":Vector3(-30,18,6),"LeftForearm":Vector3(-44,0,0),"LeftHand":Vector3(-35.48,52.29,-40.08)}),_f(1,dual)])
	_mirror_upper(definition,"combat:dual_right","combat:dual_left",dual)
	var brace:=_pose(legs,{"Torso":Vector3(2,0,0),"Head":Vector3.ZERO,"RightArm":Vector3(-25,-5,5),"RightForearm":Vector3(-45,0,0),"LeftArm":Vector3(-30,10,8),"LeftForearm":Vector3(-65,0,0)})
	_add(definition,"combat:hit_light",.28,[
		_f(0,brace),_f(.25,brace,{"Torso":Vector3(-12,4,-4),"Head":Vector3(8,-4,4),"Pelvis":Vector3(3,0,0),"RightArm":Vector3(-38,-8,10),"LeftArm":Vector3(-42,12,12)}),
		_f(.55,brace,{"Torso":Vector3(-7,2,-2),"Head":Vector3(5,-2,2)}),_f(1,brace)])
	_add(definition,"combat:hit_heavy",.46,[
		_f(0,brace),_f(.22,brace,{"Torso":Vector3(-24,8,-8),"Head":Vector3(12,-8,5),"Pelvis":Vector3(7,0,0),"RightArm":Vector3(-52,-12,15),"LeftArm":Vector3(-55,16,16),"RightLeg":Vector3(14,8,3),"RightShin":Vector3(24,0,0),"RightFoot":Vector3(-38,0,0)}),
		_f(.54,brace,{"Torso":Vector3(-14,5,-4),"Head":Vector3(8,-5,3),"RightShin":Vector3(20,0,0)}),_f(1,brace)])
	_add(definition,"combat:dodge_right",.50,[
		_f(0,brace),_f(.14,brace,{"Torso":Vector3(16,0,-12),"Head":Vector3(-10,0,8),"Pelvis":Vector3(0,0,-6),"RightLeg":Vector3(-18,0,14),"LeftLeg":Vector3(20,0,-8),"RightShin":Vector3(24,0,0),"LeftShin":Vector3(30,0,0)}),
		_f(.42,brace,{"Torso":Vector3(12,0,-22),"Head":Vector3(-8,0,12),"Pelvis":Vector3(0,0,-9),"RightLeg":Vector3(-24,0,18),"LeftLeg":Vector3(24,0,-14),"RightShin":Vector3(30,0,0),"LeftShin":Vector3(32,0,0)}),
		_f(.72,brace,{"Torso":Vector3(9,0,-8),"Head":Vector3(-5,0,6),"RightLeg":Vector3(10,0,8),"RightShin":Vector3(20,0,0)}),_f(1,brace)])
	_mirror_upper(definition,"combat:dodge_right","combat:dodge_left",brace,true)
	_add(definition,"combat:dodge",.50,[
		_f(0,brace),_f(.14,brace,{"Torso":Vector3(20,0,0),"Head":Vector3(-12,0,0),"RightShin":Vector3(26,0,0),"LeftShin":Vector3(28,0,0)}),
		_f(.42,brace,{"Torso":Vector3(26,0,0),"Head":Vector3(-14,0,0),"LeftLeg":Vector3(-32,0,-6),"RightLeg":Vector3(22,0,6),"LeftShin":Vector3(32,0,0),"RightShin":Vector3(28,0,0)}),
		_f(.74,brace,{"Torso":Vector3(10,0,0),"Head":Vector3(-6,0,0),"RightLeg":Vector3(-12,0,3),"RightShin":Vector3(20,0,0)}),_f(1,brace)])
	_add(definition,"combat:dodge_back",.50,[
		_f(0,brace),_f(.14,brace,{"Torso":Vector3(6,0,0),"Head":Vector3(-5,0,0),"LeftShin":Vector3(28,0,0),"RightShin":Vector3(26,0,0)}),
		_f(.42,brace,{"Torso":Vector3(-10,0,0),"Head":Vector3(6,0,0),"LeftLeg":Vector3(24,0,-7),"RightLeg":Vector3(-28,0,7),"LeftShin":Vector3(28,0,0),"RightShin":Vector3(30,0,0)}),
		_f(.74,brace,{"Torso":Vector3(4,0,0),"Head":Vector3(-3,0,0),"LeftShin":Vector3(20,0,0)}),_f(1,brace)])
	# Align stock blade grips through the C-shaped palm opening (+Z), while
	# retaining the authored world-space blade direction with an X=90 grip.
	for id: String in definition.block_motions:
		if id in preserved: continue
		var paired_grip: bool=id=="combat:idle_dual" or id.begins_with("combat:dual_")
		if not paired_grip and id not in ["combat:idle_blade","combat:slash","combat:cleave"]: continue
		for frame: Dictionary in definition.block_motions[id].frames:
			for side: String in (["Right","Left"] if paired_grip else ["Right"]):
				var bone:=side+"Hand"
				var euler: Vector3=frame.pose.get(bone,Vector3.ZERO)
				frame.pose[bone]=(Basis.from_euler(euler*PI/180)*Basis(Vector3.RIGHT,PI/3)).get_euler()*180/PI
static func _mirror_upper(definition: CharacterDefinition, source: String, id: String, base: Dictionary, legs := false) -> void:
	if definition.block_motions.has(id): return
	var original: GWBlockMotionClip=definition.block_motions[source]
	var frames: Array=[]
	for frame: Dictionary in original.frames:
		var pose:=base.duplicate()
		for bone: String in frame.pose:
			if not legs and ("Leg" in bone or "Shin" in bone or "Foot" in bone): continue
			var side:=bone.replace("Right","@SIDE@").replace("Left","Right").replace("@SIDE@","Left")
			var rotation: Vector3=frame.pose[bone]; pose[side]=Vector3(rotation.x,-rotation.y,-rotation.z)
		if is_zero_approx(float(frame.time)) or is_equal_approx(float(frame.time),1): pose=base.duplicate()
		frames.append({"time":frame.time,"pose":pose})
	_add(definition,id,original.duration,frames)
static func _pose(base: Dictionary, changes: Dictionary) -> Dictionary:
	var pose:=base.duplicate(); pose.merge(changes,true); return pose
static func _f(time: float, base: Dictionary, changes: Dictionary={}) -> Dictionary:
	var pose:=base.duplicate(); pose.merge(changes,true)
	return {"time":time,"pose":pose}
static func _stance(definition: CharacterDefinition, id: String, pose: Dictionary) -> void:
	if definition.block_motions.has(id): return
	var clip:=GWBlockMotionClip.new(); clip.duration=2.8; clip.loop=true; clip.locomotion_legs=true
	if id=="combat:idle_fists": clip.hand_pose="fists"
	if id=="combat:idle_blade": clip.hand_pose="left_fist"
	clip.frames.assign([_f(0,pose),_f(.5,pose,{"Head":pose.get("Head",Vector3.ZERO)+Vector3(-1,0,0)}),_f(1,pose)])
	definition.block_motions[id]=clip
static func _add(definition: CharacterDefinition, id: String, seconds: float, frames: Array) -> void:
	if definition.block_motions.has(id): return
	var clip:=GWBlockMotionClip.new(); clip.duration=seconds; clip.loop=false; clip.frames.assign(frames); clip.locomotion_legs=not id.begins_with("combat:dodge") and not id.begins_with("combat:hit_")
	if id in ["combat:punch","combat:punch_left"]: clip.hand_pose="fists"
	if id in ["combat:slash","combat:cleave"]: clip.hand_pose="left_fist"
	if id=="combat:cast": clip.hand_pose="left_palm"
	definition.block_motions[id]=clip
	if not definition.action_durations.has(id): definition.action_durations[id]=seconds

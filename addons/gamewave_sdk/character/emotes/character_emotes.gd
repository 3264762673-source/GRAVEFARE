## Optional game-authored rig emotes and their local props. Games own input/permission rules.
class_name CharacterEmotes
extends Node3D
## Action ID of the basketball emote.
const BASKETBALL := "emote:ikun_basketball"
## Basketball emote length in seconds.
const DURATION := 5.4
var _character: Player3D
var _ball: Node3D

## Adds the emote clip and duration to [param definition].
##
## Install on both client and server; [code]definition[/code] must already be assigned. The emote is a 5.4-second non-looping dribble with a palms hand form and a procedural basketball, played through the normal replicated action instance (late observers see the remaining time); death or a replacement action hides the prop. No input binding, region policy or music is installed. Play it on the server with [code]play_action(CharacterEmotes.BASKETBALL)[/code] after your zone, life and cooldown checks. An existing clip with the same ID is kept.
static func install(definition: CharacterDefinition) -> void:
	if definition.block_motions.has(BASKETBALL): return
	var clip:=GWBlockMotionClip.new(); clip.duration=DURATION; clip.loop=false; clip.hand_pose="palms"; clip.locomotion_legs=true
	var neutral:={"LeftArm":Vector3(0,0,-6),"RightArm":Vector3(0,0,6),"LeftForearm":Vector3(-10,0,0),"RightForearm":Vector3(-10,0,0)}
	var ready:=_pose({"Torso":Vector3(7,-5,0),"Head":Vector3(3,5,0),"RightArm":Vector3(-32,-8,8),"RightForearm":Vector3(-40,0,0),"LeftArm":Vector3(-24,12,-12),"LeftForearm":Vector3(-65,0,0)})
	var press:=_pose({"Torso":Vector3(13,-5,3),"Head":Vector3(5,5,-3),"RightArm":Vector3(-5,-8,10),"RightForearm":Vector3(-16,0,0),"LeftArm":Vector3(-24,12,-12),"LeftForearm":Vector3(-65,0,0)})
	var low:=_pose({"Torso":Vector3(16,-6,4),"Head":Vector3(5,6,-4),"RightArm":Vector3(-3,-8,10),"RightForearm":Vector3(-22,0,0),"LeftArm":Vector3(-22,12,-12),"LeftForearm":Vector3(-65,0,0)})
	for pose: Dictionary in [ready,press,low]: _palm(pose,"Right",Basis(Vector3.RIGHT,PI/2))
	clip.frames.assign([_frame(0,neutral),_frame(.35,ready)])
	for cycle in 3:
		var start: float=.35+cycle*.6
		clip.frames.append(_frame(start+.15,press)); clip.frames.append(_frame(start+.30,low)); clip.frames.append(_frame(start+.45,ready)); clip.frames.append(_frame(start+.60,ready))
	var catch:=_pose({"Torso":Vector3(4,0,0),"Head":Vector3(-3,0,0),"RightArm":Vector3(-45,-30,-5),"RightForearm":Vector3(-75,0,0),"LeftArm":Vector3(-45,30,5),"LeftForearm":Vector3(-75,0,0)})
	for side in ["Right","Left"]: _palm(catch,side,Basis(Vector3.UP,-PI/2 if side=="Right" else PI/2))
	clip.frames.append(_frame(2.5,catch))
	for i in 4:
		var side: float=1 if i%2==0 else -1
		var lean:=catch.duplicate(true); lean.Torso=Vector3(12,-side*32,side*17); lean.Pelvis=Vector3(0,side*9,-side*3); lean.Head=Vector3(-6,side*25,-side*12)
		clip.frames.append(_frame(2.8+i*.32,lean))
	clip.frames.append(_frame(4.12,catch))
	var finish:=catch.duplicate(true); finish.Head=Vector3(-5,-18,-8); finish.Torso=Vector3(-5,14,-5)
	clip.frames.append(_frame(4.55,finish)); clip.frames.append(_frame(4.95,catch)); clip.frames.append(_frame(DURATION,neutral))
	definition.block_motions[BASKETBALL]=clip
	if not definition.action_durations.has(BASKETBALL): definition.action_durations[BASKETBALL]=DURATION

static func _pose(changes: Dictionary) -> Dictionary:
	var result:={"LeftLeg":Vector3(-6,-6,-2),"LeftShin":Vector3(14,0,0),"LeftFoot":Vector3(-8,0,0),"RightLeg":Vector3(8,6,2),"RightShin":Vector3(10,0,0),"RightFoot":Vector3(-18,0,0)}
	result.merge(changes,true); return result
static func _frame(seconds: float, pose: Dictionary) -> Dictionary:
	return {"time":seconds/DURATION,"pose":pose.duplicate(true)}
static func _palm(pose: Dictionary, side: String, target: Basis) -> void:
	# Offline-style FK authoring, once at installation; never solved per frame.
	var torso:=Basis.from_euler(Vector3(pose.get("Pelvis",Vector3.ZERO))*PI/180)*Basis.from_euler(Vector3(pose.get("Torso",Vector3.ZERO))*PI/180)
	var parent:=torso*Basis.from_euler(Vector3(pose[side+"Arm"])*PI/180)*Basis.from_euler(Vector3(pose[side+"Forearm"])*PI/180)
	pose[side+"Hand"]=(parent.inverse()*target).get_euler()*180/PI

## Adds (or returns the existing) emote presenter to [param character], which shows the prop while the emote plays. Returns null if [param character] is invalid or outside the tree.
##
## Attach on clients only (for example [code]if not multiplayer.is_server()[/code]); idempotent.
static func attach(character: Player3D) -> CharacterEmotes:
	if not is_instance_valid(character) or not character.is_inside_tree(): return null
	for child in character.get_children():
		if child is CharacterEmotes: return child
	var result:=CharacterEmotes.new(); result._character=character; character.add_child(result); return result

## Creates the basketball prop node.
static func make_basketball() -> Node3D:
	var root:=Node3D.new(); root.name="Basketball"
	var sphere:=MeshInstance3D.new(); var mesh:=SphereMesh.new(); mesh.radius=.24; mesh.height=.48; mesh.radial_segments=32; mesh.rings=16; sphere.mesh=mesh
	var material:=StandardMaterial3D.new(); material.albedo_color=Color("e48c35"); material.roughness=.8; sphere.material_override=material; root.add_child(sphere)
	var seam:=StandardMaterial3D.new(); seam.albedo_color=Color("392d23"); seam.roughness=1
	for orientation: Vector3 in [Vector3.ZERO,Vector3(PI/2,0,0),Vector3(0,0,PI/2)]:
		var line:=MeshInstance3D.new(); var torus:=TorusMesh.new(); torus.inner_radius=.234; torus.outer_radius=.244; torus.rings=48; torus.ring_segments=6
		line.mesh=torus; line.material_override=seam; line.rotation=orientation; root.add_child(line)
	return root

func _process(_delta: float) -> void:
	if _ball==null: _ball=make_basketball(); add_child(_ball); _ball.hide()
	var active:=is_instance_valid(_character) and not _character.dead and _character.action_id==BASKETBALL and _character.action_remaining>0
	var view:=_character._appearance._view as CharacterProvider if active and is_instance_valid(_character._appearance) else null
	_ball.visible=active and view!=null and view.supports_motion(BASKETBALL) and view.get_socket("LeftHand")!=null and view.get_socket("RightHand")!=null
	if not _ball.visible: return
	var time:=clampf(_character.action_duration-_character.action_remaining,0,DURATION)
	_ball.visible=time>=.18 and time<5.12
	_ball.global_transform=Transform3D(Basis.from_euler(Vector3(time*2,0,-time*5)).scaled(view.global_basis.get_scale()),ball_position(view,time))

## Returns the world position of the prop at [param seconds] into the emote.
static func ball_position(view: CharacterProvider, seconds: float) -> Vector3:
	var right:=view.get_socket("RightHand").global_position
	var left:=view.get_socket("LeftHand").global_position
	var carry:=(right+left)*.5+view.global_basis*Vector3(0,-.06,.13)
	if seconds>=2.5: return carry
	var u:=fposmod(maxf(0,seconds-.35),.6)/.6
	var height: float=.25+(1.42-.25)*(1-pow(2*minf(u,1-u),2))
	var bounce:=view.to_global(Vector3(.78,height,.70))
	return bounce.lerp(carry,smoothstep(2.15,2.5,seconds))

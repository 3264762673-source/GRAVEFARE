class_name D54Prewarm
extends Node
## D54-VFX first-use shader warm-up. GL Compatibility compiles a material's program the first time
## it is drawn; drawing the D54 effects for the first time inside a fight stalled that frame. When
## the D54 look turns on (V2 level start) GoreFX adds one of these: a 64 px SubViewport that shares
## the level's World3D renders every D54 effect scene once at a spot below the level (inside the
## decal MultiMesh AABB), then the whole rig frees itself. Presentation only; nothing here touches
## gameplay or shows in the player view.

const SCENES: Array[String] = [
	"res://effects/d54/BloodContact.tscn",
	"res://effects/d54/SurfaceImpact.tscn",
	"res://effects/d54/MuzzleFlashD54.tscn",
]
const OUTLINE_PATH := "res://effects/d54/materials/finisher_outline.tres"
const MUZZLE_PROFILE := "res://effects/weapons/profiles/bolter.tres"

## Rendered frames the rig stays up (particles need a couple of frames to emit and draw).
@export_range(2, 30) var frames: int = 6
## World-space spot the warm-up camera looks at (below the level, inside the decal MultiMesh AABB of +-200 m).
@export var spot: Vector3 = Vector3(0, -120, 0)

## True once the rig has drawn and freed itself (checks).
var done: bool = false


## Starts the warm-up. `gore` (GoreFX) places one residue splat so the decal MultiMesh variant
## compiles as well.
func run(gore: Node) -> void:
	var view := SubViewport.new()
	view.size = Vector2i(64, 64)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.own_world_3d = false
	add_child(view)
	var cam := Camera3D.new()
	view.add_child(cam)
	cam.global_transform = Transform3D(Basis(), spot + Vector3(0, 0.4, 2.2)).looking_at(spot, Vector3.UP)
	cam.current = true
	var nodes: Array[Node3D] = []
	for path: String in SCENES:
		var node: Node3D = (load(path) as PackedScene).instantiate() as Node3D
		view.add_child(node)
		nodes.append(node)
	var contact: Node3D = nodes[0]
	contact.call(&"play", spot, Vector3.BACK, Vector3(0, 0.3, -1).normalized(), 1.0, 1.0, 1)
	nodes[1].call(&"play", spot + Vector3(0.3, 0, 0), Vector3.BACK, &"metal", 1.0, 1.0, 1)
	var prof: Resource = load(MUZZLE_PROFILE)
	nodes[2].call(&"fire", prof, Transform3D(Basis(), spot + Vector3(-0.3, 0, 0)), null, 0.5)
	var probe := MeshInstance3D.new()
	probe.mesh = SphereMesh.new()
	probe.material_overlay = load(OUTLINE_PATH) as Material
	view.add_child(probe)
	probe.global_position = spot + Vector3(0, -0.3, 0)
	if gore != null and gore.has_method(&"blood_splat"):
		gore.call(&"blood_splat", spot + Vector3(0, 0, -0.4), Vector3.BACK, 0.4)
	for i: int in frames:
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
	done = true
	queue_free()

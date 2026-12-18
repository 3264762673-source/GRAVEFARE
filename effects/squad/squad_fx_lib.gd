class_name SquadFxLib
extends RefCounted
## Shared palette, spawn helpers and small maths for the squad effect modules (SQ-FX-B).
## Pure presentation: builds procedural carriers (disc / flash / beam / outline) from the
## configured scenes. It never decides damage, ranges or durations; callers pass the gameplay
## sizes they read from the running hero, teleporter or run state.

## Scene paths are loaded lazily: the carrier scripts reference SquadFxLib, so a compile-time
## preload here would form a load cycle (lib -> scene -> script -> lib).
const DISC_PATH := "res://effects/squad/fx/FxDisc.tscn"
const FLASH_PATH := "res://effects/squad/fx/FxFlash.tscn"
const BEAM_PATH := "res://effects/squad/fx/FxBeam.tscn"
const OUTLINE_PATH := "res://effects/squad/fx/FxOutline.tscn"

static var _disc_scene: PackedScene
static var _flash_scene: PackedScene
static var _beam_scene: PackedScene
static var _outline_scene: PackedScene

const GOLD := Color(1.0, 0.82, 0.35)
const ORANGE := Color(1.0, 0.55, 0.15)
const WHITE := Color(1.0, 1.0, 1.0)
const HEAL := Color(1.0, 0.93, 0.62)
const RED := Color(1.0, 0.3, 0.3)
const CYAN := Color(0.5, 0.95, 1.0)
const BLUE := Color(0.3, 0.7, 1.0)


static func hero_color(hero: Node3D) -> Color:
	if hero == null:
		return WHITE
	var d: Variant = hero.get("data")
	if d != null and d is HeroData:
		return (d as HeroData).color
	return WHITE


static func budget(count: int, scale: float) -> int:
	return maxi(1, int(round(float(count) * clampf(scale, 0.25, 1.0))))


## Basis whose local +Y points along `dir` (beams and tracers).
static func orient_y(dir: Vector3) -> Basis:
	var y: Vector3 = dir.normalized()
	if y.length() < 0.001:
		y = Vector3.UP
	var up: Vector3 = Vector3.UP if absf(y.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	var x: Vector3 = up.cross(y).normalized()
	var z: Vector3 = x.cross(y).normalized()
	return Basis(x, y, z)


## Y rotation that points the disc's local +X along the flat direction `facing`.
static func facing_yaw(facing: Vector3) -> float:
	var f: Vector3 = Vector3(facing.x, 0.0, facing.z)
	if f.length() < 0.001:
		return 0.0
	f = f.normalized()
	return atan2(-f.z, f.x)


static func disc(parent: Node3D, cfg: Dictionary) -> Node3D:
	if _disc_scene == null:
		_disc_scene = load(DISC_PATH) as PackedScene
	var n: Node3D = _disc_scene.instantiate() as Node3D
	if parent != null:
		parent.add_child(n)
	n.call("play", cfg)
	return n


static func flash(parent: Node3D, cfg: Dictionary) -> Node3D:
	if _flash_scene == null:
		_flash_scene = load(FLASH_PATH) as PackedScene
	var n: Node3D = _flash_scene.instantiate() as Node3D
	if parent != null:
		parent.add_child(n)
	n.call("play", cfg)
	return n


static func beam(parent: Node3D, cfg: Dictionary) -> Node3D:
	if _beam_scene == null:
		_beam_scene = load(BEAM_PATH) as PackedScene
	var n: Node3D = _beam_scene.instantiate() as Node3D
	if parent != null:
		parent.add_child(n)
	n.call("play", cfg)
	return n


static func outline(parent: Node3D, hero: Node3D, color: Color, energy: float = 2.0) -> Node3D:
	if _outline_scene == null:
		_outline_scene = load(OUTLINE_PATH) as PackedScene
	var n: Node3D = _outline_scene.instantiate() as Node3D
	if parent != null:
		parent.add_child(n)
	n.call("play", hero, color, energy)
	return n

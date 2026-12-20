extends RefCounted
## The next weapon fits between the two exchange arrows. Points are in the
## same design units as the other dial strokes. Compile once per equipment
## change and submit the silhouette in the same batch as its key.

const Batch = preload("res://game/hud/visor/stroke_batch.gd")
const SHAPES := {
	&"wpn_rail": [
		-26,-3, -8,-3, -8,-5, -13,-5, -13,-9, 1,-9, 1,-5, -4,-5, -4,-3,
		8,-3, 8,-2, 21,-2, 21,-3, 26,-3, 26,2, 8,2, 8,3, 0,3, 0,8,
		-6,8, -6,3, -13,3, -20,7, -26,7],
	&"wpn_rifle": [
		-24,-4, -14,-4, -12,-6, 9,-6, 9,-4, 17,-4, 17,-2, 25,-2,
		25,2, 5,2, 8,9, 1,9, -2,2, -8,2, -11,8, -16,8, -14,2, -24,5],
	&"wpn_chainsaw": [
		-25,-3, -17,-3, -14,-8, -5,-8, -3,-4, 20,-4, 25,0,
		22,5, 17,7, 15,4, 11,7, 9,4, 5,7, 3,4, -2,4, -5,8, -18,8, -19,4, -25,4],
	&"wpn_chaingun": [
		-25,-5, -17,-5, -15,-8, -4,-8, -2,-5, 15,-5, 15,-7, 24,-7,
		24,-2, 4,-2, 4,1, 24,1, 24,6, 15,6, 15,4, -2,4, -4,8, -15,8, -17,4, -25,4],
	&"wpn_pistol": [
		-17,-8, 19,-8, 19,-2, 5,-2, 3,1, -4,1, -7,9, -17,9, -13,-1, -17,-1],
	&"wpn_revolver": [
		-20,-5, -13,-5, -10,-8, 0,-8, 3,-6, 21,-6,
		21,-1, 3,-1, 0,4, -10,4, -13,9, -21,9, -16,0],
	&"wpn_shotgun": [
		-25,-2, -14,-2, -10,-6, 25,-6, 25,-2, 20,-2, 20,3,
		4,3, 4,0, -9,0, -12,3, -10,7, -15,7, -17,4, -25,7],
	&"wpn_dbs": [
		-24,0, -8,-4, -5,-7, 24,-7, 24,-3, 1,-3, 1,0,
		24,0, 24,4, -6,4, -11,1, -19,8, -24,8],
	&"wpn_axe": [
		-23,5, 7,-5, 6,-9, 18,-9, 23,3, 9,9, 10,1, -22,9],
	&"wpn_rivet": [
		-24,-6, -17,-6, -10,-3, -6,-6, 14,-6, 14,-3, 25,-3, 25,1,
		12,1, 12,3, 7,3, 10,8, 3,8, -2,2, -7,2, -10,8, -16,8, -13,1, -24,1],
	&"wpn_plasma": [
		-24,-2, -16,-7, -5,-7, -2,-4, 12,-4, 14,-8, 23,-8, 20,-1,
		8,-1, 8,2, 20,2, 23,8, 14,8, 12,5, -1,5, -8,9, -13,9, -11,4, -24,4],
	&"wpn_rocket": [
		-25,-7, -19,-7, -15,-4, -6,-4, -4,-8, 4,-8, 4,-4,
		15,-4, 16,-6, 26,0, 16,6, 15,4, -3,4, -5,9, -11,9, -10,4, -15,4, -25,7],
	&"wpn_grenade": [
		-22,-2, -14,-6, -9,-6, -6,-9, 6,-9, 8,-6, 21,-6, 21,3,
		10,3, 7,8, -4,8, -7,2, -12,2, -16,8, -22,8],
}

var kind: StringName
var outline := PackedVector2Array()
var indices := PackedInt32Array()
var bounds: Rect2


func _init(id: StringName) -> void:
	kind = id
	var points: Array = SHAPES.get(id, [])
	for i in range(0, points.size(), 2):
		var point := Vector2(points[i], points[i + 1])
		outline.append(point)
		bounds = bounds.expand(point)
	if not outline.is_empty():
		indices = Geometry2D.triangulate_polygon(outline)


func paint(lines: Batch, color: Color) -> void:
	if indices.is_empty():
		return
	var border := outline.duplicate()
	border.append(outline[0])
	lines.stroke(border, Color(Batch.EDGE, color.a * 0.8), 1.6)
	lines.fill(outline, indices, color)

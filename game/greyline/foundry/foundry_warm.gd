extends "res://game/v2/foundry/monster_prewarm.gd"
## Draw one surface family per frame under the chapter title. Disable this
## pass once the last draw is submitted, including during a long radio cut.

const MobileEntry = preload("res://game/greyline/quality/mobile_entry.gd")

@export var prime_distant_scout: bool = false
@export var prime_distant_elite: bool = false
@export var scout_outline: Material
## FieldEdge samples this finish beyond the key during the scout draw.
@export var distant_brass: ShaderMaterial
## Optional second position for the strike surface in offstage camera space.
@export var distant_strike_sample: Vector3 = Vector3.ZERO


func begin() -> void:
	# A driver may build a separate pipeline for each sample count. The
	# first live scout should use the same one as its offstage draw.
	if OS.has_feature("web") or MobileEntry.enabled():
		_view.msaa_3d = get_viewport().msaa_3d
	super.begin()


func _process(delta: float) -> void:
	var count: int = _spawned.size()
	super._process(delta)
	if _spawned.size() > count:
		# The shared monster scenes register during _ready. Proxies have no
		# mission or target and must not be counted by effects or aim queries.
		var sample: Node3D = _spawned.back()
		if sample.is_in_group(&"enemy"):
			sample.remove_from_group(&"enemy")
		var distant: String = ""
		if prime_distant_scout and sample.scene_file_path.ends_with("/XenoSpitterCorpse.tscn"):
			distant = "/FieldXeno.tscn"
		elif prime_distant_elite and sample.scene_file_path.ends_with("/XenoBruteCorpse.tscn"):
			distant = "/FieldElite.tscn"
		if not distant.is_empty():
			for proxy: Node3D in _spawned:
				if proxy.scene_file_path.ends_with(distant):
					_sample_distance(proxy)
					break
	if done:
		set_process(false)


func _sample_distance(proxy: Node3D) -> void:
	# Enemies at the ramp and the relay leave the local lights. Compatibility
	# needs that draw too. Reuse the frozen proxy and a covered title frame.
	var fill: Node3D = proxy.get_node("SilhouetteFill")
	# Leave the finisher seal in the sample. It is also drawn on distant hits.
	var cue: Node3D = proxy.get_node("TelegraphGlow/GlowLight")
	var had_fill: bool = fill.visible
	var had_cue: bool = cue.visible
	var start: Vector3 = proxy.global_position
	# One surface is enough for the distant outline. The other surfaces
	# retain their hit flash and the live finisher system receives no cue.
	var skin: MeshInstance3D = proxy.get_node_or_null(^"Model/Model/Armature/Skeleton3D/char1")
	var prior: Material = null
	var outline: bool = (
		skin != null and scout_outline != null and proxy.scene_file_path.ends_with("/FieldXeno.tscn")
	)
	if outline:
		prior = skin.material_overlay
		skin.material_overlay = scout_outline
	fill.hide()
	cue.hide()
	proxy.global_position = _camera.to_global(Vector3(-7.0, -2.0, -18.0))
	await RenderingServer.frame_post_draw
	if outline and is_instance_valid(skin) and skin.material_overlay == scout_outline:
		skin.material_overlay = prior
	if is_instance_valid(proxy) and proxy.is_inside_tree():
		proxy.global_position = start
		fill.visible = had_fill
		cue.visible = had_cue

extends "res://addons/gamewave_sdk/assets/shader_warmup.gd"
## Prepare only the entry camera and first-use effects. The level's staged
## geometry, animated monsters and story cameras keep their authored reveals.
## No gameplay, audio, transport, session or ticket action belongs in this pass.

# Bump for changes to entry materials or camera layout in local builds. The SDK
# also keys by hosted release (or application version), backend, tier and MSAA.
const PLAN_REVISION := "gravefare-station-1"
# FieldEdge primes the first-person flare on its real weapon mesh while
# MonsterPrewarm is active. The following effects are separate impact, shell
# and glint paths. Do not repeat the FieldEdge draw in an SDK proxy.
const FIRST_SHOT: Array[Shader] = [
	preload("res://effects/weapons/shaders/muzzle_flash.gdshader"),
	preload("res://effects/weapons/shaders/spanwatch_glint.gdshader"),
	preload("res://effects/weapons/shaders/fx_flat.gdshader"),
	preload("res://effects/seven_strike/temper.gdshader"),
]
const FIRST_BLAST: Array[Shader] = [
	preload("res://effects/grey_blast/vent.gdshader"),
	preload("res://effects/grey_blast/brine.gdshader"),
	preload("res://effects/arsenal/beam.gdshader"),
]
var _tier: StringName


func prepare(stage: String, target: Node, lens: Camera3D, tier: StringName) -> void:
	if is_headless() or not is_instance_valid(target) or not target.is_inside_tree():
		return
	if not is_instance_valid(lens) or not lens.is_inside_tree():
		return
	_tier = tier
	var options := Options.new()
	options.scene_root = target
	options.cameras.append(lens)
	options.cache_key = "%s/%s/%s" % [PLAN_REVISION, stage, lens.name]
	options.quality_tier = String(tier)
	options.extra_shaders.assign(FIRST_SHOT if stage == "station" else FIRST_BLAST)
	# The station and the chapter already have a cover. Start in parallel with
	# the real draws. The SDK yields a frame and bounds work on slow drivers.
	options.entry_failsafe_seconds = 8.0
	var result: Summary = await run(options)
	if OS.is_debug_build() and not result.cancelled:
		var report: Dictionary = result.to_dict()
		report["stage"] = stage
		report["tier"] = String(tier)
		print("CAMPAIGN_WARMUP_RESULT ", JSON.stringify(report))


func quality_changed(tier: StringName, _automatic: bool) -> void:
	if _tier != tier and (is_running() or is_background_running()):
		cancel()

extends SceneTree
## Offline Compatibility pass for the phone/Web edition. Run with a rendering
## device after changing the room, pressure hall, or steam shaders. The same
## shader functions used for authoring supply the samples in these tables.

const OUTPUT := "res://assets/client/greyline/mobile/"
const HALL := "res://game/greyline/hall/"
const HEADER := """shader_type canvas_item;
render_mode unshaded, blend_disabled;
"""
const MAPS := {
	"iron": "res://assets/v2_hall/textures/v2_iron_albedo.png",
	"scour": "res://assets/v2_foundry/library/rock/roughness.jpg",
	"tide": "res://assets/v2_hall/textures/v2_wet_mask.png",
	"stone": "res://assets/v2_hall/textures/v2_ashlar_albedo.png",
	"scale_map": "res://assets/client/greyline/breakage/Scale.res",
}
var _errors: int = 0


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("Use a rendered Compatibility build for the linear data targets")
		quit(2)
		return
	var rooms := Image.create(2048, 1024, false, Image.FORMAT_RGBA8)
	var shader := HEADER + """
#include "res://game/seven/alloy/room.gdshaderinc"
void fragment() {
	vec2 grid = UV * vec2(8.,2.);
	float layer = floor(grid.x) + floor(grid.y)*8.;
	vec2 at = fract(grid)*64.-vec2(8.,4.);
	vec4 values = alloy_sample(vec3(at.x, layer*.625, at.y));
	COLOR = vec4(values.rgb*3.0, values.w);
}
"""
	for region in [1, 2]:
		var sample := await _render(Vector2i(2048, 512), shader, {"alloy_region": region})
		if sample == null:
			quit(1)
			return
		rooms.blit_rect(sample, Rect2i(Vector2i.ZERO, sample.get_size()), Vector2i(0, (region - 1) * 512))
	# Unlit cells still carry their RGB indirect light even with zero aperture.
	var control := rooms.get_pixel(96, 16)
	if absf(control.r - .18) > .01 or absf(control.g - .252) > .01 or absf(control.b - .339) > .01 or control.a > .01:
		push_error("Unexpected output transfer or premultiplication %s" % control)
		quit(1)
		return
	_store(rooms, "RoomReturn")
	var inputs := {}
	for key: String in MAPS:
		inputs[key] = load(MAPS[key])
	var deck := await _render(Vector2i(2048, 2048), _deck_shader(), inputs)
	_store(deck, "KilnDeck")
	var smoke := await _render(Vector2i(1024, 1024), HEADER + _read("res://tools/field/mobile/plumes.gdshader.in"),
			{"swirl": load("res://effects/grey_steam/Swirl.res")})
	_store(smoke, "JetCards")
	var ink := await _render(Vector2i(1024, 1024), _nave_shader(), {})
	if ink != null:
		ink.convert(Image.FORMAT_RGB8)
	_store(ink, "NaveInk")
	print("FIELD_BAKE_RESULT files=4 failures=", _errors)
	quit(0 if _errors == 0 else 1)


func _read(path: String) -> String:
	var text := FileAccess.get_file_as_string(path)
	assert(not text.is_empty(), path)
	return text


func _span(text: String, first: String, last: String) -> String:
	var start := text.find(first)
	var stop := text.find(last, start)
	assert(start >= 0 and stop > start, first)
	return text.substr(start, stop - start)


func _nave_shader() -> String:
	var paving := _read("res://game/greyline/nave/ground.gdshader")
	var canopy := _read("res://game/greyline/nave/canopy.gdshader")
	var light := _read("res://game/greyline/nave/daybreak.gdshaderinc")
	return HEADER + light + _span(paving, "float pane(", "void fragment()") \
			+ _span(canopy, "vec3 bearing_glass(", "void fragment()") \
			+ _read("res://tools/field/mobile/nave_ink.gdshader.in")


func _deck_shader() -> String:
	# Share the original wall, bay-distance, oxide and puddle equations.
	var source := _read(HALL + "wet_iron.gdshader")
	var uniforms := _span(source, "#include", "varying vec3 world")
	var functions := _span(source, "float sat", "void vertex")
	var surface := _span(source, "vec3 fe=", "vec3 cast_light=")
	surface = surface.replace("vec3 ray=reflect(-v,n);", "")
	# The service-room lighting and horizontal strips stay in the live shader.
	surface = surface.replace("(.61+.27*strip)", "1.")
	surface = surface.replace("service ? .71 : 1.", "1.")
	return HEADER + uniforms + functions + """
void fragment() {
	vec2 quadrant = floor(UV*2.);
	vec2 cell = fract(UV*2.);
	// Wrapped padding allows compressed mip levels through LOD 4.
	vec2 phase = (cell*1024.-16.)/992.;
	vec2 plane = phase*vec2(48.,56.)-vec2(7.,2.);
	bool floor_plate = quadrant.y < .5;
	vec3 p = floor_plate ? vec3(plane.x,0.,plane.y) : vec3(phase.x*64.-8.,phase.y*24.-3.,0.);
	vec3 n = floor_plate ? vec3(0.,1.,0.) : vec3(0.,0.,1.);
	bool hall = floor_plate ? p.x > -.02 : true;
	bool ironwork = floor_plate || p.y>4.82;
	vec2 uv = floor_plate ? plane : p.xy;
""" + surface + """
	if (floor_plate) {
		float oxide = max(age,wear.x*.8)*(1.-wet);
		COLOR = quadrant.x < .5 ? vec4(base,wet) : vec4(rough,scale,trail,oxide);
	} else if (quadrant.x < .5) {
		COLOR = vec4(base,rough);
	} else {
		// Whole periods for the UV-space casting. The fourth channel
		// carries the vertical scratch field independently of dampness.
		vec2 q = fract(phase);
		float grit = texture(iron,q*11.).g;
		float tooth = sat(.49+2.96*(texture(scour,q*7.).r-.693));
		float streak = sat(.48+2.65*(texture(scour,q*vec2(28.,3.)).r-.686));
		COLOR = vec4(grit,tooth,texture(tide,q*3.).r,streak);
	}
}
"""


func _render(size: Vector2i, code: String, params: Dictionary) -> Image:
	var material := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = code
	material.shader = shader
	var view := SubViewport.new()
	view.size = size
	view.transparent_bg = true
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	var rect := ColorRect.new()
	rect.size = size
	rect.material = material
	view.add_child(rect)
	for key: String in params:
		material.set_shader_parameter(key, params[key])
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var result := view.get_texture().get_image()
	view.free()
	if result == null or result.is_empty() or result.get_size() != size:
		return null
	result.convert(Image.FORMAT_RGBA8)
	return result


func _store(source: Image, name: String) -> void:
	if source == null or source.is_empty():
		_errors += 1
		return
	var sample := source.duplicate() as Image
	sample.resize(16, 16, Image.INTERPOLATE_BILINEAR)
	var grades := {}
	for x in 16:
		for y in 16:
			grades[sample.get_pixel(x, y).to_rgba32()] = true
	if grades.size() < 8 or source.save_png(OUTPUT + name + ".png") != OK:
		push_error("Invalid data target " + name)
		_errors += 1
		return
	print("FIELD_BAKE ", name, " ", source.get_size(), " samples=", grades.size())

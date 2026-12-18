// Cosine-weighted visibility of the station geometry above the paving.
// Stored as linear occlusion, with no moving doors, rolling stock or people.
// World bounds are in metres. Clamped mipmaps stay stable at shallow angles.
uniform sampler2D station_cover : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec4 station_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float station_shade : hint_range(0.0, 1.0) = 0.0;

float station_light(vec2 point) {
	vec2 uv = (point - station_rect.xy) / station_rect.zw;
	float cover = texture(station_cover, uv).r;
	return 1.0 - station_shade * cover;
}

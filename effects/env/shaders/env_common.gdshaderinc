// Shared helpers for FX-03 environment shaders (hashes and a 3x5 pixel glyph font).

float env_hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float env_hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Per-instance phase from the node position, so copies of one module do not blink in sync.
float env_instance_phase(vec3 node_position_world) {
	return env_hash21(node_position_world.xz * 1.37 + vec2(node_position_world.y * 3.1, 7.7));
}

// 3x5 glyph bitmasks, bit 14 = top-left, read left-to-right, top-to-bottom.
// 0-9, A-F, then block/garbage shapes (16-20) and '?' (21).
int env_glyph_bits(int g) {
	int table[22] = int[22](
		31599, 11415, 29671, 29647, 23497, 31183, 31215, 29257, 31727, 31695,
		11245, 27566, 14627, 27502, 31207, 31204,
		32767, 21845, 10922, 4644, 448, 29378
	);
	return table[clamp(g, 0, 21)];
}

// Returns 1.0 where glyph `g` is lit at cell-local coordinate `p` (0..1 in both axes, y down).
float env_glyph(int g, vec2 p) {
	if (p.x < 0.0 || p.x >= 1.0 || p.y < 0.0 || p.y >= 1.0) {
		return 0.0;
	}
	int gx = int(floor(p.x * 3.0));
	int gy = int(floor(p.y * 5.0));
	int bit = 14 - (gy * 3 + gx);
	return float((env_glyph_bits(g) >> bit) & 1);
}

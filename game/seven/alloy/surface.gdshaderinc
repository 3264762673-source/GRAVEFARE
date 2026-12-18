// Linear masks. The caller supplies coordinates attached to the mesh, never
// the screen. The same mask drives base colour, metalness and roughness.
float alloy_wear(float edge, float wear) {
	float exposed = clamp(edge, 0.0, 1.0) * clamp(wear, 0.0, 1.0);
	return smoothstep(0.32, 0.68, exposed);
}

// The exact endpoints matter on short grooves, especially with glow disabled.
float alloy_fill(float u, float progress) {
	float q = clamp(progress, 0.0, 1.0);
	if (q <= 0.0) {
		return 0.0;
	}
	if (q >= 1.0) {
		return 1.0;
	}
	return 1.0 - smoothstep(q - 0.02, q + 0.02, u);
}

vec3 alloy_slot(float slot, float u, float progress, vec3 tint, float intensity) {
	return tint * (clamp(slot, 0.0, 1.0) * alloy_fill(u, progress) * max(intensity, 0.0));
}

// A caller can show this as grayscale emission on black. No extra sampler
// or shared material state is required for previews.
float alloy_debug(int mode, float wear, float slot, float filled, float metal, float rough) {
	if (mode == 1) { return wear; }
	if (mode == 2) { return slot; }
	if (mode == 3) { return filled; }
	if (mode == 4) { return metal; }
	if (mode == 5) { return rough; }
	return 0.0;
}

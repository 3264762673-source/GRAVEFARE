// Height, vertical velocity, horizontal retention and accumulated travel.
// A floor under the event allows a single damped rebound. A missing deck
// never reflects the fragment in midair.
vec4 deck_flight(float drop, float launch, float age, bool chip) {
	float y = age * (launch - 6.1 * age);
	float vertical = launch - 12.2 * age;
	float slide = 1.0;
	float travel = age;
	if (drop >= 0.0 && y < -drop) {
		float impact = sqrt(launch * launch + 24.4 * drop);
		float after = max(0.0, (-vertical - impact) / 12.2);
		float bounce = impact * (chip ? 0.26 : 0.38);
		float hop = after * (bounce - 6.1 * after);
		y = -drop + max(0.0, hop);
		vertical = hop > 0.0 ? bounce - 12.2 * after : 0.0;
		slide = chip ? 0.31 : 0.56;
		travel -= (1.0 - slide) * after;
	}
	return vec4(y, vertical, slide, travel);
}

// A fragment moving towards the eye sweeps outwards at the edge of the
// display, even when its velocity has no camera-space lateral component.
vec2 projected_flight(vec3 velocity, vec3 point) {
	return velocity.xy - point.xy * (velocity.z / min(-0.04, point.z));
}

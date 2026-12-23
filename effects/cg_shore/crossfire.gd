extends RefCounted
## Authored from the original SevenGun muzzle at each BURSTS stamp. Follow
## the original aim line to the first skinned face at +46 ms. The five low
## misses reach the displaced Tideline mesh. The two rising misses have
## only a tracer guide. cg_strike_check regenerates the intersections.
const FLIGHT := 0.046
const SURF := [7540, 7700, 8160, 8330, 8490]
const MISS := [11170, 11330]
const FROM: Dictionary[int, Vector3] = {
	5530: Vector3(-1.72746, 1.30677, -0.08371),
	5700: Vector3(-1.56380, 1.30467, -0.34579),
	6080: Vector3(-1.25853, 1.28347, -0.87910),
	6250: Vector3(-0.75587, 1.32897, -1.04269),
	7540: Vector3(2.20319, 1.30902, -0.65103),
	7700: Vector3(2.10046, 1.31081, -0.34119),
	8160: Vector3(1.71451, 1.31683, 0.42381),
	8330: Vector3(1.38821, 1.32359, 0.76242),
	8490: Vector3(1.02974, 1.30926, 0.95624),
	9560: Vector3(-0.54697, 1.35080, 1.42642),
	9720: Vector3(-0.78499, 1.30939, 1.23753),
	10280: Vector3(-1.03291, 1.41369, 0.24670),
	10440: Vector3(-0.94406, 1.39505, -0.16679),
	10600: Vector3(-0.70305, 1.44380, -0.46948),
	11170: Vector3(-0.28120, 1.49387, -0.96753),
	11330: Vector3(-0.15244, 1.49413, -0.89247),
	11650: Vector3(-0.02998, 1.55031, -0.80562),
	11810: Vector3(0.02611, 1.56806, -0.79028),
}
const TO: Dictionary[int, Vector3] = {
	5530: Vector3(-3.65395, 1.01055, -4.13934),
	5700: Vector3(-3.65931, 1.01063, -4.13066),
	6080: Vector3(-3.70262, 1.00757, -4.17800),
	6250: Vector3(-3.41867, 1.03893, -4.13816),
	7540: Vector3(10.10672, -0.11037, -16.16484),
	7700: Vector3(9.90013, -0.01402, -16.14410),
	8160: Vector3(8.80602, 0.31352, -15.69348),
	8330: Vector3(8.67118, 0.41157, -15.59755),
	8490: Vector3(9.21839, 0.45809, -15.74669),
	9560: Vector3(2.26908, 1.19602, -2.36424),
	9720: Vector3(2.31496, 1.01642, -2.46522),
	10280: Vector3(-0.41716, 1.60861, -2.61069),
	10440: Vector3(-0.45049, 1.58775, -2.24791),
	10600: Vector3(-0.40260, 1.56805, -2.10690),
	11170: Vector3(-0.28196, 1.56193, -1.92924),
	11330: Vector3(-0.26997, 1.59301, -1.86078),
	11650: Vector3(-0.10479, 1.60085, -1.37487),
	11810: Vector3(-0.05653, 1.59319, -1.37908),
}

# Existing body hits, sampled on the nearest skinned vertex to the
# original marks. Never carry detached pieces with the falling body.
const CHIPS: Dictionary[int, Vector3] = {
	6820: Vector3(3.934466, 1.006130, -3.640699),
	8540: Vector3(3.756396, 0.423229, -4.906028),
	9560: Vector3(2.404630, 1.006130, -2.251284),
	10650: Vector3(2.404406, 1.150913, -2.331238),
}

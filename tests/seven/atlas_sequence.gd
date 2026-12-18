extends SceneTree
## Rotate through three shared fallback cards. Repeating a variation value
## or moving to the next pooled card must still expose every silhouette.

const Test = preload("res://tests/doom/check_util.gd")
const Quad = preload("res://effects/d54/MuzzleFlashD54.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var util: RefCounted = Test.new(self)
	var cards: Array[Node3D] = []
	var profile: Resource = load("res://effects/weapons/profiles/bolter.tres")
	for i: int in 3:
		var card: Node3D = Quad.instantiate()
		root.add_child(card)
		cards.append(card)
	var previous: Array[int] = [-1, -1]
	var observed: int = 0
	for width: int in [4, 1, 2, 3, 4]:
		for cycle: int in 150:
			var side: Dictionary = {}
			var front: Dictionary = {}
			for i: int in width:
				var current: Node3D = cards[observed % cards.size()]
				current.cell_count = width
				current.fire(
						profile,
						Transform3D.IDENTITY,
						null,
						0.5 if cycle % 2 else float(i) / width
				)
				var pair: Array[int] = current.last_cells
				side[pair[0]] = true
				front[pair[1]] = true
				for face: int in 2:
					util.check(pair[face] >= 0 and pair[face] < width, "cell inside sheet")
					if width > 1:
						util.check(
								previous[face] != pair[face],
								"different silhouette across pool boundary"
						)
				previous = pair
				observed += 1
				current.stop()
			util.check(side.size() == width and front.size() == width, "complete shuffled sets")
	for card: Node3D in cards:
		card.free()
	util.data["events"] = observed
	await process_frame
	util.finish("ATLAS_SEQUENCE_RESULT")

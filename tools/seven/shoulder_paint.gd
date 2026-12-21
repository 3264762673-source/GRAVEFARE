extends SceneTree
## Bake two bands on the outer shells in the HD marine's bind pose.
## Rasterize the actual model UVs. Interior armour, pack and undersuit stay blank.
const SIZE := 1024
const DEST := "res://game/induction/ShoulderBands.res"


func _initialize() -> void:
	var marine: Node = load("res://assets/models/V2-MARINE/V2-MARINE.tscn").instantiate()
	var part := marine.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var data := part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var mask := Image.create(SIZE, SIZE, false, Image.FORMAT_R8)
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i+1]
		var c := indices[i+2]
		var p := points[a]
		var q := points[b]
		var r := points[c]
		if maxf(p.y,maxf(q.y,r.y)) < 1.43 or maxf(absf(p.x),maxf(absf(q.x),absf(r.x))) < 0.31:
			continue
		var origin := uv[a]*SIZE
		var u := uv[b]*SIZE
		var v := uv[c]*SIZE
		var basis := Transform2D(u-origin, v-origin, origin)
		if absf(basis.determinant()) < 0.0001:
			continue
		var inverse := basis.affine_inverse()
		var lo := Vector2i(origin.min(u).min(v).floor().max(Vector2.ZERO))
		var hi := Vector2i(origin.max(u).max(v).ceil().min(Vector2.ONE*SIZE))
		for y in range(lo.y, hi.y):
			for x in range(lo.x, hi.x):
				var w := inverse * Vector2(x+0.5,y+0.5)
				if w.x < 0 or w.y < 0 or w.x+w.y > 1:
					continue
				var at := p+(q-p)*w.x+(r-p)*w.y
				var dist := absf(at.x)
				if at.y < 1.435 or absf(at.z-0.06) > 0.198:
					continue
				if (dist > 0.318 and dist < 0.389) or (dist > 0.407 and dist < 0.429):
					mask.set_pixel(x,y,Color(0.74,0,0))
	mask.generate_mipmaps()
	var result := ResourceSaver.save(ImageTexture.create_from_image(mask),DEST,ResourceSaver.FLAG_COMPRESS)
	print("SHOULDER_MASK_RESULT ", result)
	marine.free()
	quit(result)

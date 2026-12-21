extends SceneTree
## Bake a linear data texture from the four adopted skin meshes.
## Red and green store tangent slopes, blue roughness, alpha luminous tissue.
const SIZE := 512


func _initialize() -> void:
	for species: String in ["XENO", "BRUTE", "SPITTER", "BLOATER"]:
		var base := "res://assets/models/V2-%s/V2-%s" % [species, species]
		var actor: Node = load(base+".tscn").instantiate()
		var model := actor.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
		var source := Image.load_from_file(base+"_Material_0_baseColor.jpg")
		source.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
		var data := model.mesh.surface_get_arrays(0)
		var pos: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
		var index: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		var atlas := Image.create(SIZE,SIZE,false,Image.FORMAT_RGBA8)
		atlas.fill(Color(.5,.5,.56,0))
		for i in range(0,index.size(),3):
			var a := index[i]
			var b := index[i+1]
			var c := index[i+2]
			var p := uv[a]*SIZE
			var q := uv[b]*SIZE
			var r := uv[c]*SIZE
			var chart := Transform2D(q-p,r-p,p)
			if absf(chart.determinant()) < .00001:
				continue
			var inv := chart.affine_inverse()
			var lo := Vector2i(p.min(q).min(r).floor().max(Vector2.ZERO))
			var hi := Vector2i(p.max(q).max(r).ceil().min(Vector2.ONE*SIZE))
			for y in range(lo.y,hi.y):
				for x in range(lo.x,hi.x):
					var f := inv*Vector2(x+.5,y+.5)
					if minf(f.x,f.y) < 0 or f.x+f.y > 1:
						continue
					var local := pos[a]+(pos[b]-pos[a])*f.x+(pos[c]-pos[a])*f.y
					var paint := source.get_pixel(x,y)
					var dx := source.get_pixel(maxi(0,x-1),y).get_luminance()-source.get_pixel(mini(SIZE-1,x+1),y).get_luminance()
					var dy := source.get_pixel(x,mini(SIZE-1,y+1)).get_luminance()-source.get_pixel(x,maxi(0,y-1)).get_luminance()
					var wet := smoothstep(.11,.6,paint.r)
					var light := _organ(local,paint,species)
					atlas.set_pixel(x,y,Color(.5+dx*.38,.5+dy*.38,.57-.29*wet-.08*light,light))
		atlas.generate_mipmaps()
		var path := "res://game/induction/creatures/%s_shell.res" % species.to_lower()
		var error := ResourceSaver.save(ImageTexture.create_from_image(atlas),path,ResourceSaver.FLAG_COMPRESS)
		actor.free()
		if error != OK:
			quit(error)
			return
	print("CARAPACE_RESULT maps=4 failures=0")
	quit()


func _organ(p: Vector3, colour: Color, kind: String) -> float:
	var x := absf(p.x)
	if kind == "SPITTER":
		return smoothstep(.27,.59,colour.g)*smoothstep(.12,.31,p.z)*(1.-smoothstep(.10,.15,x))
	if kind == "BLOATER":
		var pore := .48+.52*sin(66.*p.x+9.*sin(p.y*8.))*cos(49.*p.y+18.*p.z)
		return smoothstep(.31,.57,colour.r-colour.b)*(.21+.57*pore)
	var brute := kind == "BRUTE"
	var h := 1.375 if brute else 1.40
	var eye := Vector2((x-.058)/.049,(p.y-h-.49*(x-.058))/.017).length()
	var face := smoothstep(.18,.258,p.z)
	var slit := (1.-smoothstep(.48,1.18,eye))*face
	var seam := smoothstep(.22,.28,p.z)*(1.-smoothstep(.005,.014,absf(p.y-h+.057-.26*x)))
	return maxf(slit,.47*seam*smoothstep(.018,.055,x)*(1.-smoothstep(.09,.13,x)))

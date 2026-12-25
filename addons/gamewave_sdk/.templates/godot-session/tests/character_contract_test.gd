extends SceneTree
const Fixture := preload("player_fixture.gd")
class CountingAppearance extends Character:
	var requests := 0
	func load_description(_value: CharacterDescription) -> Error:
		requests += 1
		return OK
func _initialize() -> void: run.call_deferred()
func run() -> void:
	var actor := Fixture.create()
	root.add_child(actor)
	assert(actor.description.model_id == CharacterDescription.DEFAULT_MODEL_ID)
	assert(actor.character is Character and actor.character.get_parent() == actor)
	assert(EntitySync.find_on(actor) != null)
	assert(not actor.has_method("_move_tick") and not actor.character.has_method("_move_tick"))
	actor.die()
	assert(actor.dead)
	# Replacement requires a session; an offline lifecycle never mutates a body.
	actor.respawn(Vector3(1,2,3))
	assert(actor.dead and actor.position == Vector3.ZERO)
	var appearance := Character.new()
	root.add_child(appearance)
	assert(await appearance.load_description(CharacterDescription.default_avatar()) == OK)
	appearance.play("gw:death")
	await process_frame
	assert(appearance._view._player.current_animation == appearance._view._animations["death"])
	var raw := {"kind": "builtin", "model_id": "gw.block.v1", "parameters": {}}
	assert(CharacterDescription.from_wire(raw) == null)
	# No presentation nodes or downloads exist in authority-only instances.
	assert(actor._appearance==null and actor._audio==null)
	assert(actor.get_children().filter(func(n: Node)->bool:return n is MeshInstance3D or n is HTTPRequest).is_empty())
	# External state is detached; mutation cannot bleed into another avatar.
	var other:=Character.new(); root.add_child(other)
	await other.load_description(CharacterDescription.default_avatar())
	appearance.play("gw:wave_forward")
	assert(other._view._player.current_animation == other._view._animations["idle"])
	var replacement := CharacterDescription.from_wire({"kind":"factory","model_id":"gw.tank.v1","parameters":{"body_color":"ff0000"}})
	assert(await appearance.load_description(replacement)==OK)
	assert(other._description.model_id == CharacterDescription.DEFAULT_MODEL_ID and other._description.parameters.is_empty())
	# Description and envelope decoders reject invalid versions and fields.
	var state:={"version":CharacterState.VERSION,"entry_phase":1,"entry_fallback":false,"generation":1,"map_epoch":1,"period":0,"sequence":1,"tick":12,"description":replacement.to_wire(),"revision":"3","profile_status":"ready","grounded":true,"dead":false,"life":0,"action":"gw:wave_forward","action_instance":1,"action_start":10,"duration":2.0}
	assert(CharacterState.decode(state,CharacterDefinition.new())!=null)
	state.version=CharacterState.VERSION+1; assert(CharacterState.decode(state,CharacterDefinition.new())==null)
	state.version=CharacterState.VERSION;state.grounded=1; assert(CharacterState.decode(state,CharacterDefinition.new())==null)
	# Never submit a real appearance while waiting for an authoritative baseline.
	var presented := Fixture.create()
	root.add_child(presented)
	var counted := CountingAppearance.new()
	presented.add_child(counted)
	presented._appearance=counted
	state.grounded=true;state.description=CharacterDescription.default_avatar().to_wire()
	state.profile_status="loading"
	presented.accept_state(CharacterState.decode(state,CharacterDefinition.new()))
	assert(counted.requests==0)
	state.profile_status="ready"
	presented.accept_state(CharacterState.decode(state,CharacterDefinition.new()))
	assert(counted.requests==1)
	presented.accept_state(CharacterState.decode(state,CharacterDefinition.new()))
	assert(counted.requests==1)
	state.profile_status="loading"
	presented.accept_state(CharacterState.decode(state,CharacterDefinition.new()))
	assert(counted.requests==1)
	state.profile_status="unavailable"
	state.description=replacement.to_wire()
	presented.accept_state(CharacterState.decode(state,CharacterDefinition.new()))
	assert(counted.requests==1) # Unavailable waits for timeout fallback, not a selected load.
	state.profile_status="ready"
	presented.accept_state(CharacterState.decode(state,CharacterDefinition.new()))
	assert(counted.requests==2)
	presented.queue_free()
	var factory:={"kind":"factory","model_id":"game.tank","parameters":{}}
	assert(CharacterDescription.from_wire(factory)!=null)
	factory.asset=null;assert(CharacterDescription.from_wire(factory)==null)
	var invalids: Array=[{"buffers":42},{"meshes":null},{"meshes":[{"primitives":"wrong"}]},{"skins":[{"joints":"wrong"}]}]
	for malformed: Dictionary in invalids:
		var bytes:=_glb(malformed)
		assert(not CharacterAssetLoader.verify(bytes,_digest(bytes)))
	# Asset budgets are checked before importer allocation.
	assert(CharacterAssetLoader._image_dimensions(PackedByteArray([137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82,0,0,16,0,0,0,16,0]),"image/png")==Vector2i(4096,4096))
	other.queue_free()
	print("CHARACTER_CONTRACT_PASS")
	actor.queue_free(); appearance.queue_free()
	await process_frame
	quit()

func _digest(bytes: PackedByteArray) -> String:
	var hash:=HashingContext.new();hash.start(HashingContext.HASH_SHA256);hash.update(bytes);return hash.finish().hex_encode()
func _glb(raw: Dictionary) -> PackedByteArray:
	var json:=JSON.stringify(raw).to_utf8_buffer()
	while json.size()%4:json.append(32)
	var bytes:=PackedByteArray();bytes.resize(20)
	bytes.encode_u32(0,0x46546c67);bytes.encode_u32(4,2);bytes.encode_u32(8,20+json.size());bytes.encode_u32(12,json.size());bytes.encode_u32(16,0x4e4f534a);bytes.append_array(json)
	return bytes

## Game-owned capabilities. Descriptions cannot change movement or collision.
##
## Build identical values on client and server, in the game-owned Player scene before adding its [Player3D] component; the component copies the definition in [code]_ready()[/code]. The platform user profile holds appearance only and cannot set speed, collision, health or code. Add entries to [member providers] individually to retain the stock appearances.
class_name CharacterDefinition
extends Resource
## Where a [Player3D] gets its appearance: [code]USER_PROFILE[/code] reads the bound player's selected account appearance, [code]FIXED[/code] uses [member appearance_override], [code]GAME[/code] leaves it to game code ([method Player3D.set_appearance]).
enum AppearanceSource {
	## Resolve the verified player's current Heimdall appearance on the server.
	USER_PROFILE,
	## Use the installed appearance override.
	FIXED,
	## Wait for server game code to supply a description.
	GAME,
}
## Selects the appearance source; see [enum AppearanceSource].
##
## Only the server resolves the authoritative appearance; clients never read other accounts' profiles. [code]GAME[/code] stays visually pending until server game code supplies a valid description. An invalid fixed description emits [signal Player3D.profile_unavailable] with [code]APPEARANCE_CONFIG_INVALID[/code]. The policy is game configuration, not something clients can set through profile JSON.
@export var appearance_source: AppearanceSource = AppearanceSource.USER_PROFILE
## Presentation-only horizontal speed threshold for switching walk to run.
@export var run_animation_threshold := 13.0
## With [code]FIXED[/code] this is the description to use, for example [code]{"kind": "factory", "model_id": "gw.tank.v1", "parameters": {}}[/code]. With [code]USER_PROFILE[/code] a non-empty value replaces the profile description; the saved profile is not modified. The stock tank [code]{"kind": "factory", "model_id": "gw.tank.v1", "parameters": {"body_color": "668877"}}[/code]; a GLB is [code]{"kind": "glb", "model_id", "asset": {"url", "sha256", "format": "glb"}, "animation_bindings": {...}}[/code].
@export var appearance_override: Dictionary = {}
## Register a [GWBlockMotionClip] under a game action ID (for example [code]mygame:mine[/code]) and add its duration to [member action_durations]; the provider determines how to play it. Clips are installed game content, never executable profile JSON. A game-owned compatible provider can consume these clips. Stock wardrobe models use their own animations.
@export var block_motions: Dictionary[String, GWBlockMotionClip] = {}
## Per-model map from action IDs to embedded clip names.
##
## Overrides the profile [code]animation_bindings[/code] (which give standard motion defaults) and may map game-specific action IDs. Static GLBs stay static: unsupported actions are not played.
@export var glb_bindings: Dictionary = {}
## Per-model slot -> {bone: String, transform: Transform3D}; installed game data.
##
## Bone attachments: slot to [code]{bone, transform}[/code]. Obtain a socket from [method Character.socket] and parent a weapon visual to it.
@export var glb_sockets: Dictionary = {}
## Registered, installed scripts extending CharacterProvider; never downloaded.
##
## The stock dictionary supplies [code]gw.avatar.default.v1[/code] and [code]gw.tank.v1[/code]. An ID present in both [member providers] and the appearance registrations fails with [code]MODEL_REGISTRATION_CONFLICT[/code]. A host that has not registered the model ID reports [code]MODEL_UNSUPPORTED[/code]; invalid parameters report [code]MODEL_PARAMETERS_INVALID[/code]. Ship provider scripts and scenes with the game: a network description can never download code.
@export var providers: Dictionary[String, Script] = {
	"gw.tank.v1": preload("res://addons/gamewave_sdk/character/appearance/providers/tank.gd"),
	CharacterDescription.DEFAULT_MODEL_ID: preload("res://addons/gamewave_sdk/character/appearance/heimdall/avatar_provider.gd")
}
## Duration in seconds of each timed action that [method Player3D.play_action] accepts. Durations must be in (0, 30].
@export var action_durations: Dictionary[String, float] = {"gw:wave_forward":2.0, "gw:dance":4.0, "gw:punch":0.64, "gw:death":1.0}
## Exact CDN host of every GLB; otherwise loading fails with [code]ASSET_HOST_REJECTED[/code]. The loader also checks scheme, size, SHA-256 digest and GLB structure and rejects external resources; enable CORS for Web. Downloaded GLBs are cached automatically (verified files by SHA-256 plus a bounded in-process cache of decoded scenes); host and hash checks always run before an asset reaches the cache.
@export var allowed_asset_hosts: PackedStringArray = ["static-oss.neon-arcade.ai", "static-s3.neon-arcade.ai"]
## Debug-only switch for local HTTP fixtures.
@export var allow_local_assets := false
## Optional game-owned bone clips for compatible downloaded and shared-rig characters.
## The library only changes presentation and may be omitted.
@export var motion_library: AnimationLibrary
## Map game action IDs to clip names in [member motion_library] across compatible rigs.
@export var motion_bindings: Dictionary[String, String] = {}
## Played by the Character's [AudioStreamPlayer3D] on visual motion changes. No audio files ship by default; footstep markers and hit sounds remain game features.
@export var sounds: Dictionary[String, AudioStream] = {}

## Returns the description parsed from [member appearance_override], or null when the override is empty or invalid.
func description() -> CharacterDescription:
	var model_id: Variant = appearance_override.get("model_id")
	if model_id is String and _model_exists(model_id):
		return CharacterDescription.from_wire(appearance_override)
	return CharacterDescription._from_saved_selection(appearance_override)
## Returns whether [param action] is a built-in action, a [member block_motions] clip, or listed in [member action_durations].
func supports(action: String) -> bool:
	return action in CharacterDescription.ACTIONS or block_motions.has(action) or action_durations.has(action)

## Per-definition registry of installed appearances by model ID, filled by [method register_provider], [method register_scene] and [method register_glb]. Scripts and scenes are installed with the game, never fetched.
@export var appearances: Dictionary[String, CharacterRegistration] = {}

## Select a fixed built-in or registered appearance before creating Characters.
## Clients wait without a provisional model until the server-confirmed selection loads.
## Failure emits the normal error signal; first entry waits for its appearance deadline before fallback.
## Failure leaves the existing source and description unchanged.
func use_fixed_appearance(model_id: String = CharacterDescription.DEFAULT_MODEL_ID, parameters: Dictionary = {}) -> Error:
	if not _model_exists(model_id): return ERR_DOES_NOT_EXIST
	if providers.has(model_id) and appearances.has(model_id): return ERR_ALREADY_EXISTS
	var registration: CharacterRegistration = appearances.get(model_id)
	if registration != null and registration.kind == CharacterRegistration.Kind.GLB and not parameters.is_empty():
		return ERR_INVALID_PARAMETER
	var selected := CharacterDescription.from_wire({"kind": "factory", "model_id": model_id, "parameters": parameters})
	if selected == null: return ERR_INVALID_PARAMETER
	appearance_override = selected.to_wire()
	appearance_source = AppearanceSource.FIXED
	return OK

## Registers an installed [CharacterProvider] script under [param model_id].
## Returns [constant ERR_ALREADY_EXISTS] if the ID is taken, [constant ERR_INVALID_PARAMETER] for an invalid ID or a script that is not instantiable or does not extend [CharacterProvider]; otherwise [constant OK].
##
## A provider script extends [CharacterProvider], validates parameters in [code]configure(parameters)[/code] (return [constant ERR_INVALID_PARAMETER] to reject), builds its nodes and implements the motions and sockets it supports. A duplicate ID, including the stock IDs [code]gw.avatar.default.v1[/code] and [code]gw.tank.v1[/code], is never overwritten.
func register_provider(model_id: String, script: Script) -> Error:
	if not _available_model_id(model_id): return ERR_ALREADY_EXISTS if _model_exists(model_id) else ERR_INVALID_PARAMETER
	if script == null or not script.can_instantiate(): return ERR_INVALID_PARAMETER
	var base: Script = script
	var provider_base := preload("res://addons/gamewave_sdk/character/appearance/provider.gd")
	while base != null and base != provider_base:
		base = base.get_base_script()
	if base == null: return ERR_INVALID_PARAMETER
	var entry := CharacterRegistration.new()
	entry.kind = CharacterRegistration.Kind.PROVIDER
	entry.provider_script = script
	appearances[model_id] = entry
	return OK

## Registers a [PackedScene] appearance under [param model_id]. [param animations] maps action IDs to animation names, [param sockets] maps slot names to node paths, and [param animation_player] locates the [AnimationPlayer].
## Returns [constant ERR_ALREADY_EXISTS] if the ID is taken and [constant ERR_INVALID_PARAMETER] for an invalid ID, scene or mapping; otherwise [constant OK].
##
## The scene root extends [Node3D]. An optional [code]configure(parameters: Dictionary) -> Error[/code] runs before the scene enters the tree; non-empty parameters are rejected if the scene has no such method. Animations resolve through the first [AnimationPlayer], or through [param animation_player]; socket paths are relative to the scene root. Durations of game actions still belong in [member action_durations]. Select the entry with [code]{"kind":"factory","model_id":"mygame.robot.v1","parameters":{}}[/code].
func register_scene(model_id: String, scene: PackedScene, animations: Dictionary = {}, sockets: Dictionary = {}, animation_player: NodePath = NodePath()) -> Error:
	if not _available_model_id(model_id): return ERR_ALREADY_EXISTS if _model_exists(model_id) else ERR_INVALID_PARAMETER
	if scene == null or not scene.can_instantiate(): return ERR_INVALID_PARAMETER
	var entry := CharacterRegistration.new()
	entry.kind = CharacterRegistration.Kind.SCENE
	entry.scene = scene
	entry.animation_player = animation_player
	for action: Variant in animations:
		if not action is String or action.is_empty() or not animations[action] is String or animations[action].is_empty(): return ERR_INVALID_PARAMETER
		entry.animations[action] = animations[action]
	for slot: Variant in sockets:
		if not slot is String or slot.is_empty() or not (sockets[slot] is NodePath or sockets[slot] is String): return ERR_INVALID_PARAMETER
		var path := NodePath(sockets[slot])
		if path.is_empty(): return ERR_INVALID_PARAMETER
		entry.sockets[slot] = path
	appearances[model_id] = entry
	return OK

## Registers a GLB appearance under [param model_id] from a wire-format description ([param description_wire]); its [code]model_id[/code] is replaced by the registry ID. Network callers select it with [code]{kind: "factory", model_id: id, parameters: {}}[/code].
## Returns [constant ERR_ALREADY_EXISTS] if the ID is taken and [constant ERR_INVALID_PARAMETER] if the description is not a valid GLB description; otherwise [constant OK].
##
## Lets callers select the GLB with a short factory ID and empty parameters. It keeps the host, integrity and cancellation checks of direct GLBs.
func register_glb(model_id: String, description_wire: Dictionary) -> Error:
	if not _available_model_id(model_id): return ERR_ALREADY_EXISTS if _model_exists(model_id) else ERR_INVALID_PARAMETER
	var wire := description_wire.duplicate(true)
	wire["model_id"] = model_id
	var descriptor := CharacterDescription.from_wire(wire)
	if descriptor == null or descriptor.kind != "glb": return ERR_INVALID_PARAMETER
	var entry := CharacterRegistration.new()
	entry.kind = CharacterRegistration.Kind.GLB
	entry.glb_description = descriptor.to_wire()
	appearances[model_id] = entry
	return OK

## Returns a detached copy of the registration for [param model_id], or null if none exists or the ID is registered both here and in [member providers].
func appearance_registration(model_id: String) -> CharacterRegistration:
	# A legacy dictionary mutation must not silently shadow a registration.
	if providers.has(model_id) and appearances.has(model_id): return null
	var entry: CharacterRegistration = appearances.get(model_id)
	return entry.detached_copy() if entry != null else null

func _model_exists(model_id: String) -> bool:
	return providers.has(model_id) or appearances.has(model_id)

func _available_model_id(model_id: String) -> bool:
	return CharacterDescription._identifier(model_id) and not _model_exists(model_id)

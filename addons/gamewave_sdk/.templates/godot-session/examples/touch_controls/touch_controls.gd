extends Control

## An editable game UI using only public PlayerControls input interfaces.
signal cancellation_requested

const Region := preload("touch_region.gd")
@export var preview_on_desktop := false
@export var show_run := false

var controls: PlayerControls
@onready var safe_area: Control = $SafeArea
@onready var movement: Region = $SafeArea/Movement
@onready var look: Region = $SafeArea/Look
@onready var jump: Region = $SafeArea/Jump
@onready var run: Region = $SafeArea/Run
@onready var primary: Region = $SafeArea/Primary
@onready var secondary: Region = $SafeArea/Secondary
var _regions: Array[Region] = []

func _ready() -> void:
	_regions.assign([movement, look, jump, run, primary, secondary])
	for region: Region in _regions:
		region.changed.connect(_changed)
		region.cancellation_requested.connect(func() -> void: cancellation_requested.emit())
	get_viewport().size_changed.connect(_layout)
	i18n.language_changed.connect(_translate)
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree(): cancellation_requested.emit())
	_translate()
	apply_visibility()

func bind(value: PlayerControls) -> void:
	if is_instance_valid(controls) and controls.touch_canceled.is_connected(_touch_canceled):
		controls.touch_canceled.disconnect(_touch_canceled)
	controls = value
	for region: Region in _regions:
		region.reset_local()
		region.controls = value
	if is_instance_valid(controls): controls.touch_canceled.connect(_touch_canceled)
	_layout()

func apply_visibility() -> void:
	run.visible = show_run
	visible = preview_on_desktop or DisplayServer.is_touchscreen_available()

func _changed(region: Region) -> void:
	if not is_instance_valid(controls): return
	if region.kind == Region.Kind.ACTION:
		controls.set_virtual_action(region.action, region.finger != -1)
	elif region.kind != Region.Kind.LOOK:
		controls.set_virtual_input(movement.value, run.finger != -1, jump.finger != -1)

func _touch_canceled(control: Control, _index: int) -> void:
	if control in _regions: (control as Region).reset_local()

func _layout() -> void:
	if not is_instance_valid(controls): return
	# Region positions/sizes remain editable in the scene; only the safe-area parent moves.
	var safe := controls.get_touch_regions().safe_area
	if not safe.has_area(): return
	var factor := minf(1.0, minf(safe.size.x / 960.0, safe.size.y / 540.0))
	safe_area.position = safe.position
	safe_area.size = safe.size / factor
	safe_area.scale = Vector2.ONE * factor

func _translate() -> void:
	$SafeArea/Movement/Label.text = i18n.text("touch.move", "MOVE")
	$SafeArea/Jump/Label.text = i18n.text("touch.jump", "JUMP")
	$SafeArea/Run/Label.text = i18n.text("touch.run", "RUN")
	$SafeArea/Primary/Label.text = i18n.text("touch.pulse", "PULSE")
	$SafeArea/Secondary/Label.text = i18n.text("touch.mark", "MARK")
	$SafeArea/LookHint.text = i18n.text("touch.look", "DRAG TO LOOK")

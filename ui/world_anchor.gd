extends Container
## 把一块 UI 钉在 3D 位置上：每帧把目标点投影到屏幕，让本节点的 pivot 点落在投影点上。
## 名牌、气泡、数值这类跟着场景物体走的 UI 都用它，不要按屏幕比例手摆：
## 屏幕比例一变、镜头一调，手摆的位置就和 3D 物体错开。
##
##   var anchor := WorldAnchor.new()
##   anchor.world_position = seat_position      # 或设 target 跟随节点，world_position 作偏移
##   anchor.pivot = Vector2(1, 0.5)              # 本节点右边中点对准投影点，即放在目标左侧
##   anchor.screen_offset = Vector2(-16, 0)
##   UiKit.world(hud).add_child(anchor)            # 放在 HUD 最底层，不会盖住面板和菜单
##   anchor.add_child(content)

var target: Node3D
var world_position := Vector3.ZERO
var pivot := Vector2(0.5, 0.5)
var screen_offset := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		for child in get_children():
			if child is Control:
				fit_child_in_rect(child, Rect2(Vector2.ZERO, size))


func _get_minimum_size() -> Vector2:
	var result := Vector2.ZERO
	for child in get_children():
		if child is Control and child.visible:
			result = result.max(child.get_combined_minimum_size())
	return result


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var point := world_position if target == null else target.global_position + world_position
	reset_size()
	if camera.is_position_behind(point):
		position = Vector2(-100000, -100000)
		return
	var screen := camera.unproject_position(point)
	var parent_item := get_parent() as CanvasItem
	var local := parent_item.get_global_transform_with_canvas().affine_inverse() * screen if parent_item else screen
	position = (local - size * pivot + screen_offset).round()

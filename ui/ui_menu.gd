extends Control
## 菜单类界面的根节点：弹窗、背包、对话选项、商店，凡是要用键盘或手柄操作的界面都放在它下面。
##
## 规则（给 agent）：
## - HUD 根节点禁用了焦点：游戏进行中按空格、回车不会误触屏幕上的按钮。菜单在这里重新打开焦点。
## - 显示时焦点自动落到 default_focus；没设就是第一个可用的按钮或格子（跳过禁用的按钮和页签）。
##   隐藏时还给打开前的控件。直接 show()/hide() 就行，不用自己 grab_focus。
##   用鼠标打开时焦点框先不显示，按方向键才出现。
## - 菜单可以叠放（背包上再弹「确认丢弃」）：只有最上面一层接焦点和 Esc，底下的暂时禁用焦点，
##   上面那层关掉后恢复。
## - Esc / 手柄 B 发 cancelled；close_on_cancel 为真时顺便关闭。
## - 菜单打开期间，游戏自己的输入（移动、攻击、蓄力）要停：暂停游戏或在输入处理里判断菜单是否打开。
##   本节点的 process_mode 是 ALWAYS，游戏用 get_tree().paused 暂停时菜单照样能操作。

signal cancelled

var default_focus: Control
var close_on_cancel := true
var _previous: Control
var _opened_by_pointer := true

## 正在显示的菜单，按打开顺序；最后一个是最上层。
static var _open: Array[Control] = []


func _init() -> void:
	focus_behavior_recursive = Control.FOCUS_BEHAVIOR_ENABLED
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	visibility_changed.connect(_on_visibility_changed)
	tree_exiting.connect(_close.bind(false))
	if is_visible_in_tree():
		_on_visibility_changed()


## 是不是最上面一层（没被别的菜单盖住）。
func is_top() -> bool:
	return not _open.is_empty() and _open.back() == self


func _input(event: InputEvent) -> void:
	# 只记录最近一次输入来自指针还是键盘手柄，决定打开时要不要显示焦点框。
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		_opened_by_pointer = true
	elif event is InputEventKey or event is InputEventJoypadButton:
		_opened_by_pointer = false


func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		if _open.has(self):
			return
		var owner_now := get_viewport().gui_get_focus_owner()
		if owner_now == null or not is_ancestor_of(owner_now):
			_previous = owner_now
		if not _open.is_empty():
			_open.back().focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		_open.append(self)
		focus_behavior_recursive = Control.FOCUS_BEHAVIOR_ENABLED
		_focus_default.call_deferred()
	else:
		_close()


## 从打开的菜单里移除自己；原来是最上层时恢复下面一层的焦点，并把焦点还给打开前的控件。
## 离开场景树时（restore 为假）不还焦点：那个控件多半也正在被释放。
func _close(restore := true) -> void:
	if not _open.has(self):
		return
	var was_top := is_top()
	_open.erase(self)
	if not was_top:
		return
	if not _open.is_empty():
		_open.back().focus_behavior_recursive = Control.FOCUS_BEHAVIOR_ENABLED
	var back := _previous
	_previous = null
	if restore and is_instance_valid(back) and back.is_visible_in_tree():
		back.grab_focus(_opened_by_pointer)


func _focus_default() -> void:
	if not is_visible_in_tree() or not is_top():
		return
	var target := default_focus if is_instance_valid(default_focus) and default_focus.is_visible_in_tree() else first_focusable(self)
	if target:
		target.grab_focus(_opened_by_pointer)


static func first_focusable(node: Node) -> Control:
	for child in node.get_children():
		var control := child as Control
		if control == null or not control.visible:
			continue
		# 只认键盘能走到的控件：4.7 的 Label、RichTextLabel 默认是 FOCUS_ACCESSIBILITY（只给读屏软件）。
		# 跳过禁用的按钮；页签条不当初始焦点，打开背包时焦点应该在格子上。
		var usable: bool = control.get_focus_mode_with_override() == Control.FOCUS_ALL and not (control is BaseButton and control.disabled) and not control is TabBar
		if usable:
			return control
		var found := first_focusable(control)
		if found:
			return found
	return null


## 按钮不处理 ui_cancel，Esc 最后总会作为 unhandled 输入落到这里（mouse_filter 为 IGNORE 的
## 根节点本来就收不到 gui_input）。子节点先于父节点收到 unhandled 输入，菜单会抢在游戏的 Esc 暂停之前。
## 只有最上层处理；不自动关闭又没人接 cancelled 时：底下还有菜单就吞掉，免得关掉底下那层；
## 只有这一层就不拦，Esc 原样交给游戏。
func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not is_top() or not event.is_action_pressed("ui_cancel"):
		return
	if not close_on_cancel and cancelled.get_connections().is_empty():
		if _open.size() > 1:
			get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	cancelled.emit()
	if close_on_cancel:
		hide()

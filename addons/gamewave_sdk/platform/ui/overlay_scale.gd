## Internal responsive scale helper for SDK-owned CanvasLayer notices.
## Compensates for unscaled high-resolution and high-DPI viewports while
## preserving 1x proportions on scaled or low-baseline viewports.
extends RefCounted

const REFERENCE_SHORT_SIDE := 720.0
const MAX_PROPORTIONAL_SHORT_SIDE := 540.0
const MIN_SCALE := 1.0
const MAX_SCALE := 4.0
const MOBILE_BASE_DPI := 160.0
const DESKTOP_BASE_DPI := 96.0
const DEFAULT_FONT_SIZE := 16.0
const _PANEL_MARGIN := 20.0
const _PANEL_RADIUS := 20
const _BUTTON_MARGIN := 10.0
const _BUTTON_RADIUS := 14
const _BORDER_WIDTH := 4
const _BUTTON_STYLES: Array[String] = ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]


static func resolve(viewport: Viewport) -> float:
	if viewport == null:
		return MIN_SCALE
	var viewport_size := viewport.get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return MIN_SCALE
	var engine_scale := _engine_scale(viewport, viewport_size)
	var physical_size := viewport_size * engine_scale
	var screen_scale := 1.0
	var screen_dpi := 0
	if DisplayServer.get_name() != "headless" and DisplayServer.get_screen_count() > 0:
		var screen := DisplayServer.SCREEN_PRIMARY
		if viewport is Window:
			var current_screen := (viewport as Window).current_screen
			if current_screen >= 0 and current_screen < DisplayServer.get_screen_count():
				screen = current_screen
		screen_scale = DisplayServer.screen_get_scale(screen)
		screen_dpi = DisplayServer.screen_get_dpi(screen)
	var is_android := OS.has_feature("android")
	var is_mobile := is_android or OS.has_feature("ios") or OS.has_feature("mobile")
	var allow_hidpi := bool(ProjectSettings.get_setting("display/window/dpi/allow_hidpi", true))
	return compute(viewport_size, physical_size, screen_scale, screen_dpi, is_android, is_mobile, allow_hidpi)


static func _engine_scale(viewport: Viewport, viewport_size: Vector2) -> float:
	if viewport is Window:
		var window := viewport as Window
		if window.content_scale_mode == Window.CONTENT_SCALE_MODE_VIEWPORT:
			var window_size := Vector2(window.size)
			if window_size.x > 0.0 and window_size.y > 0.0:
				var ratio := minf(window_size.x / viewport_size.x, window_size.y / viewport_size.y)
				if window.content_scale_stretch == Window.CONTENT_SCALE_STRETCH_INTEGER and ratio >= 1.0:
					ratio = maxf(1.0, floorf(ratio))
				if ratio > 0.0:
					return ratio
	var stretch := viewport.get_stretch_transform().get_scale()
	var stretch_scale := minf(absf(stretch.x), absf(stretch.y))
	if stretch_scale > 0.0 and not is_equal_approx(stretch_scale, 1.0):
		return stretch_scale
	if viewport is Window:
		var window := viewport as Window
		var window_size := Vector2(window.size)
		if window_size.x > 0.0 and window_size.y > 0.0:
			var ratio := minf(window_size.x / viewport_size.x, window_size.y / viewport_size.y)
			if window.content_scale_stretch == Window.CONTENT_SCALE_STRETCH_INTEGER and ratio >= 1.0:
				ratio = maxf(1.0, floorf(ratio))
			if ratio > 0.0:
				return ratio
	return 1.0


static func compute(viewport_size: Vector2, physical_size: Vector2, screen_scale: float,
		screen_dpi: int, is_android: bool, is_mobile: bool, allow_hidpi: bool) -> float:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return MIN_SCALE
	var short_side := minf(viewport_size.x, viewport_size.y)
	var fit_cap := short_side / MAX_PROPORTIONAL_SHORT_SIDE
	if fit_cap <= MIN_SCALE:
		return MIN_SCALE
	var engine_scale := 1.0
	if physical_size.x > 0.0 and physical_size.y > 0.0:
		engine_scale = minf(physical_size.x / viewport_size.x, physical_size.y / viewport_size.y)
		if engine_scale <= 0.0:
			engine_scale = 1.0
	var physical_scale := 1.0
	if is_android or allow_hidpi:
		if is_mobile:
			var dpi_scale := float(screen_dpi) / MOBILE_BASE_DPI if screen_dpi > 0 else 1.0
			physical_scale = maxf(maxf(screen_scale, 1.0), dpi_scale)
		elif screen_scale > 1.0:
			physical_scale = screen_scale
		elif screen_dpi > 0:
			physical_scale = float(screen_dpi) / DESKTOP_BASE_DPI
	var display_scale := physical_scale / engine_scale
	var viewport_scale := short_side / REFERENCE_SHORT_SIDE
	return clampf(maxf(viewport_scale, display_scale), MIN_SCALE, minf(MAX_SCALE, fit_cap))


static func fit_scale(panel: Control, label: Label, action: Control, base_panel_width: float,
		outer_margin_x: float, top_inset_base: float, viewport_size: Vector2,
		target_scale: float, apply_scale: Callable) -> float:
	var desired := maxf(MIN_SCALE, target_scale)
	if not apply_scale.is_valid():
		return desired
	apply_scale.call(desired)
	if panel == null or desired <= MIN_SCALE + 0.001 or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return desired
	if _panel_fits(panel, label, action, base_panel_width, outer_margin_x, top_inset_base, viewport_size, desired):
		return desired
	var low := MIN_SCALE
	var high := desired
	apply_scale.call(low)
	if not _panel_fits(panel, label, action, base_panel_width, outer_margin_x, top_inset_base, viewport_size, low):
		return low
	for _step in 6:
		var mid := (low + high) * 0.5
		apply_scale.call(mid)
		if _panel_fits(panel, label, action, base_panel_width, outer_margin_x, top_inset_base, viewport_size, mid):
			low = mid
		else:
			high = mid
	apply_scale.call(low)
	return low


static func _panel_fits(panel: Control, label: Label, action: Control, base_panel_width: float,
		outer_margin_x: float, top_inset_base: float, viewport_size: Vector2, scale: float) -> bool:
	var prev_min_x := panel.custom_minimum_size.x
	panel.custom_minimum_size.x = 0.0
	var intrinsic := panel.get_combined_minimum_size()
	panel.custom_minimum_size.x = prev_min_x
	if intrinsic.x > viewport_size.x:
		return false
	var target_width := minf(base_panel_width * scale, maxf(100.0 * scale, viewport_size.x - outer_margin_x * scale))
	var planned_width := maxf(intrinsic.x, target_width)
	if planned_width > viewport_size.x:
		return false
	var panel_style := panel.get_theme_stylebox("panel")
	var panel_min := panel_style.get_minimum_size() if panel_style != null else Vector2.ZERO
	var extra_x := 0.0
	var extra_y := 0.0
	for child: Node in panel.get_children():
		if child is MarginContainer:
			var margin := child as MarginContainer
			extra_x = float(margin.get_theme_constant("margin_left") + margin.get_theme_constant("margin_right"))
			extra_y = float(margin.get_theme_constant("margin_top") + margin.get_theme_constant("margin_bottom"))
			break
	var text_height := 0.0
	if label != null and label.visible:
		var label_style := label.get_theme_stylebox("normal")
		var label_min := label_style.get_minimum_size() if label_style != null else Vector2.ZERO
		var text_width := maxf(1.0, planned_width - panel_min.x - extra_x - label_min.x)
		text_height = _measure_label_height(label, text_width) + label_min.y
	var action_height := action.get_combined_minimum_size().y if action != null and action.visible else 0.0
	var gap_height := 0.0
	if label != null and label.visible and action != null and action.visible and label.get_parent() is VBoxContainer:
		gap_height = float((label.get_parent() as VBoxContainer).get_theme_constant("separation"))
	var total_height := panel_min.y + extra_y + text_height + gap_height + action_height
	var available_height := viewport_size.y - (roundf(top_inset_base * scale) if top_inset_base > 0.0 else 0.0)
	return total_height <= available_height


static func _measure_label_height(label: Label, text_width: float) -> float:
	var font := label.get_theme_font("font")
	if font == null:
		return 0.0
	var font_size := label.get_theme_font_size("font_size")
	var line_spacing := float(maxi(0, label.get_theme_constant("line_spacing")))
	var para_spacing := float(maxi(0, label.get_theme_constant("paragraph_spacing")))
	var paragraphs := label.text.split("\n")
	var total := 0.0
	var total_lines := 0
	for p_idx in paragraphs.size():
		if p_idx > 0:
			total += para_spacing
		var para := TextParagraph.new()
		para.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		para.alignment = label.horizontal_alignment
		para.width = text_width
		if not paragraphs[p_idx].is_empty():
			para.add_string(paragraphs[p_idx], font, font_size)
		var lines := para.get_line_count()
		if lines <= 0:
			if total_lines > 0:
				total += line_spacing
			total += ceilf(font.get_height(font_size))
			total_lines += 1
		else:
			for i in lines:
				if total_lines > 0:
					total += line_spacing
				total += ceilf(para.get_line_size(i).y)
				total_lines += 1
	return total


static func scale_theme(base_theme: Theme, scale: float) -> Theme:
	if base_theme == null or scale <= 1.001:
		return base_theme
	var scaled := base_theme.duplicate(false) as Theme
	var base_default := base_theme.default_font_size if base_theme.default_font_size > 0 else int(DEFAULT_FONT_SIZE)
	scaled.default_font_size = _scaled_font_size(base_default, scale)
	for type_name: String in ["Label", "Button"]:
		if base_theme.has_font_size("font_size", type_name):
			var size := base_theme.get_font_size("font_size", type_name)
			if size > 0:
				scaled.set_font_size("font_size", type_name, _scaled_font_size(size, scale))
	if base_theme.has_stylebox("panel", "PanelContainer"):
		scaled.set_stylebox("panel", "PanelContainer",
			_scale_stylebox(base_theme.get_stylebox("panel", "PanelContainer"), scale, _PANEL_MARGIN, _PANEL_RADIUS))
	for style_name: String in _BUTTON_STYLES:
		if base_theme.has_stylebox(style_name, "Button"):
			scaled.set_stylebox(style_name, "Button",
				_scale_stylebox(base_theme.get_stylebox(style_name, "Button"), scale, _BUTTON_MARGIN, _BUTTON_RADIUS))
	return scaled


static func _scaled_font_size(base_size: int, scale: float) -> int:
	if base_size <= int(DEFAULT_FONT_SIZE):
		return maxi(1, roundi(float(base_size) * scale))
	# Preserve pre-scaled custom/project theme fonts without double-scaling.
	return maxi(base_size, roundi(DEFAULT_FONT_SIZE * scale))


static func _scaled_margin(base_margin: float, default_margin: float, scale: float) -> float:
	if base_margin <= default_margin:
		return roundf(base_margin * scale)
	# Preserve pre-scaled or spacious custom/project theme padding without compounding it.
	return maxf(base_margin, roundf(default_margin * scale))


static func scale_int(base_value: int, default_value: int, scale: float) -> int:
	if base_value <= default_value:
		return roundi(float(base_value) * scale)
	return maxi(base_value, roundi(float(default_value) * scale))


static func _scale_stylebox(source: StyleBox, scale: float, default_margin: float, default_radius: int) -> StyleBox:
	if source == null:
		return null
	var copy := source.duplicate() as StyleBox
	if copy.content_margin_left >= 0.0: copy.content_margin_left = _scaled_margin(copy.content_margin_left, default_margin, scale)
	if copy.content_margin_top >= 0.0: copy.content_margin_top = _scaled_margin(copy.content_margin_top, default_margin, scale)
	if copy.content_margin_right >= 0.0: copy.content_margin_right = _scaled_margin(copy.content_margin_right, default_margin, scale)
	if copy.content_margin_bottom >= 0.0: copy.content_margin_bottom = _scaled_margin(copy.content_margin_bottom, default_margin, scale)
	if copy is StyleBoxFlat:
		var flat := copy as StyleBoxFlat
		flat.corner_radius_top_left = scale_int(flat.corner_radius_top_left, default_radius, scale)
		flat.corner_radius_top_right = scale_int(flat.corner_radius_top_right, default_radius, scale)
		flat.corner_radius_bottom_left = scale_int(flat.corner_radius_bottom_left, default_radius, scale)
		flat.corner_radius_bottom_right = scale_int(flat.corner_radius_bottom_right, default_radius, scale)
		if flat.border_width_left > 0: flat.border_width_left = maxi(1, scale_int(flat.border_width_left, _BORDER_WIDTH, scale))
		if flat.border_width_top > 0: flat.border_width_top = maxi(1, scale_int(flat.border_width_top, _BORDER_WIDTH, scale))
		if flat.border_width_right > 0: flat.border_width_right = maxi(1, scale_int(flat.border_width_right, _BORDER_WIDTH, scale))
		if flat.border_width_bottom > 0: flat.border_width_bottom = maxi(1, scale_int(flat.border_width_bottom, _BORDER_WIDTH, scale))
		if flat.shadow_size > 0: flat.shadow_size = maxi(1, scale_int(flat.shadow_size, 12, scale))
		flat.shadow_offset = Vector2(
			signf(flat.shadow_offset.x) * _scaled_margin(absf(flat.shadow_offset.x), 6.0, scale),
			signf(flat.shadow_offset.y) * _scaled_margin(absf(flat.shadow_offset.y), 6.0, scale))
		if flat.expand_margin_left > 0.0: flat.expand_margin_left = _scaled_margin(flat.expand_margin_left, default_margin, scale)
		if flat.expand_margin_top > 0.0: flat.expand_margin_top = _scaled_margin(flat.expand_margin_top, default_margin, scale)
		if flat.expand_margin_right > 0.0: flat.expand_margin_right = _scaled_margin(flat.expand_margin_right, default_margin, scale)
		if flat.expand_margin_bottom > 0.0: flat.expand_margin_bottom = _scaled_margin(flat.expand_margin_bottom, default_margin, scale)
	elif copy is StyleBoxTexture:
		var tex := copy as StyleBoxTexture
		if tex.content_margin_left < 0.0 and tex.texture_margin_left > 0.0: tex.content_margin_left = _scaled_margin(tex.texture_margin_left, default_margin, scale)
		if tex.content_margin_top < 0.0 and tex.texture_margin_top > 0.0: tex.content_margin_top = _scaled_margin(tex.texture_margin_top, default_margin, scale)
		if tex.content_margin_right < 0.0 and tex.texture_margin_right > 0.0: tex.content_margin_right = _scaled_margin(tex.texture_margin_right, default_margin, scale)
		if tex.content_margin_bottom < 0.0 and tex.texture_margin_bottom > 0.0: tex.content_margin_bottom = _scaled_margin(tex.texture_margin_bottom, default_margin, scale)
		if tex.expand_margin_left > 0.0: tex.expand_margin_left = _scaled_margin(tex.expand_margin_left, default_margin, scale)
		if tex.expand_margin_top > 0.0: tex.expand_margin_top = _scaled_margin(tex.expand_margin_top, default_margin, scale)
		if tex.expand_margin_right > 0.0: tex.expand_margin_right = _scaled_margin(tex.expand_margin_right, default_margin, scale)
		if tex.expand_margin_bottom > 0.0: tex.expand_margin_bottom = _scaled_margin(tex.expand_margin_bottom, default_margin, scale)
	return copy

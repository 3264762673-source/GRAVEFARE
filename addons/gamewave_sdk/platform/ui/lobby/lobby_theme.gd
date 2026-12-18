class_name LobbyTheme
extends "res://addons/gamewave_sdk/platform/ui/gamewave_theme.gd"

static func icon(name: String, color: Color = TEXT, size: int = 24) -> Texture2D:
	var image := Image.new()
	var error := image.load_svg_from_string(_icon_svg(name, color, size))
	if error != OK:
		image = Image.create(size, size, false, Image.FORMAT_RGBA8)
		image.fill(Color.TRANSPARENT)
	return ImageTexture.create_from_image(image)

static func player_name(member: Dictionary) -> String:
	var raw := ""
	for key in ["display_name", "nickname", "name", "username", "player_name", "user_id", "sender_id", "player_id"]:
		raw = str(member.get(key, "")).strip_edges()
		if raw != "":
			break
	if raw == "":
		return "Player"
	if raw.begins_with("user_local_"):
		return "Local Player " + _short_id(raw.trim_prefix("user_local_"))
	if raw.begins_with("user_"):
		return "Player " + _short_id(raw.trim_prefix("user_"))
	if raw.begins_with("player_") or raw.begins_with("player-"):
		return "Player " + _short_id(raw.trim_prefix("player_").trim_prefix("player-"))
	return _truncate(raw, 18)

static func _short_id(value: String) -> String:
	var clean := value.strip_edges()
	if clean.length() <= 6:
		return clean
	return clean.substr(0, 3) + "..." + clean.substr(clean.length() - 3, 3)

static func _truncate(value: String, limit: int) -> String:
	if value.length() <= limit:
		return value
	return value.substr(0, limit - 1) + "…"

static func _icon_svg(name: String, color: Color, size: int) -> String:
	var stroke := "#" + color.to_html(false)
	var paths := {
		"gamepad": "<path d='M7 9h10c2.4 0 4 1.7 4 4.1v1.8c0 1.3-.8 2.1-1.8 2.1-.6 0-1.1-.3-1.5-.8l-1.1-1.3H7.4l-1.1 1.3c-.4.5-.9.8-1.5.8-1 0-1.8-.8-1.8-2.1v-1.8C3 10.7 4.6 9 7 9Z'/><path d='M7 12v3'/><path d='M5.5 13.5h3'/><path d='M16.5 13h.1'/><path d='M18.5 15h.1'/>",
		"users": "<path d='M16 19c0-2.2-1.8-4-4-4s-4 1.8-4 4'/><circle cx='12' cy='8' r='3'/><path d='M20 18c0-1.7-1.1-3.1-2.7-3.7'/><path d='M16.8 5.4a2.6 2.6 0 0 1 0 5.2'/>",
		"plus": "<path d='M12 5v14'/><path d='M5 12h14'/>",
		"refresh": "<path d='M20 12a8 8 0 0 1-13.4 5.9'/><path d='M4 12A8 8 0 0 1 17.4 6.1'/><path d='M17 2v4h4'/><path d='M7 22v-4H3'/>",
		"chat": "<path d='M5 5h14v10H8l-3 3V5Z'/><path d='M8 9h8'/><path d='M8 12h5'/>",
		"close": "<path d='M6 6l12 12'/><path d='M18 6L6 18'/>",
		"send": "<path d='M4 12 20 4l-5 16-3-7-8-1Z'/><path d='M12 13 20 4'/>",
		"arrow": "<path d='M5 12h14'/><path d='m13 6 6 6-6 6'/>",
		"check": "<path d='m5 12 4 4L19 6'/>",
	}
	var body := str(paths.get(name, paths["chat"]))
	return "<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 24 24' fill='none' stroke='%s' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'>%s</svg>" % [size, size, stroke, body]

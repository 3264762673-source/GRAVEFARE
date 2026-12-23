extends RefCounted
## Spoken lines never name a binding. The live control is printed separately.

static func line(id: StringName) -> String:
	match id:
		&"move": return GameText.text("echo.move", "Seven, the blast threw off your gait. Take two steps for me.")
		&"aim": return GameText.text("echo.aim", "Stride steady. Put your crosshair in the ring.")
		&"swap": return GameText.text("echo.swap", "Sight aligned. Switch guns to check the harness.")
		&"vitals": return GameText.text("echo.vitals", "Harness secure. Armour takes hits first. At zero health, you’re down.")
		&"ready": return GameText.text("echo.ready", "Calibration complete. Turn left in the hall for the belfry.")
	return ""


static func instruction(id: StringName, mobile: bool) -> String:
	match id:
		&"move":
			if mobile:
				return GameText.text("echo.stick", "Push left stick to move · Full tilt to sprint")
			var keys := PackedStringArray()
			for action: StringName in [&"move_forward", &"move_left", &"move_back", &"move_right"]:
				var key := _binding(action)
				if not key.is_empty():
					keys.append(key)
			return GameText.text("echo.walk", "{keys}  Move", {"keys": " ".join(keys)}).strip_edges()
		&"aim":
			if mobile:
				return GameText.text("echo.drag", "Drag on the right to aim")
			return GameText.text("echo.mouse", "Move the mouse to aim")
		&"swap":
			if mobile:
				return GameText.text("echo.tap", "Tap Swap")
			var key := _binding(&"weapon_next")
			if key.is_empty():
				key = _binding(&"weapon_prev")
			return GameText.text("echo.cycle", "{key}  Switch guns", {"key": key}).strip_edges()
		&"vitals":
			return GameText.text("echo.restore", "Blue armour / white health · Melee kills repair armour")
	return ""


static func _binding(action: StringName) -> String:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			return OS.get_keycode_string(event.get_keycode_with_modifiers() if event.keycode else event.get_physical_keycode_with_modifiers())
		if event is InputEventMouseButton:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				return GameText.text("echo.wheel", "Mouse wheel")
			return event.as_text()
	return ""

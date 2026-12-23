extends RefCounted
## Spoken lines never name a binding. The live control is printed separately.

static func line(id: StringName) -> String:
	match id:
		&"move": return GameText.text("echo.move", "Seven, the blast threw off your gait. Take two steps for me.")
		&"aim": return GameText.text("echo.aim", "Stride steady. Put your crosshair in the ring.")
		&"swap": return GameText.text("echo.swap", "Sight aligned. Switch guns to check the harness.")
		&"vitals": return GameText.text("echo.vitals", "Harness secure. Armour takes hits first. At zero health, you’re down.")
		&"ready": return GameText.text("echo.ready", "Calibration complete. Turn left in the hall for the belfry.")
		&"fire": return GameText.text("echo.fire", "Fire when the sights turn red. Don’t let it pounce.")
		&"blade": return GameText.text("echo.blade", "Now! Strike up close!")
		&"armor": return GameText.text("echo.armor", "Armour patched. Nice work.")
		&"reload": return GameText.text("echo.reload", "Quick, top off your magazine.")
		&"lever": return GameText.text("echo.lever", "See the winch? Get close and face the lever.")
		&"scope": return GameText.text("echo.scope", "Movement across the bridge. Try the scope.")
		&"dash": return GameText.text("echo.dash", "Watch for the warning. Dash sideways!")
		&"valve": return GameText.text("echo.valve", "One turn will do. Stay close. I’ll watch the gauge.")
		&"valve_back": return GameText.text("echo.valve_back", "Valve stalled. Step back in and it’ll keep turning.")
		&"heat": return GameText.text("echo.heat", "One more. Even I’m feeling the heat.")
		&"escort": return GameText.text("echo.escort", "Looks like it likes you. Stay close and it’ll pick up speed.")
		&"catch_up": return GameText.text("echo.catch_up", "The mail cart’s waiting. Catch up and it’ll roll.")
		&"points": return GameText.text("echo.points", "Points locked. Clear the guards, then pull the lever.")
		&"archive": return GameText.text("echo.archive", "Follow the brass rail down. Don’t jump. I bruise easily.")
		&"extract": return GameText.text("echo.extract", "Back to the plinth. We haven’t lost any progress.")
		&"guard": return GameText.text("echo.guard", "Drop the big one first, or the lift won’t go up.")
		&"socket": return GameText.text("echo.socket", "Cylinder’s still here. Fit it into the tower socket.")
		&"board": return GameText.text("echo.board", "Time to go, Seven. Get on the rear deck and stay there.")
		&"rejoin": return GameText.text("echo.rejoin", "Train’s stopped. Back on the rear deck. You’ve got time.")
	return ""


static func instruction(id: StringName, mobile: bool) -> String:
	match id:
		&"move":
			if mobile:
				return GameText.text("echo.stick", "Push left stick to move · Full tilt to sprint")
			var keys := PackedStringArray()
			for action: StringName in [&"move_forward", &"move_left", &"move_back", &"move_right"]:
				var key := binding(action)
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
			var key := binding(&"weapon_next")
			if key.is_empty():
				key = binding(&"weapon_prev")
			return GameText.text("echo.cycle", "{key}  Switch guns", {"key": key}).strip_edges()
		&"vitals":
			return GameText.text("echo.restore", "Blue armour / white health · Melee kills repair armour")
	return ""


static func binding(action: StringName) -> String:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			return OS.get_keycode_string(event.get_keycode_with_modifiers() if event.keycode else event.get_physical_keycode_with_modifiers())
		if event is InputEventMouseButton:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				return GameText.text("echo.wheel", "Mouse wheel")
			if event.button_index == MOUSE_BUTTON_LEFT:
				return GameText.text("key.lmb", "LMB")
			if event.button_index == MOUSE_BUTTON_RIGHT:
				return GameText.text("key.rmb", "RMB")
			return event.as_text()
	return ""


static func field_key(action: StringName) -> String:
	var label := ""
	match action:
		&"swap":
			return (binding(&"weapon_5") + "  " + GameText.text("touch.swap", "Swap")
					+ "   ·   " + field_key(&"aim")).strip_edges()
		&"aim": label = GameText.text("key.aim", "Aim")
		&"fire": label = GameText.text("key.fire", "Fire")
		&"reload": label = GameText.text("key.reload", "Reload")
		&"interact": label = GameText.text("key.interact", "Interact")
		&"dodge": label = GameText.text("field.dash", "Dash")
		_: return ""
	return (binding(action) + "  " + label).strip_edges()


static func use_prompt(label: String) -> String:
	var key := binding(&"interact")
	return label if key.is_empty() else "[%s] %s" % [key, label]

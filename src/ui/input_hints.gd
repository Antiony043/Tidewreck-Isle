class_name InputHints
extends RefCounted


static func label(action: StringName) -> String:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			var key: int = event.physical_keycode if event.physical_keycode else event.keycode
			return "Esc" if key == KEY_ESCAPE else OS.get_keycode_string(key)
		if event is InputEventMouseButton:
			return "鼠标%d" % event.button_index
	return "未绑定"


static func format_actions(actions: Array[StringName], separator: String = " / ") -> String:
	var labels := PackedStringArray()
	for action: StringName in actions:
		labels.append(label(action))
	return separator.join(labels)


static func text(template: String) -> String:
	var result := template
	var start := result.find("{")
	while start >= 0:
		var end := result.find("}", start + 1)
		if end < 0:
			break
		var token := result.substr(start + 1, end - start - 1)
		if InputMap.has_action(token):
			result = result.substr(0, start) + label(token) + result.substr(end + 1)
			start = result.find("{", start + 1)
		else:
			start = result.find("{", end + 1)
	return result

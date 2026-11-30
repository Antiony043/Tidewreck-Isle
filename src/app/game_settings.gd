class_name GameSettings
extends RefCounted

signal changed(settings: Dictionary)

const ACTION_LABELS := {
	&"move_up": "向上移动",
	&"move_down": "向下移动",
	&"move_left": "向左移动",
	&"move_right": "向右移动",
	&"interact": "交互 / 搜刮",
	&"inventory": "背包",
	&"toggle_light": "照明",
	&"use_item": "使用一份",
	&"sprint": "疾跑",
	&"sneak": "潜行",
	&"crafting": "制作",
	&"building": "建造",
	&"rotate_building": "旋转建筑",
	&"island_map": "地图",
	&"journal": "日记",
	&"quick_save": "快速保存",
	&"quick_load": "读取快速槽",
	&"quick_slot_1": "快捷栏 1",
	&"quick_slot_2": "快捷栏 2",
	&"quick_slot_3": "快捷栏 3",
	&"quick_slot_4": "快捷栏 4",
	&"quick_slot_5": "快捷栏 5",
	&"quick_slot_6": "快捷栏 6"
}
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440)
]
const FPS_LIMITS: Array[int] = [0, 30, 60, 120, 144, 240]
const UI_SCALES: Array[float] = [1.0, 1.25, 1.5]
const TEXT_SCALES: Array[float] = [1.0, 1.2, 1.4]
const AUDIO_CHANNELS := {
	"master": &"Master",
	"music": &"Music",
	"ambient": &"Ambient",
	"effects": &"Effects",
	"ui": &"UI"
}
const ADDED_AUDIO_KEYS: Array[String] = ["music_volume", "ambient_volume", "ui_volume"]

var values: Dictionary = {}
var path := "user://settings.cfg"
var _rollback: Dictionary = {}


func setup(settings_path: String = "user://settings.cfg") -> Error:
	path = settings_path
	values = defaults()
	var config := ConfigFile.new()
	var error := config.load(path)
	if error == OK:
		var stored: Variant = config.get_value("settings", "values", {})
		if not stored is Dictionary:
			_apply_runtime()
			return ERR_INVALID_DATA
		var upgraded: Dictionary = stored.duplicate(true)
		for key: String in ADDED_AUDIO_KEYS:
			if not upgraded.has(key):
				upgraded[key] = values[key]
		if not _valid(upgraded):
			_apply_runtime()
			return ERR_INVALID_DATA
		values = upgraded
	elif error != ERR_FILE_NOT_FOUND:
		return error
	_apply_runtime()
	return OK


func defaults() -> Dictionary:
	var bindings: Dictionary = {}
	for action: StringName in ACTION_LABELS:
		if not InputMap.has_action(action):
			continue
		var keys: Array[int] = []
		var source: Dictionary = ProjectSettings.get_setting("input/" + action, {})
		for event: InputEvent in source.get("events", InputMap.action_get_events(action)):
			if event is InputEventKey:
				keys.append(event.physical_keycode if event.physical_keycode else event.keycode)
		if not keys.is_empty():
			bindings[action] = keys
	return {
		"window_mode": "windowed",
		"resolution": Vector2i(1280, 720),
		"vsync": true,
		"fps_limit": 60,
		"master_volume": 0.8,
		"music_volume": 1.0,
		"ambient_volume": 1.0,
		"effects_volume": 1.0,
		"ui_volume": 1.0,
		"sprint_toggle": false,
		"sneak_toggle": false,
		"ui_scale": 1.0,
		"text_scale": 1.0,
		"guidance": true,
		"pause_unfocused": true,
		"bindings": bindings
	}


func snapshot() -> Dictionary:
	return values.duplicate(true)


func apply_settings(candidate: Dictionary, _window: Window = null) -> Error:
	if not _valid(candidate) or not _rollback.is_empty():
		return ERR_INVALID_DATA
	var previous := snapshot()
	values = candidate.duplicate(true)
	var display_changed: bool = (
		previous.window_mode != values.window_mode or previous.resolution != values.resolution
	)
	if display_changed:
		_rollback = previous
	_apply_runtime(display_changed)
	changed.emit(snapshot())
	return OK if display_confirmation_pending() else _save()


func display_confirmation_pending() -> bool:
	return not _rollback.is_empty()


func confirm_display() -> Error:
	var error := _save()
	if error == OK:
		_rollback.clear()
	return error


func revert_display() -> void:
	if _rollback.is_empty():
		return
	values = _rollback
	_rollback = {}
	_apply_runtime()
	changed.emit(snapshot())


func binding_conflict(draft: Dictionary, action: StringName, key: int) -> StringName:
	for other: StringName in draft.bindings:
		if other == action or _shared_context(action, other):
			continue
		if key in draft.bindings[other]:
			return other
	return &""


func rebind(draft: Dictionary, action: StringName, key: int, swap: bool = false) -> Error:
	if not draft.bindings.has(action) or key <= 0 or key == KEY_ESCAPE:
		return ERR_INVALID_PARAMETER
	var conflict := binding_conflict(draft, action, key)
	var candidate := draft.duplicate(true)
	var old_key: int = draft.bindings[action][0]
	if not conflict.is_empty():
		if not swap:
			return ERR_ALREADY_IN_USE
		for other: StringName in candidate.bindings:
			if other == action:
				continue
			var keys: Array = candidate.bindings[other]
			if key in keys and not _shared_context(action, other):
				keys[keys.find(key)] = old_key
			elif old_key in keys and _shared_context(action, other):
				keys[keys.find(old_key)] = key
	candidate.bindings[action][0] = key
	if not _valid_bindings(candidate.bindings, defaults().bindings):
		return ERR_INVALID_DATA
	draft.bindings = candidate.bindings
	return OK


func route_audio_node(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
		if node.bus == &"Master":
			node.bus = &"Effects"


func apply_ui(root: Control) -> void:
	var base_theme: Theme
	if root.has_meta("settings_base_theme"):
		base_theme = root.get_meta("settings_base_theme")
	else:
		base_theme = root.theme if root.theme != null else load("res://assets/ui/game_theme.tres")
		root.set_meta("settings_base_theme", base_theme)
	var adjusted := base_theme.duplicate() as Theme
	adjusted.default_font_size = roundi(24 * float(values.ui_scale) * float(values.text_scale))
	root.theme = adjusted


func supported_resolutions() -> Array[Vector2i]:
	if DisplayServer.get_name() == "headless":
		return RESOLUTIONS.duplicate()
	var screen := DisplayServer.screen_get_size()
	var result: Array[Vector2i] = []
	for resolution: Vector2i in RESOLUTIONS:
		if resolution.x <= screen.x and resolution.y <= screen.y:
			result.append(resolution)
	return result


func _save() -> Error:
	var directory := path.get_base_dir()
	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error != OK:
		return error
	var config := ConfigFile.new()
	config.set_value("settings", "values", values)
	return config.save(path)


func _apply_runtime(apply_display: bool = true) -> void:
	Engine.max_fps = values.fps_limit
	for channel: String in AUDIO_CHANNELS:
		var bus: StringName = AUDIO_CHANNELS[channel]
		var index := AudioServer.get_bus_index(bus)
		if index < 0:
			# Godot 4.7.2 Web SAMPLE misroutes Master when add_bus uses its default -1.
			AudioServer.bus_count += 1
			index = AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus)
		if bus != &"Master":
			AudioServer.set_bus_send(index, &"Master")
		var volume: float = values[channel + "_volume"]
		AudioServer.set_bus_mute(index, is_zero_approx(volume))
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(0.0001, volume)))
	for action: StringName in values.bindings:
		InputMap.action_erase_events(action)
		for key: int in values.bindings[action]:
			var event := InputEventKey.new()
			event.physical_keycode = key
			InputMap.action_add_event(action, event)
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if values.vsync else DisplayServer.VSYNC_DISABLED
	)
	if not apply_display:
		return
	DisplayServer.window_set_mode(
		(
			DisplayServer.WINDOW_MODE_FULLSCREEN
			if values.window_mode == "fullscreen"
			else DisplayServer.WINDOW_MODE_WINDOWED
		)
	)
	if values.window_mode == "windowed":
		DisplayServer.window_set_size(values.resolution)
		var screen := DisplayServer.screen_get_usable_rect()
		DisplayServer.window_set_position(screen.position + (screen.size - values.resolution) / 2)


func _shared_context(action: StringName, other: StringName) -> bool:
	return (
		action in [&"use_item", &"rotate_building"] and other in [&"use_item", &"rotate_building"]
	)


func _valid(candidate: Dictionary) -> bool:
	var original := defaults()
	for key: String in original:
		if not candidate.has(key) or typeof(candidate[key]) != typeof(original[key]):
			return false
	if (
		candidate.window_mode not in ["windowed", "fullscreen"]
		or candidate.resolution not in RESOLUTIONS
		or candidate.fps_limit not in FPS_LIMITS
		or candidate.ui_scale not in UI_SCALES
		or candidate.text_scale not in TEXT_SCALES
	):
		return false
	for channel: String in AUDIO_CHANNELS:
		var volume: float = candidate[channel + "_volume"]
		if not is_finite(volume) or volume < 0.0 or volume > 1.0:
			return false
	return _valid_bindings(candidate.bindings, original.bindings)


func _valid_bindings(bindings: Dictionary, original: Dictionary) -> bool:
	if bindings.size() != original.size():
		return false
	for action: StringName in original:
		if not bindings.get(action) is Array or bindings[action].is_empty():
			return false
		for key: Variant in bindings[action]:
			if not key is int or key <= 0 or key == KEY_ESCAPE:
				return false
	for action: StringName in bindings:
		for key: int in bindings[action]:
			if not binding_conflict({"bindings": bindings}, action, key).is_empty():
				return false
	return true

extends "res://addons/gut/test.gd"

const DIRECTORY := preload("res://tests/fixtures/temporary_save_directory.gd")
const SETTINGS_PATH := "res://src/app/game_settings.gd"
var _input_snapshot: Dictionary
var _original_fps: int


func before_each() -> void:
	_input_snapshot = {}
	for action: StringName in InputMap.get_actions():
		_input_snapshot[action] = InputMap.action_get_events(action)
	_original_fps = Engine.max_fps


func after_each() -> void:
	for action: StringName in _input_snapshot:
		InputMap.action_erase_events(action)
		for event: InputEvent in _input_snapshot[action]:
			InputMap.action_add_event(action, event)
	Engine.max_fps = _original_fps
	AudioServer.set_bus_volume_db(0, 0.0)
	AudioServer.set_bus_mute(0, false)


func test_settings_apply_cancel_defaults_and_restart_use_separate_file() -> void:
	assert_true(ResourceLoader.exists(SETTINGS_PATH), "独立设置服务尚未实现")
	if not ResourceLoader.exists(SETTINGS_PATH):
		return
	var script: Script = load(SETTINGS_PATH)
	var directory: Node = autofree(DIRECTORY.new())
	var path: String = directory.path.path_join("settings.cfg")
	var settings: RefCounted = script.new()
	assert_eq(settings.setup(path), OK)
	var draft: Dictionary = settings.snapshot()
	draft["fps_limit"] = 120
	draft["guidance"] = false
	draft["sprint_toggle"] = true
	assert_ne(settings.values.fps_limit, 120, "草稿不修改实际设置")
	assert_eq(settings.apply_settings(draft), OK)
	assert_eq(Engine.max_fps, 120)
	assert_true(settings.values.sprint_toggle)
	var restarted: RefCounted = script.new()
	assert_eq(restarted.setup(path), OK)
	assert_eq(restarted.values.fps_limit, 120)
	assert_false(restarted.values.guidance)
	assert_eq(restarted.apply_settings(restarted.defaults()), OK)
	assert_false(restarted.values.sprint_toggle)


func test_unconfirmed_display_changes_revert_and_never_replace_saved_values() -> void:
	assert_true(ResourceLoader.exists(SETTINGS_PATH), "显示预览服务尚未实现")
	if not ResourceLoader.exists(SETTINGS_PATH):
		return
	var script: Script = load(SETTINGS_PATH)
	var directory: Node = autofree(DIRECTORY.new())
	var path: String = directory.path.path_join("settings.cfg")
	var settings: RefCounted = script.new()
	settings.setup(path)
	assert_eq(settings.apply_settings(settings.snapshot()), OK)
	var original: Dictionary = settings.snapshot()
	var draft: Dictionary = settings.snapshot()
	draft["window_mode"] = "fullscreen"
	draft["fps_limit"] = 30
	assert_eq(settings.apply_settings(draft), OK)
	assert_true(settings.display_confirmation_pending())
	var restarted: RefCounted = script.new()
	restarted.setup(path)
	assert_eq(restarted.values.window_mode, original.window_mode)
	settings.revert_display()
	assert_eq(settings.snapshot(), original)
	settings.apply_settings(draft)
	assert_eq(settings.confirm_display(), OK)
	restarted.setup(path)
	assert_eq(restarted.values.window_mode, "fullscreen")


func test_rebinding_detects_conflicts_and_swaps_without_unbinding_an_action() -> void:
	assert_true(ResourceLoader.exists(SETTINGS_PATH), "重绑定尚未实现")
	if not ResourceLoader.exists(SETTINGS_PATH):
		return
	var script: Script = load(SETTINGS_PATH)
	var settings: RefCounted = script.new()
	var directory: Node = autofree(DIRECTORY.new())
	settings.setup(directory.path.path_join("settings.cfg"))
	var draft: Dictionary = settings.snapshot()
	var inventory_key: int = draft.bindings.inventory[0]
	var old_interact: int = draft.bindings.interact[0]
	assert_eq(settings.binding_conflict(draft, &"interact", inventory_key), &"inventory")
	settings.rebind(draft, &"interact", inventory_key, true)
	assert_eq(draft.bindings.inventory[0], old_interact)
	assert_eq(draft.bindings.interact[0], inventory_key)
	assert_eq(settings.apply_settings(draft), OK)
	assert_eq(InputHints.label(&"interact"), OS.get_keycode_string(inventory_key))
	var bad: Dictionary = settings.snapshot()
	bad["ui_scale"] = 9.0
	assert_ne(settings.apply_settings(bad), OK)
	assert_eq(settings.values.ui_scale, 1.0)
	var malformed: Dictionary = settings.snapshot()
	malformed.bindings.interact = "F"
	assert_eq(settings.apply_settings(malformed), ERR_INVALID_DATA)
	assert_eq(
		InputHints.text("{interact}交互 / {inventory}背包 {unknown}"),
		"%s交互 / %s背包 {unknown}" % [InputHints.label(&"interact"), InputHints.label(&"inventory")]
	)


func test_contextual_shared_keys_swap_as_group_and_effects_volume_reaches_audio_bus() -> void:
	var settings := GameSettings.new()
	var directory: Node = autofree(DIRECTORY.new())
	settings.setup(directory.path.path_join("settings.cfg"))
	var draft := settings.snapshot()
	assert_eq(settings.rebind(draft, &"inventory", KEY_R, true), OK)
	assert_eq(draft.bindings.use_item[0], KEY_E)
	assert_eq(draft.bindings.rotate_building[0], KEY_E)
	draft.master_volume = 0.5
	draft.effects_volume = 0.25
	assert_eq(settings.apply_settings(draft), OK)
	var player: AudioStreamPlayer = autofree(AudioStreamPlayer.new())
	settings.route_audio_node(player)
	assert_eq(player.bus, &"Effects")
	assert_almost_eq(AudioServer.get_bus_volume_db(0), linear_to_db(0.5), 0.01)
	assert_almost_eq(
		AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Effects")),
		linear_to_db(0.25),
		0.01
	)

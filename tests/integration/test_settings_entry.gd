extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func test_main_menu_and_pause_open_settings_and_capture_blocks_gameplay() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	var button := app.get_node_or_null("MainMenu/%SettingsButton")
	assert_not_null(button, "主菜单提供设置入口")
	if button == null:
		return
	button.pressed.emit()
	assert_true(app.settings_panel.visible)
	app.settings_panel.cancel()
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s.set_paused(true)
	s.get_node("%SettingsButton").pressed.emit()
	assert_true(app.settings_panel.visible)
	assert_true(s.is_input_blocked())
	app.settings_panel.begin_rebind(&"inventory")
	var event := InputEventKey.new()
	event.physical_keycode = KEY_E
	event.pressed = true
	s._input(event)
	assert_false(s.get_node("%InventoryPanel").visible)
	app.settings_panel.cancel()
	assert_true(s.manual_paused, "关闭设置后仍停在暂停页")


func test_world_load_does_not_restore_or_erase_preferences() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.has_method("open_settings"))
	if not app.has_method("open_settings"):
		return
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	assert_true(app.save_game("quick").ok)
	var changed: Dictionary = app.settings.snapshot()
	changed.guidance = false
	changed.pause_unfocused = false
	assert_eq(app.settings.apply_settings(changed), OK)
	assert_true(app.load_game("quick").ok)
	await wait_process_frames(2)
	assert_false(app.active_session.guidance_enabled)
	assert_false(app.active_session.pause_unfocused)

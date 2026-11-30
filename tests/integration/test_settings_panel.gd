extends "res://addons/gut/test.gd"

const DIRECTORY := preload("res://tests/fixtures/temporary_save_directory.gd")
const PANEL_PATH := "res://scenes/ui/settings_panel.tscn"


func test_settings_page_cancels_draft_and_keeps_footer_reachable_at_largest_scale() -> void:
	assert_true(ResourceLoader.exists(PANEL_PATH), "真实设置页尚未实现")
	if not ResourceLoader.exists(PANEL_PATH):
		return
	var directory: Node = autofree(DIRECTORY.new())
	var settings := GameSettings.new()
	settings.setup(directory.path.path_join("settings.cfg"))
	var panel: Control = autofree(load(PANEL_PATH).instantiate())
	panel.setup(settings)
	add_child(panel)
	panel.open()
	panel.draft["ui_scale"] = 1.5
	panel.draft["text_scale"] = 1.4
	panel.cancel()
	assert_false(panel.visible)
	assert_eq(settings.values.ui_scale, 1.0)
	panel.open()
	panel.draft["ui_scale"] = 1.5
	panel.draft["text_scale"] = 1.4
	panel.apply()
	for frame: int in 5:
		await get_tree().process_frame
	var footer: Control = panel.get_node("%Footer")
	var tabs: TabContainer = panel.get_node("%Categories")
	assert_true(footer.is_visible_in_tree())
	assert_lte(footer.get_global_rect().end.y, panel.get_global_rect().end.y)
	assert_lte(footer.get_global_rect().end.x, panel.get_global_rect().end.x)
	assert_eq(tabs.get_tab_count(), 4)
	for index: int in tabs.get_tab_count():
		var scroll := tabs.get_child(index) as ScrollContainer
		assert_not_null(scroll)
		assert_eq(scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED)
	settings.apply_settings(settings.defaults())


func test_rebinding_captures_key_and_display_timeout_rolls_back() -> void:
	assert_true(ResourceLoader.exists(PANEL_PATH), "按键捕获与显示确认尚未实现")
	if not ResourceLoader.exists(PANEL_PATH):
		return
	var directory: Node = autofree(DIRECTORY.new())
	var settings := GameSettings.new()
	settings.setup(directory.path.path_join("settings.cfg"))
	var panel: Control = autofree(load(PANEL_PATH).instantiate())
	panel.setup(settings)
	add_child(panel)
	panel.open()
	panel.begin_rebind(&"interact")
	assert_true(panel.is_capturing_input())
	var event := InputEventKey.new()
	event.physical_keycode = KEY_O
	event.pressed = true
	panel._input(event)
	assert_false(panel.is_capturing_input())
	assert_eq(panel.draft.bindings.interact[0], KEY_O)
	assert_ne(settings.values.bindings.interact[0], KEY_O)
	panel.draft["window_mode"] = "fullscreen"
	panel.apply()
	assert_true(settings.display_confirmation_pending())
	panel._process(16.0)
	assert_false(settings.display_confirmation_pending())
	assert_eq(settings.values.window_mode, "windowed")
	assert_ne(InputHints.label(&"interact"), "O")

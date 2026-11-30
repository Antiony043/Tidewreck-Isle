extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
var _app: Node
var _session: GameSession


func before_each() -> void:
	_app = autofree(APP.instantiate())
	add_child(_app)
	assert_true(_app.start_game().ok)
	_session = _app.active_session
	_session.set_process(false)
	_session.player.set_physics_process(false)


func test_default_corner_cards_leave_center_and_do_not_reserve_world_space() -> void:
	await wait_process_frames(4)
	var stats: Control = _session.get_node("HUD/SurvivalPanel")
	var clock: Control = _session.get_node("HUD/TopBar")
	var center := Rect2(430, 180, 420, 300)
	assert_lt(stats.size.x, 400.0, "状态框不再横贯屏幕")
	assert_lt(stats.size.y, 100.0, "正常状态没有常驻零值长行")
	assert_lt(clock.size.x, 400.0)
	assert_false(stats.get_global_rect().intersects(center))
	assert_false(clock.get_global_rect().intersects(center))
	assert_eq(_session._viewport.size, Vector2i(1280, 720))
	var world_rect := (
		_session.get_viewport().get_final_transform() * _session.world_display.get_rect()
	)
	var expected := Rect2(WorldDisplay.physical_display_rect(_session.get_window().size))
	assert_almost_eq(world_rect.size, expected.size, Vector2.ONE * 0.01)
	assert_almost_eq(
		world_rect.position, expected.position, Vector2.ONE * 0.01, "世界仍按完整窗口居中，没有为顶部状态栏下移"
	)
	assert_false(_session.get_node("HUD/BottomBar/Controls").visible)
	assert_eq(_session._message.text, "", "开局不重复右上意图")


func test_state_bars_and_all_danger_text_are_read_only_and_secondary_zeroes_hide() -> void:
	var grid: Control = _session.get_node_or_null("HUD/SurvivalPanel/Rows/Stats")
	assert_not_null(grid, "四项主状态有独立状态条")
	if grid == null:
		return
	_session.refresh_survival_hud()
	assert_eq(grid.get_child_count(), 4)
	assert_false(_session.get_node("%SecondaryStats").visible)
	_session.survival_state.health = 17.0
	_session.survival_state.hydration = 8.0
	_session.survival_state.wetness = 60.0
	_session.survival_state.cold_stress = 90.0
	_session.survival_state.infected = true
	_session.survival_state.wounds = [
		{"bleeding": true, "wound_id": "hud_a"}, {"bleeding": true, "wound_id": "hud_b"}
	]
	var before := SessionRestorer.capture(_session)
	_session.refresh_survival_hud()
	assert_true(_session.get_node("%SecondaryStats").visible)
	var warning: Label = _session.get_node("%SurvivalWarning")
	assert_true(warning.visible)
	assert_string_contains(warning.text, "流血 ×2")
	assert_string_contains(warning.text, "感染")
	assert_string_contains(warning.text, "受寒")
	assert_string_contains(_session.get_node("HUD/SurvivalPanel").tooltip_text, "水分 8")
	assert_eq(SessionRestorer.capture(_session), before)


func test_large_preferences_keep_cards_and_quickbar_inside_without_overlaps() -> void:
	var values: Dictionary = _app.settings.snapshot()
	values.ui_scale = 1.5
	values.text_scale = 1.4
	assert_eq(_app.settings.apply_settings(values), OK)
	await wait_process_frames(5)
	var stats: Control = _session.get_node("HUD/SurvivalPanel")
	var clock: Control = _session.get_node("HUD/TopBar")
	var bar: Control = _session.get_node("HUD/Quickbar")
	var bottom: Control = _session.get_node("HUD/BottomBar")
	var bounds := _session.get_global_rect()
	assert_true(bounds.encloses(stats.get_global_rect()))
	assert_true(bounds.encloses(clock.get_global_rect()))
	assert_true(bounds.encloses(bar.get_global_rect()))
	assert_lt(bar.size.x, 530.0)
	assert_lte(bar.size.y, 80.0)
	assert_false(stats.get_global_rect().intersects(clock.get_global_rect()))
	assert_false(bottom.get_global_rect().intersects(bar.get_global_rect()))
	var grid := _session.get_node_or_null("HUD/SurvivalPanel/Rows/Stats")
	assert_not_null(grid)
	if grid != null:
		var caption: Label = grid.get_child(0).get_node("Header/Title")
		assert_gte(caption.get_theme_font_size("font_size"), 29)


func test_ordinary_notice_retires_and_same_result_can_appear_again_without_changing_world() -> void:
	var hud := _session.get_node("HUD")
	assert_true(hud.has_method("advance_notices"))
	if not hud.has_method("advance_notices"):
		return
	var before := SessionRestorer.capture(_session)
	_session._message.text = "进度已保存。"
	hud.advance_notices(0.0, false)
	assert_true(_session._message.visible)
	hud.advance_notices(10.0, true)
	assert_true(_session._message.visible, "暂停时留给玩家阅读")
	hud.advance_notices(8.0, false)
	assert_false(_session._message.visible)
	assert_eq(_session._message.text, "")
	_session._message.text = "进度已保存。"
	hud.advance_notices(0.0, false)
	assert_true(_session._message.visible)
	assert_eq(SessionRestorer.capture(_session), before)


func test_visible_hud_cards_block_world_attack_but_open_world_still_accepts_click() -> void:
	var knife := ItemStack.new()
	knife.instance_id = &"hud_mouse_knife"
	knife.definition_id = &"salvage_knife"
	knife.quantity = 1
	knife.durability = 40.0
	assert_true(_session.supplies.inventory.add(&"pack", knife).ok)
	assert_true(_session._quickbar.bind_item(0, knife.instance_id))
	await wait_process_frames(4)
	var panel: Control = _session.get_node("HUD/SurvivalPanel")
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = panel.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		get_tree().root.push_input(event, true)
	assert_eq(_session.combat.swing_left, 0.0, "点可见状态卡不会在世界挥刀")
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = Vector2(640, 400)
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		get_tree().root.push_input(event, true)
	assert_gt(_session.combat.swing_left, 0.0, "中央世界的正常鼠标攻击仍然有效")

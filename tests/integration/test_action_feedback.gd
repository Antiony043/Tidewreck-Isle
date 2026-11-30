extends "res://addons/gut/test.gd"

const SESSION := preload("res://scenes/session/game_session.tscn")
const FIXTURE := preload("res://tests/fixtures/world_fixture.gd")


func test_world_progress_reads_formal_action_and_pause_cancel_are_consistent() -> void:
	var s: GameSession = autofree(SESSION.instantiate())
	s.island_layout = FIXTURE.layout()
	add_child(s)
	s.set_process(false)
	assert_true(s.inspect_target(&"crate_01").ok)
	s._process(0.0)
	var feedback := s.get_node_or_null("HUD/ActionFeedback")
	assert_not_null(feedback, "角色附近须有真正世界动作条")
	if feedback == null:
		return
	assert_true(feedback.visible)
	assert_eq(feedback.progress.value, 0.0)
	s._process(1.5)
	assert_almost_eq(feedback.progress.value, 50.0, 0.01)
	s.set_paused(true)
	s._process(1.5)
	assert_almost_eq(feedback.progress.value, 50.0, 0.01)
	assert_string_contains(feedback.title.text, "已暂停")
	s.set_paused(false)
	var key := InputEventAction.new()
	key.action = &"interact"
	key.pressed = true
	s._unhandled_input(key)
	s._process(0.0)
	assert_null(s.supplies.active)
	assert_false(feedback.visible)
	assert_false(s.world_state.entities.get_entity(&"crate_01").opened)


func test_formal_batch_craft_names_actual_product_without_opening_crafting_panel() -> void:
	var s: GameSession = autofree(SESSION.instantiate())
	add_child(s)
	s.set_process(false)
	s.player.set_physics_process(false)
	var fiber := ItemStack.new()
	fiber.instance_id = &"feedback_fiber"
	fiber.definition_id = &"fiber"
	fiber.quantity = 12
	assert_true(s.supplies.inventory.add(&"pack", fiber).ok)
	var started := s.supplies.start_craft(&"r_rope", &"", s.player.position, &"", &"", &"", &"", 3)
	assert_true(started.ok, String(started.code))
	assert_false(s._craft_panel.visible, "读条不依赖制作面板已打开/初始化")
	var before := SessionRestorer.capture(s)
	s._feedback.update(0.0)
	var feedback: ActionFeedback = s.get_node("HUD/ActionFeedback")
	assert_string_contains(feedback.title.text, "绳索")
	assert_string_contains(feedback.title.text, "×3")
	assert_eq(SessionRestorer.capture(s), before, "动作标题只读正式预留")


func test_large_action_feedback_honors_preferences_and_leaves_actor_and_bottom_hint_clear() -> void:
	var s: GameSession = autofree(SESSION.instantiate())
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = Vector2(1280, 720)
	add_child(s)
	s.set_process(false)
	s.player.set_physics_process(false)
	var preferences := GameSettings.new().defaults()
	preferences.ui_scale = 1.5
	preferences.text_scale = 1.4
	s._feedback.apply_preferences(preferences)
	await wait_process_frames(4)
	var feedback: ActionFeedback = s.get_node("HUD/ActionFeedback")
	var action := PersonalActionState.new(&"search", &"player_1", &"crate_01", 2.0)
	var before := action.to_snapshot()
	feedback.present(action, Vector2(640, 360), false)
	await wait_process_frames(2)
	feedback.present(action, Vector2(640, 360), false)
	assert_gte(feedback.title.get_theme_font_size("font_size"), 37)
	assert_gte(feedback.instruction.get_theme_font_size("font_size"), 29)
	assert_true(s.get_global_rect().encloses(feedback.get_global_rect()))
	assert_false(feedback.get_global_rect().intersects(Rect2(616, 304, 48, 64)))
	for path: String in [
		"HUD/BottomBar",
		"HUD/Quickbar",
		"HUD/SurvivalPanel",
		"HUD/TopBar",
		"HUD/HintRail",
		"HUD/RescueNotice"
	]:
		var control: Control = s.get_node(path)
		if control.is_visible_in_tree():
			assert_false(feedback.get_global_rect().intersects(control.get_global_rect()), path)
	assert_eq(action.to_snapshot(), before)

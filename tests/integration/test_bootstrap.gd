extends "res://addons/gut/test.gd"

const APP_SCENE := preload("res://tests/fixtures/isolated_app.gd")
const MENU_SCENE: PackedScene = preload("res://scenes/ui/main_menu.tscn")
const GameSession = preload("res://src/session/game_session.gd")
const SESSION: PackedScene = preload("res://scenes/session/game_session.tscn")
const FIXTURE = preload("res://tests/fixtures/world_fixture.gd")


func test_application_instantiates_one_menu_and_connects_quit() -> void:
	var app: Node = autofree(APP_SCENE.instantiate())
	add_child(app)
	var menu: Node = app.get_node("MainMenu")
	assert_eq(
		(
			app
			. get_children()
			. filter(func(child: Node) -> bool: return child.get_script() == menu.get_script())
			. size()
		),
		1,
		"设置、前情和存档层可以常驻，主菜单实例仍只能有一个"
	)
	assert_null(app.active_session)
	assert_true(menu.is_inside_tree())
	assert_connected(menu, app, "quit_requested", "_on_quit_requested")


func test_main_menu_opens_available_world_slice() -> void:
	var menu: Control = autofree(MENU_SCENE.instantiate())
	add_child(menu)
	var start_button: Button = menu.get_node("%StartButton")
	var quit_button: Button = menu.get_node("%QuitButton")
	assert_false(start_button.disabled)
	assert_false(quit_button.disabled)
	assert_true(start_button.has_focus())


func test_menu_quit_button_emits_success_exit_request() -> void:
	var menu: Control = autofree(MENU_SCENE.instantiate())
	add_child(menu)
	watch_signals(menu)
	var quit_button: Button = menu.get_node("%QuitButton")
	quit_button.pressed.emit()
	assert_signal_emitted_with_parameters(menu, "quit_requested", [0])


func test_session_process_advances_pauses_and_resumes_clock() -> void:
	var session: GameSession = _session()
	add_child(session)
	var initial_time: float = session.world_clock.game_minutes
	await wait_process_frames(2)
	assert_gt(session.world_clock.game_minutes, initial_time)
	session.set_paused(true)
	var paused_time: float = session.world_clock.game_minutes
	await wait_process_frames(2)
	assert_eq(session.world_clock.game_minutes, paused_time)
	session.set_paused(false)
	await wait_process_frames(2)
	assert_gt(session.world_clock.game_minutes, paused_time)


func test_sessions_do_not_share_clock_or_pause_state() -> void:
	var first: GameSession = _session()
	add_child(first)
	var second: GameSession = _session()
	add_child(second)
	first.world_clock.advance(15.0)
	first.set_paused(true)
	second.world_clock.advance(1.5)
	assert_almost_eq(first.world_clock.game_minutes, 490.0, 0.00001)
	assert_almost_eq(second.world_clock.game_minutes, 481.0, 0.00001)
	assert_false(second.world_clock.paused)


func test_replacing_closed_session_starts_with_fresh_world_time() -> void:
	var closed_session: GameSession = GameSession.new()
	closed_session.world_clock.advance(90.0)
	closed_session.set_paused(true)
	closed_session.free()
	var next_session: GameSession = _session()
	add_child(next_session)
	assert_eq(next_session.world_clock.game_minutes, 480.0)
	assert_false(next_session.world_clock.paused)


func _session() -> GameSession:
	var session: GameSession = autofree(SESSION.instantiate())
	session.set("island_layout", FIXTURE.layout())
	return session


func test_menu_new_game_return_twice_have_one_isolated_session() -> void:
	var app: Node = autofree(APP_SCENE.instantiate())
	add_child(app)
	assert_true(app.has_method("start_game"))
	if not app.has_method("start_game"):
		return
	assert_null(app.active_session)
	var menu_children := app.get_children()
	var first_state: Variant
	for cycle: int in range(2):
		app.island_layout = FIXTURE.layout()
		assert_true(app.start_game().ok)
		assert_not_null(app.active_session)
		var expected_children := menu_children.duplicate()
		expected_children.append(app.active_session)
		assert_eq(app.get_children(), expected_children, "只增加当前游戏会话，不复制常驻界面层")
		assert_false(app.get_node("MainMenu").visible)
		assert_false(app.active_session.is_input_blocked())
		assert_eq(app.active_session.world_clock.game_minutes, 480.0)
		if cycle == 0:
			first_state = app.active_session.world_state
		else:
			assert_not_same(app.active_session.world_state, first_state)
		var previous: Node = app.active_session
		previous.return_requested.emit()
		await wait_process_frames(2)
		assert_null(app.active_session)
		assert_false(is_instance_valid(previous))
		assert_eq(app.get_children(), menu_children, "返回后恢复原常驻节点，不泄漏旧会话")
		assert_true(app.get_node("MainMenu").visible)


func test_failed_catalog_keeps_menu_and_explains_reason() -> void:
	var app: Node = autofree(APP_SCENE.instantiate())
	add_child(app)
	assert_true(app.has_method("start_game"))
	if not app.has_method("start_game"):
		return
	app.content_catalog = null
	app.island_layout = FIXTURE.layout()
	assert_false(app.start_game().ok)
	assert_null(app.active_session)
	assert_true(app.get_node("MainMenu").visible)
	assert_string_contains(app.get_node("MainMenu").get_node("%Status").text, "invalid_catalog")


func test_input_map_matches_gdd_keys() -> void:
	for action: StringName in [
		&"move_left",
		&"move_right",
		&"move_up",
		&"move_down",
		&"interact",
		&"pause",
		&"sprint",
		&"sneak"
	]:
		assert_true(InputMap.has_action(action), String(action))


func test_production_island_loads_actual_512_grid_and_spawn_entities() -> void:
	var session: GameSession = autofree(SESSION.instantiate())
	add_child(session)
	assert_true(session.startup_result.ok, String(session.startup_result.code))
	assert_eq(session.grid.map_size, Vector2i(512, 512))
	assert_eq(session.player.position, Vector2(4104, 6664))
	assert_eq(session.world_state.entities.get_all().size(), session.island_layout.entities.size())
	for source: StringName in [&"coast_creek", &"palm_creek", &"coast_sea"]:
		assert_not_null(session.world_state.entities.get_entity(source))
	assert_not_null(session.world_state.entities.get_entity(&"coast_crate_01"))
	assert_true(session.grid.is_walkable(Vector2i(256, 416)))
	assert_false(session.grid.is_walkable(Vector2i(261, 416)))
	assert_false(session.grid.is_walkable(Vector2i.ZERO))


func test_return_confirmation_cancel_escape_and_confirm_use_same_canvas() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.gui_embed_subwindows = true
	add_child(autofree(viewport))
	var app: Node = APP_SCENE.instantiate()
	app.island_layout = FIXTURE.layout()
	viewport.add_child(app)
	var menu_children := app.get_children()
	assert_true(app.start_game().ok)
	var session: GameSession = app.active_session
	session.set_paused(true)
	var menu: Button = session.get_node("PausePanel/Center/Panel/Column/MenuButton")
	menu.pressed.emit()
	var confirmation: Node = session.get_node("%ReturnConfirmation")
	assert_true(confirmation is Control, "确认在同画布中呈现，不创建嵌入原生子窗口")
	if not confirmation is Control:
		return
	assert_true(confirmation.visible)
	session.get_node("%CancelReturnButton").pressed.emit()
	assert_false(confirmation.visible)
	assert_same(app.active_session, session)
	assert_true(session.manual_paused)
	assert_true(session.get_node("%ResumeButton").has_focus())
	menu.pressed.emit()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	viewport.push_input(escape, true)
	await wait_process_frames(1)
	assert_false(confirmation.visible)
	assert_true(session.manual_paused, "Esc先关闭返回确认，游戏仍暂停")
	assert_same(app.active_session, session)
	session.get_node("%ResumeButton").pressed.emit()
	assert_false(session.is_input_blocked())
	session.set_paused(true)
	menu.pressed.emit()
	session.get_node("%ConfirmReturnButton").pressed.emit()
	assert_null(app.active_session)
	await wait_process_frames(2)
	assert_false(is_instance_valid(session))
	assert_true(app.get_node("MainMenu").visible)
	assert_eq(app.get_children(), menu_children)

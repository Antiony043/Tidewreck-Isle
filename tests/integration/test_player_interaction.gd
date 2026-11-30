extends "res://addons/gut/test.gd"

const SESSION: PackedScene = preload("res://scenes/session/game_session.tscn")
const FIXTURE = preload("res://tests/fixtures/world_fixture.gd")


func after_each() -> void:
	for action: StringName in [
		&"move_left", &"move_right", &"move_up", &"move_down", &"sprint", &"sneak"
	]:
		if InputMap.has_action(action):
			Input.action_release(action)


func _session() -> Node:
	var session: Node = autofree(SESSION.instantiate())
	session.set("island_layout", FIXTURE.layout())
	add_child(session)
	return session


func test_scene_contains_initialized_world_player_and_real_content() -> void:
	var session := _session()
	assert_true(session.has_method("is_input_blocked"))
	assert_not_null(session.get("world_state"))
	assert_not_null(session.get("player"))
	if session.get("definitions") == null:
		fail_test("会话必须加载真正内容目录")
		return
	assert_not_null(session.definitions.get_definition(&"wood"))


func test_interaction_distance_occlusion_unknown_and_pause_leave_state_unchanged() -> void:
	var session := _session()
	var interaction: Variant = session.get("interaction")
	assert_not_null(interaction)
	if interaction == null:
		return
	var before: Dictionary = session.world_state.to_snapshot()
	assert_true(interaction.request_interact(&"crate_01").ok)
	assert_eq(interaction.request_interact(&"far_01").code, &"out_of_range")
	assert_eq(interaction.request_interact(&"missing").code, &"unknown_instance")
	session.player.position = Vector2(123, 168)
	assert_eq(interaction.request_interact(&"hidden_01").code, &"occluded")
	session.set_paused(true)
	assert_eq(interaction.request_interact(&"crate_01").code, &"input_blocked")
	assert_eq(session.world_state.to_snapshot(), before)


func test_all_eight_directions_keep_same_walking_speed() -> void:
	var session := _session()
	var player: Variant = session.get("player")
	assert_not_null(player)
	if player == null:
		return
	await wait_physics_frames(2)
	var origin: Vector2 = Vector2(80, 80)
	for direction: Vector2 in [
		Vector2.LEFT,
		Vector2.RIGHT,
		Vector2.UP,
		Vector2.DOWN,
		Vector2(-1, -1),
		Vector2(1, -1),
		Vector2(-1, 1),
		Vector2(1, 1)
	]:
		player.position = origin
		if direction.x != 0:
			Input.action_press(&"move_right" if direction.x > 0 else &"move_left")
		if direction.y != 0:
			Input.action_press(&"move_down" if direction.y > 0 else &"move_up")
		await wait_physics_frames(6)
		assert_almost_eq(player.velocity.length(), 48.0, 0.001)
		assert_gt(player.position.distance_to(origin), 0.0)
		after_each()


func test_physics_wall_coast_shallows_and_pause_use_grid_contract() -> void:
	var session := _session()
	var player: Variant = session.get("player")
	assert_not_null(player)
	if player == null:
		return
	await wait_physics_frames(2)
	player.position = Vector2(120, 168)
	Input.action_press(&"move_right")
	await wait_physics_frames(30)
	assert_lt(player.position.x, 125.0)
	assert_true(session.grid.is_walkable(session.grid.world_to_cell(player.position)))
	after_each()
	player.position = Vector2(40, 80)
	Input.action_press(&"move_left")
	await wait_physics_frames(60)
	assert_gte(player.position.x, 19.9)
	assert_lt(player.position.x, 32.0, "浅滩允许角色进入")
	assert_eq(
		session.grid.terrain_at(session.grid.world_to_cell(player.position)),
		WorldGrid.Terrain.SHALLOW_WATER
	)
	session.set_paused(true)
	var paused: Vector2 = player.position
	var clock: float = session.world_clock.game_minutes
	await wait_physics_frames(5)
	assert_eq(player.position, paused)
	assert_eq(session.world_clock.game_minutes, clock)


func test_focus_return_does_not_clear_manual_pause_and_ui_consumes_interact() -> void:
	var session := _session()
	assert_true(session.has_method("set_focus_paused"))
	if not session.has_method("set_focus_paused"):
		return
	session.set_paused(true)
	session.set_focus_paused(true)
	session.set_focus_paused(false)
	assert_true(session.is_input_blocked())
	var resume: Button = session.get_node("%ResumeButton")
	resume.grab_focus()
	var before: int = session.interaction.completed_requests
	var event := InputEventKey.new()
	event.physical_keycode = KEY_E
	event.pressed = true
	session._unhandled_input(event)
	assert_eq(session.interaction.completed_requests, before)
	resume.pressed.emit()
	assert_false(session.is_input_blocked())
	assert_false(resume.has_focus())


func test_simultaneous_sessions_own_separate_physics_worlds() -> void:
	var first := _session()
	var second := _session()
	var first_view := first.get_node("WorldViewport") as SubViewport
	var second_view := second.get_node("WorldViewport") as SubViewport
	assert_not_same(first_view.world_2d, second_view.world_2d)


func test_actual_ui_click_pauses_without_requesting_world_interaction() -> void:
	var ui_viewport := SubViewport.new()
	ui_viewport.size = Vector2i(1280, 720)
	add_child(autofree(ui_viewport))
	var session: GameSession = SESSION.instantiate()
	session.island_layout = FIXTURE.layout()
	ui_viewport.add_child(session)
	await wait_process_frames(2)
	var button: Button = session.get_node("HUD/TopBar/Row/PauseButton")
	var point: Vector2 = button.get_global_rect().get_center()
	var before: int = session.interaction.completed_requests
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		ui_viewport.push_input(event, true)
	assert_true(session.manual_paused)
	assert_eq(session.interaction.completed_requests, before)

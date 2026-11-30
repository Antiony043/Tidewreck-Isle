extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _fauna(s: GameSession) -> Variant:
	var fauna: Variant = s._wildlife.get("fauna")
	assert_not_null(fauna, "动物必须有真实群体、尸体和72小时补充")
	return fauna


func _time(s: GameSession, minute: float) -> void:
	s.world_clock.game_minutes = minute
	s.weather.day_plan(floori(minute / 1440.0))
	s._wildlife.camp_events.advance_to(minute, false)


func test_fractional_death_deadline_survives_real_json_file_roundtrip() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fauna: Variant = _fauna(s)
	fauna.advance()
	_time(s, 7375.695001711545)
	var deer: ForestDeer = fauna.deer[0]
	var id := deer.entity.instance_id
	deer.receive_hit(100.0, deer.position)
	_time(s, 7384.53944615586)
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, "真实分数死亡时刻写入JSON再读不能被尾差拒绝：" + String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	assert_eq(s.world_state.entities.get_entity(id).kind, &"carcass")
	assert_eq(s.supplies.inventory.get_inventory(id).stacks.size(), 3)
	var broken := SessionRestorer.capture(s)
	var key: String = s._wildlife.fauna._bodies[id].spawn
	broken.wildlife.fauna.spawns[key].due += 0.01
	assert_true(app.saves.write_slot(1, "manual_2", broken).ok)
	assert_eq(app.load_game("manual_2").code, &"invalid_fauna", "实际偏移仍是坏档")
	assert_same(app.active_session, s)
	await wait_process_frames(2)


func test_daytime_population_and_deer_flight_survive_restore_without_new_identity() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fauna: Variant = _fauna(s)
	if fauna == null:
		return
	_time(s, 480.0)
	fauna.advance()
	assert_eq(fauna.deer.size(), 4)
	assert_eq(s.combat.boars.size(), 3)
	var deer: Variant = fauna.deer[0]
	var id: StringName = deer.entity.instance_id
	deer.receive_hit(10.0, deer.position + Vector2(32, 0))
	var goal: Vector2 = deer.flee_goal
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s._wildlife.get("fauna").deer[0].entity.instance_id, id)
	assert_eq(s._wildlife.get("fauna").deer[0].health, 25.0)
	assert_eq(s._wildlife.get("fauna").deer[0].flee_goal, goal)
	assert_eq(s.combat.boars.size(), 3)
	await get_tree().process_frame


func test_dead_animals_retain_loot_age_and_replenish_with_different_ids() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fauna: Variant = _fauna(s)
	if fauna == null:
		return
	_time(s, 480.0)
	fauna.advance()
	var deer: Variant = fauna.deer[0]
	var deer_id: StringName = deer.entity.instance_id
	deer.receive_hit(100.0, deer.position)
	s.combat.boars[0].receive_hit(100.0, s.combat.boars[0].position)
	assert_eq(s.supplies.inventory.get_inventory(deer_id).stacks[1].quantity, 1)
	_time(s, 3361.0)
	fauna.advance()
	assert_eq(s.world_state.entities.get_entity(deer_id).kind, &"animal_remains")
	assert_eq(s.world_state.entities.get_entity(&"forest_boar_01").kind, &"animal_remains")
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	fauna = s._wildlife.get("fauna")
	_time(s, 4801.0)
	fauna.advance()
	assert_eq(fauna.deer.size(), 5)
	assert_eq(s.combat.boars.size(), 4)
	assert_eq(s.combat.boars[0].health, 0.0, "原野猪尸体不能复活发奖")
	assert_ne(s.combat.boars.back().entity.instance_id, &"forest_boar_01")
	assert_ne(fauna.deer.back().entity.instance_id, deer_id)
	assert_eq(s.supplies.inventory.get_inventory(deer_id).stacks.size(), 3)
	assert_eq(s.supplies.inventory.get_inventory(&"forest_boar_01").stacks.size(), 3)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_eq(app.active_session.combat.boars.size(), 4)
	await get_tree().process_frame


func test_skinning_across_remains_transition_is_recoverable_and_wears_knife_once() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fauna: Variant = _fauna(s)
	if fauna == null:
		return
	_time(s, 480.0)
	fauna.advance()
	var deer: Variant = fauna.deer[0]
	var id: StringName = deer.entity.instance_id
	deer.receive_hit(100.0, deer.position)
	_time(s, 3359.0)
	var knife := F.stack(&"skinning_knife", &"salvage_knife")
	knife.durability = 40.0
	assert_true(s.supplies.inventory.add(&"pack", knife).ok)
	s.player.position = deer.position + Vector2(16, 0)
	assert_true(s.inspect_target(id).ok)
	s.advance_simulation(3.0)
	assert_eq(s.world_state.entities.get_entity(id).kind, &"animal_remains")
	assert_not_null(s.supplies.active)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(5.0)
	assert_true(s._inventory_panel.visible)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"skinning_knife").durability, 39.0)
	assert_eq(s.supplies.inventory.get_inventory(id).stacks.size(), 3)
	await get_tree().process_frame


func test_new_population_respects_player_spawn_exclusion() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fauna: Variant = _fauna(s)
	if fauna == null:
		return
	_time(s, 480.0)
	var cell: Vector2i = s.island_layout.get("deer_spawns").values()[0]
	s.player.position = s.grid.cell_to_world(cell)
	s.player.get_node("Camera2D").global_position = s.player.position
	fauna.advance()
	for actor: Variant in fauna.deer:
		assert_gt(actor.position.distance_to(s.player.position), 24.0 * WorldGrid.CELL_SIZE)
	await get_tree().process_frame


func test_legacy_dead_boar_stays_dead_and_unknown_death_time_starts_at_saved_minute() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fauna: Variant = _fauna(s)
	if fauna == null:
		return
	s.combat.boars[0].receive_hit(80.0, s.player.position)
	_time(s, 1000.0)
	assert_true(app.save_game("quick").ok)
	var original := s.supplies.inventory.get_inventory(&"forest_boar_01").to_snapshot()
	# Explicit v22 fixture: the former format had no animal-group death timestamp.
	var path: String = app.saves.slot_path(1, "quick")
	var envelope: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var body: Dictionary = JSON.parse_string(envelope.body)
	body.content_version = 22
	body.state.wildlife.erase("fauna")
	var encoded := JSON.stringify(body)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"body": encoded, "sha256": encoded.sha256_text()}))
	file.close()
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.combat.boars[0].health, 0.0)
	assert_eq(s.combat.boars[0].entity.instance_id, &"forest_boar_01")
	assert_eq(s.supplies.inventory.get_inventory(&"forest_boar_01").to_snapshot(), original)
	var restored: Dictionary = s._wildlife.get("fauna").to_snapshot()
	assert_eq(restored.spawns.forest_boar_01.due, 5320.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	await get_tree().process_frame


func test_invalid_population_generation_keeps_live_session_and_existing_loot() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fauna: Variant = _fauna(s)
	if fauna == null:
		return
	_time(s, 480.0)
	fauna.advance()
	var snapshot := SessionRestorer.capture(s)
	snapshot.wildlife.fauna.spawns.deer_east.generation = 2
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	assert_false(app.load_game("quick").ok)
	assert_same(app.active_session, s)
	assert_eq(fauna.deer.size(), 4)
	await get_tree().process_frame


func test_dynamic_boar_outside_island_is_rejected_without_replacing_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fauna: Variant = _fauna(s)
	if fauna == null:
		return
	_time(s, 480.0)
	fauna.advance()
	var id: StringName = s.combat.boars[1].entity.instance_id
	var snapshot := SessionRestorer.capture(s)
	for row: Dictionary in snapshot.world.entities:
		if row.id == String(id):
			row.position = [-32.0, 0.0]
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	assert_false(app.load_game("quick").ok, "动态动物也须符合岛图坐标边界")
	assert_same(app.active_session, s)
	await get_tree().process_frame


func test_saved_population_cannot_omit_the_canonical_first_boar() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var fauna: Variant = _fauna(s)
	if fauna == null:
		return
	var snapshot := SessionRestorer.capture(s)
	snapshot.wildlife.fauna.spawns.forest_boar_01.generation = 0
	snapshot.wildlife.fauna.bodies = []
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	assert_false(app.load_game("quick").ok, "已有固定野猪必须有第一代归属，不能下一帧重生撞ID")
	assert_same(app.active_session, s)
	await get_tree().process_frame

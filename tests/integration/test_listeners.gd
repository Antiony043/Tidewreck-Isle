extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _wildlife(s: GameSession) -> Variant:
	var wildlife: Variant = s.get("_wildlife")
	assert_not_null(wildlife, "听行者须接入真实会话、出生点和存档")
	return wildlife


func _surface(s: GameSession) -> Array[MarshListener]:
	var actors: Array[MarshListener] = []
	for actor: MarshListener in s._wildlife.listeners:
		if s.grid.space_at(s.grid.world_to_cell(actor.position)) == &"surface":
			actors.append(actor)
	return actors


func _time(s: GameSession, minute: float) -> void:
	s.world_clock.game_minutes = minute
	s.weather.day_plan(floori(minute / 1440.0))


func test_night_spawn_avoids_player_and_preserves_live_health_and_search() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var wildlife: Variant = _wildlife(s)
	if wildlife == null:
		return
	wildlife.advance()
	assert_eq(_surface(s).size(), 0, "湿地白天不刷新夜行个体")
	_time(s, 1200.0)
	wildlife.advance()
	assert_eq(_surface(s).size(), 3)
	var actor: Variant = _surface(s)[0]
	var id: StringName = actor.entity.instance_id
	actor.hear_noise(actor.position + Vector2(112, 0), 24.0)
	actor.receive_hit(12.0, actor.position + Vector2(112, 0))
	var last_known: Vector2 = actor.last_known
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(_surface(s).size(), 3)
	var restored: Variant = _surface(s)[0]
	assert_eq(restored.entity.instance_id, id)
	assert_eq(restored.health, 58.0)
	assert_eq(restored.phase, &"chase")
	assert_eq(restored.last_known, last_known)
	await get_tree().process_frame


func test_death_loot_remains_and_four_day_replacement_has_new_identity() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var wildlife: Variant = _wildlife(s)
	if wildlife == null:
		return
	_time(s, 1200.0)
	wildlife.advance()
	var actor: Variant = _surface(s)[0]
	var id: StringName = actor.entity.instance_id
	actor.receive_hit(100.0, actor.position + Vector2(16, 0))
	var bag := s.supplies.inventory.get_inventory(id)
	assert_not_null(bag)
	assert_eq(bag.stacks.size(), 2)
	assert_eq(bag.stacks[0].definition_id, &"resin")
	assert_eq(bag.stacks[0].quantity, 2)
	assert_eq(bag.stacks[1].definition_id, &"ore")
	actor.receive_hit(100.0, actor.position)
	assert_eq(s.supplies.inventory.get_inventory(id).stacks.size(), 2)
	_time(s, 4081.0)
	wildlife.advance()
	assert_string_contains(actor.entity.display_name, "残骸")
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	wildlife = s.get("_wildlife")
	_time(s, 6961.0)
	wildlife.advance()
	assert_eq(_surface(s).size(), 4, "保留旧尸体，新增一个实际替代个体")
	assert_ne(_surface(s).back().entity.instance_id, id)
	assert_eq(_surface(s).back().health, 70.0)
	assert_eq(s.supplies.inventory.get_inventory(id).stacks.size(), 2, "刷新不销毁未取出的旧掉落")
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_eq(_surface(app.active_session).size(), 4)
	await get_tree().process_frame


func test_player_and_visible_area_prevent_spawn_and_corrupt_body_keeps_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var wildlife: Variant = _wildlife(s)
	if wildlife == null:
		return
	_time(s, 1200.0)
	s.player.position = s.grid.cell_to_world(Vector2i(125, 232))
	s.player.get_node("Camera2D").global_position = s.player.position
	wildlife.advance()
	assert_eq(_surface(s).size(), 0, "玩家24米内与可见画面不得突然生成")
	s.player.position = s.grid.cell_to_world(s.island_layout.spawn_cell)
	s.player.get_node("Camera2D").global_position = s.player.position
	_time(s, 1206.0)
	wildlife.advance()
	assert_eq(_surface(s).size(), 3)
	var snapshot := SessionRestorer.capture(s)
	snapshot.wildlife.bodies[0].actor.health = 71.0
	assert_true(app.saves.write_slot(1, "quick", snapshot).ok)
	assert_false(app.load_game("quick").ok)
	assert_same(app.active_session, s)
	assert_eq(_surface(s)[0].health, 70.0)
	await get_tree().process_frame


func test_existing_camp_keeps_its_sixteen_metre_spawn_exclusion() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var wildlife: Variant = _wildlife(s)
	if wildlife == null:
		return
	for item: StringName in {&"wood": 4, &"stone": 6}:
		var stack: ItemStack = F.stack(item, item, {&"wood": 4, &"stone": 6}[item])
		assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	s.player.position = s.grid.cell_to_world(Vector2i(125, 238))
	assert_true(s.start_building(&"b_firepit", Vector2i(124, 236), 0).ok)
	s.advance_simulation(16.0)
	s.player.position = s.grid.cell_to_world(s.island_layout.spawn_cell)
	s.player.get_node("Camera2D").global_position = s.player.position
	_time(s, 1200.0)
	wildlife.advance()
	assert_eq(_surface(s).size(), 1, "营地16米内的两个出生点保持空置")
	assert_eq(_surface(s)[0].home, s.grid.cell_to_world(Vector2i(128, 216)))
	await get_tree().process_frame


func test_warned_listener_defers_automatic_save_until_player_is_safe() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var wildlife: Variant = _wildlife(s)
	if wildlife == null:
		return
	_time(s, 1200.0)
	wildlife.advance()
	var actor: Variant = _surface(s)[0]
	s.player.position = actor.position + Vector2(160, 0)
	actor.hear_noise(s.player.position, 24.0)
	s.played_seconds = 600.0
	assert_true(SaveControls.near_threat(s), "存档提示须识别新的已警戒敌人")
	app._on_auto_due()
	assert_false(FileAccess.file_exists(app.saves.slot_path(1, "auto_1")))
	assert_true(s.get_node("%SavePending").visible)
	s.player.position = s.grid.cell_to_world(s.island_layout.spawn_cell)
	app._on_auto_due()
	assert_true(app.saves.read_slot(1, "auto_1").ok, "远离威胁后照常存档")
	await get_tree().process_frame

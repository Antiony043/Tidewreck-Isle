extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func test_snapshot_names_current_cave_and_bad_space_preserves_live_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s.player.position = s.grid.cell_to_world(Vector2i(24, 64))
	var saved := SessionRestorer.capture(s)
	assert_eq(saved.get("space"), "cave_resonance")
	assert_eq(SaveRepository.CONTENT_VERSION, 37)
	saved.space = "surface"
	assert_true(app.saves.write_slot(1, "quick", saved).ok)
	assert_false(app.load_game("quick").ok)
	assert_same(app.active_session, s)


func test_legacy_v29_adds_new_exits_and_spawns_without_replacing_old_inventory() -> void:
	var first := _start()
	var original: GameSession = first.active_session
	var saved := SessionRestorer.capture(original)
	saved.erase("space")
	saved.expedition.erase("caves")
	saved.world.entities = saved.world.entities.filter(
		func(row: Dictionary) -> bool: return row.kind != "cave_exit"
	)
	# A synthetic v29 input predates both the v30 cave sources and v35 species sources.
	for key: String in [
		"cave_resonance_01",
		"cave_tidal_01",
		"caller_relay_night_01",
		"caller_resonance_01",
		"caller_tidal_01",
		"warden_resonance_01"
	]:
		saved.wildlife.spawns.erase(key)
	var supplies: Dictionary = saved.supplies.duplicate(true)
	var second := _start()
	var restored: GameSession = second.active_session
	assert_true(SessionRestorer.restore(restored, saved, 29).ok)
	assert_eq(restored.supplies.locks.to_snapshot(), supplies)
	for id: StringName in [&"cave_resonance_quarry_exit", &"cave_tidal_bay_exit"]:
		assert_not_null(restored.world_state.entities.get_entity(id))
	var sources: Dictionary = restored._wildlife.to_snapshot().spawns
	var source_ids := sources.keys()
	source_ids.sort()
	assert_eq(
		source_ids,
		[
			"caller_relay_night_01",
			"caller_resonance_01",
			"caller_tidal_01",
			"cave_resonance_01",
			"cave_tidal_01",
			"marsh_east",
			"marsh_north",
			"marsh_south",
			"warden_resonance_01"
		]
	)
	for key: String in [
		"caller_relay_night_01", "caller_resonance_01", "caller_tidal_01", "warden_resonance_01"
	]:
		assert_eq(sources[key], {"generation": 0, "due": 0.0}, "旧档补来源，不凭空生成活体")


func test_snapshot_cannot_move_cave_listener_into_surface_or_another_cave() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s._wildlife.advance()
	var actor_id := s._wildlife.listeners[0].entity.instance_id
	for destination: Vector2i in [s.island_layout.spawn_cell, Vector2i(424, 445)]:
		var saved := SessionRestorer.capture(s)
		for row: Dictionary in saved.world.entities:
			if row.id == String(actor_id):
				row.position = SnapshotCodec.encode_position(s.grid.cell_to_world(destination))
		assert_true(app.saves.write_slot(1, "quick", saved).ok)
		assert_false(app.load_game("quick").ok)
		assert_same(app.active_session, s)
	await get_tree().process_frame


func test_fractional_cave_death_time_survives_actual_json_write_and_read() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s.world_clock.game_minutes = 480.0 + 12.0 / 12345.123
	s._wildlife.advance()
	var actor: MarshListener = s._wildlife.listeners[0]
	var id := actor.entity.instance_id
	actor.receive_hit(100.0, actor.position)
	assert_true(app.save_game("quick").ok)
	var restored: OperationResult = app.load_game("quick")
	assert_true(restored.ok, String(restored.code))
	if restored.ok:
		assert_not_null(app.active_session.supplies.inventory.get_inventory(id))
		assert_eq(app.active_session.world_state.entities.get_entity(id).kind, &"container")
		var live: GameSession = app.active_session
		var broken := SessionRestorer.capture(live)
		broken.wildlife.spawns.cave_resonance_01.due += 0.001
		assert_true(app.saves.write_slot(1, "quick", broken).ok)
		assert_false(app.load_game("quick").ok, "实质修改补充时刻仍拒绝")
		assert_same(app.active_session, live)
	await get_tree().process_frame

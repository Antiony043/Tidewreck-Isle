extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _pick(s: GameSession) -> void:
	var pick := F.stack(&"sulfur_pick", &"pickaxe")
	pick.durability = 100.0
	assert_true(s.supplies.inventory.add(&"pack", pick).ok)


func test_two_existing_mines_have_sulfur_without_adding_or_moving_any_point() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var points := 0
	var sulfur := 0
	for id: String in NewGameFactory.LOADOUT.gather_points:
		var row: Dictionary = NewGameFactory.LOADOUT.gather_points[id]
		if not row.has("required_tool"):
			continue
		points += 1
		if row.item != "sulfur_ore":
			continue
		sulfur += 1
		assert_true(id in ["ridge_ore_05", "ridge_ore_06"])
		assert_eq(row.quantity, 3)
		assert_eq(row.regrow_minutes, 5760)
		assert_eq(row.action_minutes, 4.0)
	assert_eq(points, 12)
	assert_eq(sulfur, 2)
	assert_eq(s.world_state.entities.get_entity(&"ridge_ore_05").position, Vector2(4504, 3656))
	assert_eq(s.world_state.entities.get_entity(&"ridge_ore_06").position, Vector2(4376, 3720))
	assert_true(s.definitions.get_definition(&"sulfur_ore") is ItemDefinition)
	assert_true(s.definitions.get_definition(&"scent_pouch") is ItemDefinition)


func test_current_mine_reserves_exact_sulfur_yield_then_regrows_at_96_hours() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_pick(s)
	var vein := s.world_state.entities.get_entity(&"ridge_ore_05")
	s.player.position = vein.position
	assert_true(s.inspect_target(vein.instance_id).ok)
	assert_eq(s.supplies.active.parameters, {"product": "sulfur_ore", "quantity": 3})
	s.advance_simulation(6.0)
	assert_null(s.supplies.active)
	assert_true(vein.depleted)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"sulfur_ore", 0), 3)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"sulfur_pick").durability, 99.0)
	assert_almost_eq(vein.regrow_at - s.world_clock.game_minutes, 5760.0, 0.0001)
	s.world_state.regrow_due(vein.regrow_at - 0.01)
	assert_true(vein.depleted)
	s.world_state.regrow_due(vein.regrow_at)
	assert_false(vein.depleted)


func test_old_empty_mine_keeps_ore_promise_through_second_current_save() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_pick(s)
	var vein := s.world_state.entities.get_entity(&"ridge_ore_06")
	s.player.position = vein.position
	assert_true(s.inspect_target(vein.instance_id).ok)
	s.advance_simulation(1.5)
	var legacy := SessionRestorer.capture(s)
	for action: Dictionary in legacy.supplies.actions:
		if action.action_id == legacy.active:
			action.parameters = {}
	var remaining := s.supplies.locks.remaining(s.supplies.active.action_id)
	assert_true(app.saves.write_slot(1, "quick", legacy).ok)
	var path: String = app.saves.slot_path(1, "quick")
	var envelope: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var body: Dictionary = JSON.parse_string(envelope.body)
	body.content_version = 32
	var encoded := JSON.stringify(body)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"body": encoded, "sha256": encoded.sha256_text()}))
	file.close()
	var candidate: OperationResult = app.load_game("quick")
	assert_true(candidate.ok, String(candidate.code))
	if not candidate.ok:
		return
	s = app.active_session
	s.set_process(false)
	await wait_process_frames(2)
	assert_eq(s.supplies.active.parameters, {"product": "ore", "quantity": 3})
	assert_eq(s.supplies.locks.remaining(s.supplies.active.action_id), remaining)
	assert_eq(s.supplies.inventory.available_quantity(&"pack", &"sulfur_pick"), 0)
	assert_false(s.world_state.entities.get_entity(vein.instance_id).depleted)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	await wait_process_frames(2)
	assert_eq(s.supplies.active.parameters.product, "ore")
	assert_eq(int(s.supplies.active.parameters.quantity), 3)
	s.advance_simulation(4.6)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"ore", 0), 3)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"sulfur_ore", 0), 0)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"sulfur_pick").durability, 99.0)
	s.advance_simulation(0.5)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"ore", 0), 3)


func test_workbench_scent_batches_reserve_real_costs_cancel_and_restore_once() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for spec: Array in [[&"wood", 10], [&"stone", 4], [&"rope", 2]]:
		assert_true(
			(
				s
				. supplies
				. inventory
				. add(&"pack", F.stack(s.supplies.inventory._new_instance_id(), spec[0], spec[1]))
				. ok
			)
		)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_workbench", Vector2i(250, 413), 0).ok)
	s.advance_simulation(30.1)
	var bench: StringName = s.buildings.facilities.keys()[0]
	for spec: Array in [[&"herb", 4], [&"sulfur_ore", 2], [&"cloth", 2]]:
		assert_true(
			(
				s
				. supplies
				. inventory
				. add(&"pack", F.stack(s.supplies.inventory._new_instance_id(), spec[0], spec[1]))
				. ok
			)
		)
	var cloth_before: int = s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0)
	assert_eq(CraftingService.bench_for(&"r_scent"), &"b_workbench")
	assert_eq(s.supplies.start_craft(&"r_scent", &"", s.player.position).code, &"requires_bench")
	var started := s.supplies.start_craft(
		&"r_scent", &"", s.player.position, &"", &"", &"", bench, 2
	)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	assert_eq(s.supplies.active.remaining_duration, 16.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"sulfur_ore", 0), 0)
	s.supplies.cancel()
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"sulfur_ore", 0), 2)
	assert_true(
		s.supplies.start_craft(&"r_scent", &"", s.player.position, &"", &"", &"", bench, 2).ok
	)
	s.advance_simulation(6.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	await wait_process_frames(2)
	s.advance_simulation(18.1)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"scent_pouch", 0), 4)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"herb", 0), 0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"sulfur_ore", 0), 0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"cloth", 0), cloth_before - 2)
	s.advance_simulation(1.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"scent_pouch", 0), 4)
	assert_not_null(ItemIcons.texture(&"sulfur_ore"))
	assert_not_null(ItemIcons.texture(&"scent_pouch"))
	assert_not_null(ItemIcons.texture(&"r_scent"))
	assert_eq(ItemIcons.texture(&"r_scent").region, ItemIcons.texture(&"scent_pouch").region)


func test_scent_action_uses_one_pouch_after_one_minute_and_rejects_repeat() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"qa_scent", &"scent_pouch", 2)).ok)
	var started := s.supplies.use(&"qa_scent", &"", false, s.player.position)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return
	assert_eq(s.supplies.active.action_type, &"apply_scent")
	assert_eq(s.supplies.active.remaining_duration, 1.0)
	s.advance_simulation(0.75)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"qa_scent").quantity, 2)
	s.player.position.x += 1
	s.advance_simulation(0.01)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"qa_scent").quantity, 2)
	assert_true(s.supplies.use(&"qa_scent", &"", false, s.player.position).ok)
	s.advance_simulation(1.5)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"qa_scent").quantity, 1)
	assert_eq(s.survival_state.get("scent_minutes"), 240.0)
	assert_eq(s.supplies.use(&"qa_scent", &"", false, s.player.position).code, &"effect_active")
	assert_eq(s.supplies.inventory.get_item(&"pack", &"qa_scent").quantity, 1)
	s.set_paused(true)
	s.advance_simulation(360.0)
	assert_eq(s.survival_state.get("scent_minutes"), 240.0)
	s.set_paused(false)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	await wait_process_frames(2)
	assert_eq(s.survival_state.get("scent_minutes"), 240.0)
	s.advance_simulation(1.5)
	assert_eq(s.survival_state.get("scent_minutes"), 239.0)


func test_back_facing_quiet_player_leaves_a_real_scent_cue() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s._wildlife.fauna.advance()
	var dog := s.combat.dogs[0]
	dog.facing = Vector2.DOWN
	s.player.position = dog.position + Vector2.UP * 4.0 * WorldGrid.CELL_SIZE
	s.player.activity = &"sneak"
	var at := s.player.position
	s.advance_simulation(0.05)
	assert_eq(dog.phase, &"search", "背向/4米静潜，视听均未命中时应闻到独立位置线索")
	assert_eq(dog.last_known, at)


func test_scent_expiration_inside_frame_is_independent_of_step_partition() -> void:
	var outcomes: Array[Dictionary] = []
	for pieces: int in [1, 6]:
		var app := _start()
		var s: GameSession = app.active_session
		s._wildlife.fauna.advance()
		var dog := s.combat.dogs[0]
		dog.facing = Vector2.DOWN
		s.player.position = dog.position + Vector2.UP * 4.0 * WorldGrid.CELL_SIZE
		s.player.activity = &"sneak"
		s.survival_state.scent_minutes = 0.01
		for i: int in pieces:
			s.advance_simulation(0.03 / pieces)
		outcomes.append({"position": dog.position, "phase": dog.phase, "remaining": dog.remaining})
	assert_eq(outcomes[0].phase, outcomes[1].phase)
	assert_almost_eq(outcomes[0].position.x, outcomes[1].position.x, 0.001)
	assert_almost_eq(outcomes[0].position.y, outcomes[1].position.y, 0.001)
	assert_almost_eq(outcomes[0].remaining, outcomes[1].remaining, 0.0001)


func test_masking_changes_only_scent_not_front_sight_or_real_noise() -> void:
	for masked: bool in [false, true]:
		var app := _start()
		var s: GameSession = app.active_session
		s._wildlife.fauna.advance()
		var dog := s.combat.dogs[0]
		dog.facing = Vector2.DOWN
		s.player.position = dog.position + Vector2.UP * 4.0 * WorldGrid.CELL_SIZE
		s.player.activity = &"sneak"
		s.survival_state.scent_minutes = 240.0 if masked else 0.0
		s.advance_simulation(0.05)
		assert_eq(dog.phase, &"rest" if masked else &"search")
		dog.facing = Vector2.UP
		s.advance_simulation(0.45)
		assert_eq(dog.phase, &"chase", "驱味不减少真正视觉识别")
		dog.phase = &"rest"
		dog.facing = Vector2.DOWN
		s.combat.hear(s.player.position, 10.0)
		assert_eq(dog.phase, &"search", "疾跑声原10米不减半")


func test_current_corrupt_mining_promises_keep_live_world_and_original_reserved_tool() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_pick(s)
	var vein := s.world_state.entities.get_entity(&"ridge_ore_05")
	s.player.position = vein.position
	assert_true(s.inspect_target(vein.instance_id).ok)
	var original := SessionRestorer.capture(s)
	for promise: Dictionary in [
		{},
		{"product": "sulfur_ore", "quantity": 4},
		{"product": "electronics", "quantity": 3},
		{"product": "sulfur_ore", "quantity": "3"},
		{"product": "sulfur_ore", "quantity": 3, "extra": true}
	]:
		var corrupt := original.duplicate(true)
		for action: Dictionary in corrupt.supplies.actions:
			if action.action_id == corrupt.active:
				action.parameters = promise
		assert_true(app.saves.write_slot(1, "manual_1", corrupt).ok)
		var path: String = app.saves.slot_path(1, "manual_1")
		var hash := FileAccess.get_sha256(path)
		assert_false(app.load_game("manual_1").ok)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), original)
		assert_eq(FileAccess.get_sha256(path), hash)
	await wait_process_frames(2)


func test_invalid_scent_timer_or_active_use_keeps_live_session_and_two_pouches() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"bad_scent", &"scent_pouch", 2)).ok)
	assert_true(s.supplies.use(&"bad_scent", &"", false, s.player.position).ok)
	var original := SessionRestorer.capture(s)
	for value: Variant in [-1.0, 241.0, "240", null, 1.0]:
		var corrupt := original.duplicate(true)
		if value == null:
			corrupt.survival.erase("scent_minutes")
		else:
			corrupt.survival.scent_minutes = value
		assert_true(app.saves.write_slot(1, "manual_1", corrupt).ok)
		assert_false(app.load_game("manual_1").ok)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), original)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"bad_scent").quantity, 2)
	await wait_process_frames(2)

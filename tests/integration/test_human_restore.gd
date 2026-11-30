extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	app.active_session._wildlife.humans.advance()
	return app


func test_search_corpse_store_own_tool_and_reload_preserves_all_current_contents() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var actor: HumanScavenger = s._wildlife.humans.actors[0]
	var id := actor.entity.instance_id
	actor.receive_hit(100.0, actor.position)
	s.player.position = actor.position
	assert_true(s.inspect_target(id).ok)
	s.advance_simulation(3.1)
	assert_true(s._inventory_panel.visible)
	assert_true(s.transfer_item(&"pack", &"start_canteen", 1).ok, "合法把自己的水具放进已搜尸体")
	s.close_inventory()
	var contents := s.supplies.inventory.get_inventory(id).to_snapshot()
	assert_not_null(s.supplies.inventory.get_item(id, &"start_canteen"))
	var snapshot := SessionRestorer.capture(s)
	assert_true(snapshot.has("humans"), "内容31必须保存人类来源和世代")
	assert_eq(SaveRepository.CONTENT_VERSION, 37)
	assert_true(app.save_game("quick").ok)
	var result: OperationResult = app.load_game("quick")
	assert_true(result.ok, String(result.code))
	if result.ok:
		s = app.active_session
		s.set_process(false)
		assert_eq(s.supplies.inventory.get_inventory(id).to_snapshot(), contents)
		assert_not_null(s.supplies.inventory.get_item(id, &"start_canteen"))
		assert_true(s.world_state.entities.get_entity(id).opened)
		assert_eq(s._wildlife.humans.actors[0].health, 0.0)
	await get_tree().process_frame


func test_warning_windup_reload_hits_once_then_observes_recovery() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var actor: HumanScavenger = s._wildlife.humans.actors[0]
	s.player.position = actor.position + Vector2.DOWN * 16
	s.combat.advance(0.35, false, &"")
	assert_eq(actor.phase, &"warning")
	var remaining := actor.remaining
	var health := s.survival_state.health
	assert_true(app.save_game("quick").ok)
	var result: OperationResult = app.load_game("quick")
	assert_true(result.ok, String(result.code))
	if result.ok:
		s = app.active_session
		s.set_process(false)
		assert_almost_eq(s._wildlife.humans.actors[0].remaining, remaining, 0.000000001)
		s.combat.advance(remaining + 0.05, false, &"")
		assert_almost_eq(s.survival_state.health, health - 14.0, 0.00000001)
		s.combat.advance(0.5, false, &"")
		assert_almost_eq(s.survival_state.health, health - 14.0, 0.00000001)
	await get_tree().process_frame


func test_waiting_five_day_reinforcement_restores_warning_and_walks_from_entry() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	s.world_clock.game_minutes = 480.0 + 12.0 / 12345.123
	var actor: HumanScavenger = s._wildlife.humans.actors[0]
	actor.receive_hit(100.0, actor.position)
	for other: HumanScavenger in s._wildlife.humans.actors:
		if String(other.entity.instance_id).begins_with("human_village_") and other.health > 0.0:
			other.receive_hit(100.0, other.position)
	var due: float = s._wildlife.humans.to_snapshot().outposts.village.reinforce_at
	s.world_clock.game_minutes = due - 120.0
	s.weather.day_plan(floori(s.world_clock.game_minutes / 1440.0))
	s._wildlife.humans.advance()
	assert_true(s._wildlife.humans.to_snapshot().outposts.village.warned)
	# This jump-time fixture must synchronize the event clock before making a readable save.
	s._wildlife.camp_events.advance_live()
	assert_true(app.save_game("quick").ok)
	var result: OperationResult = app.load_game("quick")
	assert_true(result.ok, String(result.code))
	if result.ok:
		s = app.active_session
		s.set_process(false)
		assert_almost_eq(
			s._wildlife.humans.to_snapshot().outposts.village.reinforce_at, due, 0.000000001
		)
		assert_true(s._wildlife.humans.to_snapshot().outposts.village.warned)
		s.world_clock.game_minutes = due + 5.0
		s._wildlife.humans.advance()
		assert_eq(s._wildlife.humans.actors.size(), 10)
		assert_eq(s.grid.world_to_cell(s._wildlife.humans.actors[7].position), Vector2i(371, 334))
	await get_tree().process_frame


func test_bad_human_identity_generation_and_clear_time_keep_live_session_and_file() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for fault: String in ["missing", "duplicate", "slot", "dead", "clear"]:
		var data := SessionRestorer.capture(s)
		match fault:
			"missing":
				data.erase("humans")
			"duplicate":
				data.humans.bodies.append(data.humans.bodies[0].duplicate(true))
			"slot":
				data.humans.bodies[0].slot = "fake_slot"
			"dead":
				data.humans.bodies[0].died_at = s.world_clock.game_minutes
			"clear":
				data.humans.outposts.village.cleared_at = s.world_clock.game_minutes
				data.humans.outposts.village.reinforce_at = s.world_clock.game_minutes + 7200.0
		assert_true(app.saves.write_slot(1, "quick", data).ok)
		var path: String = app.saves.slot_path(1, "quick")
		var before := FileAccess.get_sha256(path)
		assert_eq(app.load_game("quick").code, &"invalid_humans", fault)
		assert_same(app.active_session, s)
		assert_eq(FileAccess.get_sha256(path), before)
	await get_tree().process_frame


func test_restore_binds_human_tree_avoidance_to_restored_world_instances() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var actor: HumanScavenger = s._wildlife.humans.actors[0]
	var tree := actor.trees[0]
	tree.depleted = true
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if loaded.ok:
		s = app.active_session
		var restored := s.world_state.entities.get_entity(tree.instance_id)
		assert_true(restored.depleted)
		var linked: WorldEntityState
		for entry: WorldEntityState in s._wildlife.humans.actors[0].trees:
			if entry.instance_id == restored.instance_id:
				linked = entry
		assert_same(linked, restored, "不能避让旧工厂对象中的假树")
	await get_tree().process_frame

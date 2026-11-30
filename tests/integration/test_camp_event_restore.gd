extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start(populate := true) -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	if populate:
		app.active_session._wildlife.advance()
	return app


func _dog_row(data: Dictionary) -> Dictionary:
	for row: Dictionary in data.wildlife.fauna.bodies:
		if row.spawn == "dog_forest_01_s01":
			return row
	return {}


func _old_orders(data: Dictionary) -> void:
	data.erase("camp_events")
	for row: Dictionary in data.humans.bodies:
		row.actor.erase("camp_order")
	for row: Dictionary in data.wildlife.fauna.bodies:
		if row.spawn.begins_with("dog_"):
			row.actor.erase("camp_order")


func test_capture_current_has_idle_kernel_at_real_world_time_and_orders() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var data := SessionRestorer.capture(s)
	assert_eq(SaveRepository.CONTENT_VERSION, 37)
	assert_true(data.has("camp_events"), "正式保存必须包含营地事件")
	if data.has("camp_events"):
		assert_eq(
			data.camp_events,
			{"phase": "idle", "now": data.minutes, "cooldown_until": 0.0, "event": {}}
		)
	assert_eq(data.humans.bodies.size(), 7)
	assert_eq(data.humans.bodies[0].actor.camp_order, {})
	assert_eq(_dog_row(data).actor.camp_order, {})


func test_34_missing_or_bad_kernel_rejects_candidate_without_replacing_live_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for fault: String in ["missing", "time", "phase", "cooldown"]:
		var data := SessionRestorer.capture(s)
		data["camp_events"] = s._wildlife.camp_events.to_snapshot()
		match fault:
			"missing":
				data.erase("camp_events")
			"time":
				data.camp_events.now += 0.25
			"phase":
				data.camp_events.phase = "imagined"
			"cooldown":
				data.camp_events.cooldown_until = data.minutes + 5000.0
		assert_true(app.saves.write_slot(1, "quick", data).ok)
		var path: String = app.saves.slot_path(1, "quick")
		var checksum := FileAccess.get_sha256(path)
		var loaded: OperationResult = app.load_game("quick")
		assert_false(loaded.ok, fault)
		assert_eq(loaded.code, &"invalid_camp_events", fault)
		assert_same(app.active_session, s, fault)
		assert_eq(FileAccess.get_sha256(path), checksum, fault)
	await get_tree().process_frame


func test_33_defaults_do_not_mutate_input_or_erase_scent_mining_and_corpse_contents() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var human := s._wildlife.humans.actors[0]
	var corpse := human.entity.instance_id
	human.receive_hit(1000.0, human.position)
	s.player.position = human.position
	assert_true(s.inspect_target(corpse).ok)
	s.advance_simulation(3.1)
	assert_true(s.transfer_item(&"pack", &"start_canteen", 1).ok)
	s.close_inventory()
	var pick := F.stack(&"camp_restore_pick", &"pickaxe")
	pick.durability = 100.0
	assert_true(s.supplies.inventory.add(&"pack", pick).ok)
	var vein := s.world_state.entities.get_entity(&"ridge_ore_05")
	s.player.position = vein.position
	assert_true(s.inspect_target(vein.instance_id).ok)
	s.advance_simulation(1.5)
	s.survival_state.scent_minutes = 123.25
	var data := SessionRestorer.capture(s)
	_old_orders(data)
	var original := data.duplicate(true)
	var contents := s.supplies.inventory.get_inventory(corpse).to_snapshot()
	var action := s.supplies.locks.get_action(s.supplies.active.action_id).to_snapshot()
	var candidate: GameSession = _start(false).active_session
	var result := SessionRestorer.restore(candidate, data, 33)
	assert_true(result.ok, String(result.code))
	assert_eq(data, original, "历史补字段只能修改副本")
	if result.ok:
		assert_eq(
			candidate._wildlife.camp_events.to_snapshot(),
			{"phase": "idle", "now": data.minutes, "cooldown_until": 0.0, "event": {}}
		)
		assert_eq(candidate.survival_state.scent_minutes, 123.25)
		for key: String in action:
			assert_eq(candidate.supplies.active.to_snapshot()[key], action[key], key)
		assert_eq(candidate.supplies.active.parameters, {"product": "sulfur_ore", "quantity": 3})
		assert_eq(candidate.supplies.inventory.available_quantity(&"pack", &"camp_restore_pick"), 0)
		assert_eq(candidate.supplies.inventory.get_inventory(corpse).to_snapshot(), contents)
		assert_eq(candidate._wildlife.humans.actors[0].camp_order, {})
		assert_eq(candidate._wildlife.fauna.dogs[0].camp_order, {})
	await wait_process_frames(2)


func _fire(s: GameSession) -> BuildingState:
	var human := s._wildlife.humans.actors[0]
	var site := s.grid.world_to_cell(human.home) + Vector2i(-5, 0)
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_firepit")
	var area := PlacementRules.footprint(definition, site, 0)
	s.player.position = s.grid.cell_to_world(site + Vector2i.DOWN * 2)
	var legal := s.buildings.evaluate(&"b_firepit", site, 0, s.player.position)
	assert_true(legal.ok, String(legal.code))
	# Explicit geometry fixture: real evaluated install, without claiming build costs or elapsed time.
	var b := BuildingState.new()
	b.instance_id = &"facility_camp_restore_fire"
	b.definition_id = definition.definition_id
	b.origin = site
	b.health = definition.max_health
	b.fuel_minutes = 600.0
	b.lit = true
	var entity := WorldEntityState.new()
	entity.instance_id = b.instance_id
	entity.kind = &"facility"
	entity.display_name = "篝火"
	entity.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, definition))
	assert_true(s.world_state.entities.register(entity).ok)
	s.buildings.install(b, area)
	return b


func _active_scout(s: GameSession, b: BuildingState) -> HumanScavenger:
	var human := s._wildlife.humans.actors[0]
	var events := s._wildlife.camp_events
	var goal := s.grid.cell_to_world(b.origin)
	# Explicit observed-event fixture. Observation itself is tested by test_camp_event_world.
	assert_true(
		(
			events
			. offer(
				&"scout",
				b.instance_id,
				goal,
				[human.entity.instance_id],
				s.world_clock.game_minutes
			)
			. ok
		)
	)
	s.world_clock.game_minutes += CampEvents.WARNING
	assert_true(events.advance_to(s.world_clock.game_minutes, true).ok)
	assert_eq(events.phase, &"active")
	assert_eq(human.camp_order.phase, "approach")
	events.advance_live()
	return human


func test_active_approach_order_roundtrip_keeps_world_and_has_no_restored_authority() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var b := _fire(s)
	var human := _active_scout(s, b)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	var home := human.home
	human.advance(0.6, s.player.position, false, false, false)
	assert_gt(human.position.distance_to(home), 1.0, "沿真实导航出发")
	var actor := human.to_snapshot()
	var at := human.position
	var kernel := s._wildlife.camp_events.to_snapshot()
	var pack := s.supplies.inventory.get_inventory(&"pack").to_snapshot()
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if loaded.ok:
		s = app.active_session
		s.set_process(false)
		human = s._wildlife.humans.actors[0]
		assert_eq(human.to_snapshot(), actor)
		assert_eq(human.position, at)
		assert_eq(human.home, home)
		assert_eq(s._wildlife.camp_events.to_snapshot(), kernel)
		assert_false(s._wildlife.camp_events.can_damage(), "读档不恢复现场授权")
		assert_eq(s.supplies.inventory.get_inventory(&"pack").to_snapshot(), pack)
		var before: float = s.buildings.facilities[b.instance_id].health
		s._wildlife.humans._damage_structure(human, b.instance_id, 14.0)
		assert_eq(s.buildings.facilities[b.instance_id].health, before, "首个真实世界步之前零设施伤")
	await get_tree().process_frame


func test_destroyed_and_dismantled_goal_keeps_idle_event_and_real_return_order_readable() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var b := _fire(s)
	var human := _active_scout(s, b)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	human.advance(0.6, s.player.position, false, false, false)
	assert_true(s.buildings.damage(b.instance_id, b.health).ok)
	assert_eq(s._wildlife.camp_events.phase, &"idle")
	assert_eq(human.camp_order.phase, "return")
	assert_true(app.save_game("quick").ok)
	var ruined: OperationResult = app.load_game("quick")
	assert_true(ruined.ok, String(ruined.code))
	if not ruined.ok:
		return
	s = app.active_session
	s.set_process(false)
	human = s._wildlife.humans.actors[0]
	assert_eq(human.camp_order.phase, "return")
	s.player.position = s.world_state.entities.get_entity(b.instance_id).position
	var ruined_facility: BuildingState = s.buildings.facilities[b.instance_id]
	assert_true(s.buildings.contents.recover(ruined_facility, &"firewood", &"", &"", 10).ok)
	assert_true(s.buildings.start_dismantle(b.instance_id, s.player.position).ok)
	var action: PersonalActionState
	for pending: PersonalActionState in s.supplies.locks._actions.values():
		if pending.action_type == &"dismantle" and not pending.settled:
			action = pending
	assert_not_null(action)
	if action == null:
		return
	action.advance(0.0, 10.0)
	assert_true(s.buildings.finish_dismantle(action, s.player.position).ok)
	assert_false(s.buildings.facilities.has(b.instance_id))
	assert_null(s.world_state.entities.get_entity(b.instance_id))
	var order := human.to_snapshot()
	var at := human.position
	assert_true(app.save_game("quick").ok)
	var removed: OperationResult = app.load_game("quick")
	assert_true(removed.ok, String(removed.code))
	if removed.ok:
		s = app.active_session
		s.set_process(false)
		human = s._wildlife.humans.actors[0]
		assert_eq(human.to_snapshot(), order)
		assert_eq(human.position, at)
		assert_eq(s._wildlife.camp_events.phase, &"idle")
		assert_false(s.buildings.facilities.has(b.instance_id))
	await get_tree().process_frame


func test_dog_carcass_investigation_and_return_preserve_empty_facility_and_inventory() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var dog := s._wildlife.fauna.dogs[0]
	var boar := s.combat.boars[0]
	# Explicit nearby hunted-carcass fixture; no built camp or corpse stock is fabricated.
	boar.position = dog.home + Vector2(64, 0)
	boar.entity.position = boar.position
	boar.receive_hit(1000.0, boar.position)
	var contents := s.supplies.inventory.get_inventory(boar.entity.instance_id).to_snapshot()
	var events := s._wildlife.camp_events
	assert_true(
		(
			events
			. offer(
				&"pack",
				boar.entity.instance_id,
				boar.position,
				[dog.entity.instance_id],
				s.world_clock.game_minutes
			)
			. ok
		)
	)
	s.world_clock.game_minutes += CampEvents.WARNING
	assert_true(events.advance_to(s.world_clock.game_minutes, true).ok)
	var old_player := s.player.position
	s.player.position = boar.position + Vector2.DOWN * 64.0
	events.advance_live()
	s.player.position = old_player
	dog.advance(0.4, s.player.position, false, false)
	assert_eq(dog.camp_order.facility_id, "")
	assert_gt(dog.position.distance_to(dog.home), 1.0)
	assert_true(app.save_game("quick").ok)
	var approach: OperationResult = app.load_game("quick")
	assert_true(approach.ok, String(approach.code))
	if not approach.ok:
		return
	s = app.active_session
	s.set_process(false)
	dog = s._wildlife.fauna.dogs[0]
	assert_eq(dog.camp_order.phase, "approach")
	assert_eq(dog.camp_order.facility_id, "")
	assert_eq(s.supplies.inventory.get_inventory(boar.entity.instance_id).to_snapshot(), contents)
	s._wildlife.camp_events.finish(&"test_withdrawal")
	assert_eq(dog.camp_order.phase, "return")
	var actor := dog.to_snapshot()
	var at := dog.position
	assert_true(app.save_game("quick").ok)
	var returning: OperationResult = app.load_game("quick")
	assert_true(returning.ok, String(returning.code))
	if returning.ok:
		s = app.active_session
		s.set_process(false)
		dog = s._wildlife.fauna.dogs[0]
		assert_eq(dog.to_snapshot(), actor)
		assert_eq(dog.position, at)
		assert_eq(s._wildlife.camp_events.phase, &"idle")
		assert_eq(
			s.supplies.inventory.get_inventory(boar.entity.instance_id).to_snapshot(), contents
		)
	await get_tree().process_frame


func test_34_missing_orders_or_unmatched_approach_reject_without_replacing_session() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for fault: String in ["human_missing", "dog_missing", "human_unmatched", "dog_unmatched"]:
		var data := SessionRestorer.capture(s)
		var row: Dictionary = (
			data.humans.bodies[0] if fault.begins_with("human") else _dog_row(data)
		)
		if fault.ends_with("missing"):
			row.actor.erase("camp_order")
		else:
			var actor: Node2D = (
				s._wildlife.humans.actors[0]
				if fault.begins_with("human")
				else s._wildlife.fauna.dogs[0]
			)
			row.actor.camp_order = {
				"phase": "approach",
				"goal": SnapshotCodec.encode_position(actor.home),
				"facility_id": "facility_no_event"
			}
		assert_true(app.saves.write_slot(1, "quick", data).ok)
		var path: String = app.saves.slot_path(1, "quick")
		var checksum := FileAccess.get_sha256(path)
		var loaded: OperationResult = app.load_game("quick")
		assert_false(loaded.ok, fault)
		assert_same(app.active_session, s, fault)
		assert_eq(FileAccess.get_sha256(path), checksum, fault)
		if fault.ends_with("unmatched"):
			assert_eq(loaded.code, &"invalid_camp_references", "必须由世界引用验证拒绝")
	await get_tree().process_frame


func test_22_without_fauna_uses_legacy_boar_before_future_dog_orders() -> void:
	var app := _start(false)
	var s: GameSession = app.active_session
	var data := SessionRestorer.capture(s)
	# Synthetic v22 branch only: this is not claimed as a real historical player save.
	data.erase("camp_events")
	data.erase("humans")
	data.wildlife.erase("fauna")
	data.survival.erase("scent_minutes")
	var original := data.duplicate(true)
	var candidate: GameSession = _start(false).active_session
	var loaded := SessionRestorer.restore(candidate, data, 22)
	assert_true(loaded.ok, String(loaded.code))
	assert_eq(data, original)
	if loaded.ok:
		assert_eq(candidate._wildlife.camp_events.phase, &"idle")
		assert_eq(candidate._wildlife.camp_events.to_snapshot().now, data.minutes)
		assert_eq(candidate._wildlife.fauna.dogs.size(), 0)
		assert_eq(candidate._wildlife.humans.actors.size(), 0)
		assert_eq(candidate.combat.boars[0].entity.instance_id, &"forest_boar_01")
		assert_eq(candidate.combat.boars[0].health, s.combat.boars[0].health)
		assert_eq(
			candidate.supplies.inventory.get_inventory(&"pack").to_snapshot(),
			s.supplies.inventory.get_inventory(&"pack").to_snapshot()
		)
	await wait_process_frames(2)

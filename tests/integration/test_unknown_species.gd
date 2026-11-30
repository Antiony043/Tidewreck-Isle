extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> GameSession:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s._wildlife.advance()
	return s


func _family(s: GameSession) -> bool:
	assert_not_null(s.combat.get("callers"), "鸣囊者必须是实际世界演员")
	assert_not_null(s.combat.get("wardens"), "一次巢卫必须是实际世界演员")
	return s.combat.get("callers") != null and s.combat.get("wardens") != null


func test_both_caves_have_callers_and_one_optional_warden_with_real_sources() -> void:
	var s := _start()
	if not _family(s):
		return
	var callers: Array = s.combat.get("callers")
	var wardens: Array = s.combat.get("wardens")
	assert_eq(callers.size(), 2, "地表中继鸣囊者白天不首次生成")
	assert_eq(wardens.size(), 1)
	assert_eq(wardens[0].entity.instance_id, &"wild_warden_resonance_01_1")
	assert_eq(wardens[0].health, 240.0)
	assert_eq(s.grid.world_to_cell(wardens[0].position), Vector2i(42, 29))
	var sources: Dictionary = s._wildlife.to_snapshot().spawns
	assert_eq(sources.size(), 9)
	assert_eq(sources.caller_relay_night_01.generation, 0)
	assert_has(s._wildlife.references(), wardens[0].entity)
	s._wildlife.advance()
	assert_eq(wardens.size(), 1)
	assert_eq(callers.size(), 2)


func test_relay_caller_first_appears_at_night_and_dawn_keeps_identity_and_health() -> void:
	var s := _start()
	if not _family(s):
		return
	s.world_clock.game_minutes = 1200.0
	s._wildlife.advance()
	var callers: Array = s.combat.get("callers")
	assert_eq(callers.size(), 3)
	if callers.size() != 3:
		return
	var relay: Variant = callers[2]
	assert_eq(relay.entity.instance_id, &"wild_caller_relay_night_01_1")
	relay.receive_hit(7.0, relay.position)
	s.world_clock.game_minutes = 1830.0
	s._wildlife.advance()
	assert_eq(callers.size(), 3)
	assert_eq(relay.health, 53.0)
	assert_eq(relay.entity.instance_id, &"wild_caller_relay_night_01_1")
	assert_true(relay.visible)


func test_warden_death_never_respawns_and_record_requires_actual_corpse_search() -> void:
	var s := _start()
	if not _family(s):
		return
	var wardens: Array = s.combat.get("wardens")
	var warden: Variant = wardens[0]
	var id: StringName = warden.entity.instance_id
	warden.receive_hit(1000.0, warden.position)
	var bag := s.supplies.inventory.get_inventory(id)
	assert_eq(bag.stacks.size(), 2)
	assert_eq(bag.stacks[0].definition_id, &"electronics")
	assert_eq(bag.stacks[0].quantity, 4)
	assert_eq(bag.stacks[1].definition_id, &"copper_wire")
	assert_eq(bag.stacks[1].quantity, 4)
	assert_does_not_have(s.expedition.read_notes, &"note_z06_b")
	s.player.position = warden.position
	assert_true(s.inspect_target(id).ok)
	s.advance_simulation(3.1)
	assert_true(s._inventory_panel.visible)
	assert_has(s.expedition.read_notes, &"note_z06_b")
	assert_does_not_have(s.expedition.read_notes, &"note_z07_b", "巢卫不代替封存终端")
	assert_not_null(s.world_state.entities.get_entity(&"archive_z06_b"), "原始记录来源保留")
	s.close_inventory()
	var contents := s.supplies.inventory.get_inventory(id).to_snapshot()
	s.world_clock.game_minutes += 5765.0
	s._wildlife.advance()
	assert_eq(wardens.size(), 1)
	assert_eq(warden.health, 0.0)
	assert_eq(s._wildlife.to_snapshot().spawns.warden_resonance_01.generation, 1)
	assert_eq(s._wildlife.to_snapshot().spawns.warden_resonance_01.due, 0.0)
	assert_eq(s.supplies.inventory.get_inventory(id).to_snapshot(), contents)


func test_real_called_cooldown_and_warden_windup_roundtrip_without_replaying_call() -> void:
	var s := _start()
	if not _family(s):
		return
	var caller: Variant = s.combat.get("callers")[0]
	var warden: Variant = s.combat.get("wardens")[0]
	s.player.position = caller.position + Vector2(0, 5.0 * 16.0)
	s.combat.advance(2.0, true, &"")
	assert_gt(caller.call_cooldown, 7.0)
	s.player.position = warden.position + Vector2(0, 16)
	s.combat.advance(0.55, true, &"")
	assert_eq(warden.phase, &"warning")
	var caller_before: Dictionary = caller.to_snapshot()
	var warden_before: Dictionary = warden.to_snapshot()
	var app: Node = s.get_parent()
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	s = app.active_session
	s.set_process(false)
	await wait_process_frames(2)
	assert_eq(s.combat.get("callers")[0].to_snapshot(), caller_before)
	assert_eq(s.combat.get("wardens")[0].to_snapshot(), warden_before)
	assert_eq(s._wildlife.to_snapshot().spawns.warden_resonance_01.generation, 1)
	assert_eq(s.combat.get("wardens").size(), 1)
	s.combat.advance(1.3, true, &"")
	assert_lt(s.combat.get("callers")[0].call_cooldown, caller_before.call_cooldown)
	assert_eq(s.combat.get("wardens")[0].phase, &"recover")
	assert_eq(s.survival_state.health, 72.0)


func test_current_bad_warden_generation_and_missing_source_reject_without_session_swap() -> void:
	var s := _start()
	if not _family(s):
		return
	var app: Node = s.get_parent()
	var original := SessionRestorer.capture(s)
	for bad: String in ["generation", "missing_source"]:
		var data := original.duplicate(true)
		if bad == "generation":
			data.wildlife.spawns.warden_resonance_01.generation = 2
		else:
			data.wildlife.spawns.erase("caller_tidal_01")
		assert_true(app.saves.write_slot(1, "quick", data).ok)
		var path: String = app.saves.slot_path(1, "quick")
		var before := FileAccess.get_sha256(path)
		assert_false(app.load_game("quick").ok)
		assert_same(app.active_session, s)
		assert_eq(FileAccess.get_sha256(path), before)


func test_call_uses_exact_24m_existing_unknowns_and_never_adds_reinforcements() -> void:
	var s := _start()
	if not _family(s):
		return
	var caller: Variant = s.combat.get("callers")[0]
	var listener := s._wildlife.listeners[0]
	var count := s._wildlife.references().size()
	listener.phase = &"rest"
	listener.position = caller.position + Vector2(25.0 * 16.0, 0)
	caller.called.emit(caller, caller.position, 24.0)
	assert_eq(listener.phase, &"rest", "听行者内部双倍听觉不能扩大鸣叫范围")
	listener.position = caller.position + Vector2(23.0 * 16.0, 0)
	caller.called.emit(caller, caller.position, 24.0)
	assert_eq(listener.phase, &"search")
	assert_eq(listener.last_known, caller.position)
	assert_eq(listener.remaining, 12.0)
	assert_eq(s._wildlife.references().size(), count)
	s.world_clock.game_minutes = 1200.0
	s._wildlife.advance()
	var relay: Variant = s.combat.get("callers")[2]
	var before := s._wildlife.to_snapshot()
	relay.called.emit(relay, relay.position, 24.0)
	assert_eq(s._wildlife.to_snapshot(), before, "中继站24米内没有未知生物时零响应、零增援")


func _weapon(s: GameSession) -> StringName:
	var knife := F.stack(&"unknown_species_knife", &"salvage_knife")
	knife.durability = s.definitions.get_definition(&"salvage_knife").max_durability
	assert_true(s.supplies.inventory.add(&"pack", knife).ok)
	return knife.instance_id


func test_actual_caller_melee_is_guardable_but_warden_heavy_bypasses_guard() -> void:
	for heavy: bool in [false, true]:
		var s := _start()
		if not _family(s):
			return
		var enemy: Variant = s.combat.get("wardens")[0] if heavy else s.combat.get("callers")[0]
		s.player.position = enemy.position + Vector2(0, 16)
		var weapon := _weapon(s)
		s.combat.set_guard(true, enemy.position, weapon)
		assert_true(s.combat.guarding)
		s.combat.advance(2.0 if heavy else 1.0, true, weapon)
		assert_almost_eq(s.survival_state.health, 72.0 if heavy else 95.6, 0.0001)
		assert_almost_eq(s.survival_state.stamina, 100.0 if heavy else 92.0, 0.0001)
		assert_eq(enemy.phase, &"recover")
		var health := s.survival_state.health
		s.combat.receive_unknown_hit(enemy, s.player.position, 28.0)
		assert_eq(s.survival_state.health, health, "新旧未知攻击仍共用0.25秒命中宽限")


func test_caller_four_day_renewal_preserves_original_corpse_and_deposited_canteen() -> void:
	var s := _start()
	if not _family(s):
		return
	var caller: Variant = s.combat.get("callers")[0]
	var id: StringName = caller.entity.instance_id
	caller.receive_hit(1000.0, caller.position)
	s.player.position = caller.position
	assert_true(s.inspect_target(id).ok)
	s.advance_simulation(3.1)
	assert_true(s._inventory_panel.visible)
	assert_true(s.transfer_item(&"pack", &"start_canteen", 1).ok)
	s.close_inventory()
	var contents := s.supplies.inventory.get_inventory(id).to_snapshot()
	var due: float = s._wildlife.to_snapshot().spawns.caller_resonance_01.due
	s.world_clock.game_minutes = due + 1.0
	s._wildlife.advance()
	assert_eq(s.combat.get("callers").size(), 2, "玩家站在出生点时补充延后")
	s.player.position = s.grid.cell_to_world(s.island_layout.spawn_cell)
	s.world_clock.game_minutes += 5.0
	s._wildlife.advance()
	assert_eq(s.combat.get("callers").size(), 3)
	assert_eq(s.combat.get("callers")[2].entity.instance_id, &"wild_caller_resonance_01_2")
	assert_eq(caller.health, 0.0)
	assert_eq(s.supplies.inventory.get_inventory(id).to_snapshot(), contents)

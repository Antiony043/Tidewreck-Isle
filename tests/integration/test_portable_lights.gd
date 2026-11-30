extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _lights(s: GameSession) -> Variant:
	var lights: Variant = s.supplies.get("lights")
	assert_not_null(lights, "便携照明需要实际燃料、携带和保存规则")
	return lights


func _carry(s: GameSession, id: StringName, definition: StringName) -> void:
	assert_true(s.supplies.inventory.add(&"pack", F.stack(id, definition)).ok)
	assert_true(s.supplies.equipment.toggle(id).ok)
	s.supplies.get("lights").equipment_changed()


func test_torch_burns_only_while_lit_and_offhand_blocks_bow_until_put_away() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var lights: Variant = _lights(s)
	if lights == null:
		return
	_carry(s, &"test_torch", &"torch")
	assert_eq(lights.fuel(&"test_torch"), 120.0)
	assert_true(lights.toggle().ok)
	lights.advance(25.0, false)
	assert_eq(lights.fuel(&"test_torch"), 95.0)
	assert_true(lights.toggle().ok)
	lights.advance(100.0, false)
	assert_eq(lights.fuel(&"test_torch"), 95.0)
	var bow := F.stack(&"test_bow", &"bow")
	bow.durability = 100.0
	assert_true(s.supplies.inventory.add(&"pack", bow).ok)
	assert_eq(
		s.combat.ranged.press(bow.instance_id, s.player.position + Vector2.LEFT * 100).code,
		&"offhand_occupied"
	)
	assert_eq(
		s.supplies.inventory.transfer(&"pack", &"ranger_cache", &"test_torch", 1).code,
		&"equipped_item"
	)
	assert_true(s.supplies.equipment.toggle(&"test_torch").ok)
	lights.equipment_changed()
	assert_true(s.combat.ranged.press(bow.instance_id, s.player.position + Vector2.LEFT * 100).ok)


func test_lantern_refuels_once_preserves_remainder_and_allows_bow() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var lights: Variant = _lights(s)
	if lights == null:
		return
	_carry(s, &"test_lantern", &"lantern")
	assert_eq(lights.toggle().code, &"needs_charcoal")
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"test_coal", &"charcoal", 2)).ok)
	assert_true(lights.toggle().ok)
	assert_eq(lights.fuel(&"test_lantern"), 360.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_coal").quantity, 1)
	lights.advance(60.0, false)
	assert_true(lights.toggle().ok)
	assert_true(lights.toggle().ok)
	assert_eq(lights.fuel(&"test_lantern"), 300.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_coal").quantity, 1)
	var bow := F.stack(&"test_bow", &"bow")
	bow.durability = 100.0
	assert_true(s.supplies.inventory.add(&"pack", bow).ok)
	assert_true(s.combat.ranged.press(bow.instance_id, s.player.position + Vector2.LEFT * 100).ok)
	lights.advance(300.0, false)
	assert_false(lights.lit)
	assert_eq(lights.fuel(&"test_lantern"), 0.0)
	assert_true(lights.toggle().ok)
	assert_null(s.supplies.inventory.get_item(&"pack", &"test_coal"))


func test_storm_extinguishes_without_discarding_remaining_fuel_and_restore_is_exact() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var lights: Variant = _lights(s)
	if lights == null:
		return
	_carry(s, &"test_torch", &"torch")
	assert_true(lights.toggle().ok)
	lights.advance(12.0, false)
	lights.advance(0.0, true)
	assert_false(lights.lit)
	assert_eq(lights.fuel(&"test_torch"), 108.0)
	assert_eq(lights.toggle(true).code, &"exposed_storm")
	assert_true(lights.toggle(false).ok)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	lights = _lights(s)
	assert_true(lights.lit)
	assert_eq(lights.fuel(&"test_torch"), 108.0)
	assert_true(s.supplies.equipment.is_equipped(&"test_torch"))
	await wait_process_frames(2)


func test_stored_light_keeps_fuel_and_missing_fuel_record_cannot_refill_it() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var lights: Variant = _lights(s)
	_carry(s, &"test_torch", &"torch")
	assert_true(lights.toggle().ok)
	lights.advance(30.0, false)
	assert_true(s.supplies.equipment.toggle(&"test_torch").ok)
	lights.equipment_changed()
	assert_true(s.supplies.inventory.transfer(&"pack", &"ranger_cache", &"test_torch", 1).ok)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	lights = _lights(s)
	assert_eq(lights.fuel(&"test_torch"), 90.0)
	assert_false(lights.lit)
	var snapshot := SessionRestorer.capture(s)
	snapshot.portable_lights.fuel.erase("test_torch")
	assert_true(app.saves.write_slot(1, "manual_2", snapshot).ok)
	assert_eq(app.load_game("manual_2").code, &"invalid_portable_lights")
	assert_same(app.active_session, s)
	assert_eq(lights.fuel(&"test_torch"), 90.0)
	await wait_process_frames(2)


func test_f_key_updates_real_light_cache_and_pause_does_not_burn_fuel() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var lights: Variant = _lights(s)
	_carry(s, &"test_torch", &"torch")
	var key := InputEventAction.new()
	key.action = &"toggle_light"
	key.pressed = true
	assert_true(s.held_items.slot_key(key))
	assert_true(lights.lit)
	assert_eq(s.combat.lights.get(&"carried_light"), s.player.position)
	var renderer: Node = s.held_items.get("_lighting")
	assert_true(renderer.get("glow").enabled)
	assert_eq(renderer.get("glow").texture_scale, 4.0)
	s.set_paused(true)
	s.advance_simulation(100.0)
	assert_eq(lights.fuel(&"test_torch"), 120.0)
	s.set_paused(false)
	s.advance_simulation(1.5)
	assert_almost_eq(lights.fuel(&"test_torch"), 119.0, 0.000001)
	assert_true(s.held_items.slot_key(key))
	assert_false(lights.lit)
	assert_false(s.combat.lights.has(&"carried_light"))
	assert_false(renderer.get("glow").enabled)
	assert_true(s.held_items.slot_key(key))
	renderer.call("advance", 120.0)
	assert_false(lights.lit)
	assert_true(s._message.text.contains("燃料已用尽"))


func test_two_torch_output_preflight_is_atomic_with_only_one_free_slot() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"test_wood", &"wood", 2)).ok)
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"test_resin", &"resin", 2)).ok)
	for index: int in 24 - s.supplies.inventory.get_inventory(&"pack").stacks.size():
		assert_true(
			(
				s
				. supplies
				. inventory
				. add(&"pack", F.stack(StringName("filler_%d" % index), &"whistle"))
				. ok
			)
		)
	var before := s.supplies.locks.to_snapshot()
	s.open_crafting()
	assert_eq(s.start_crafting(&"r_torch").code, &"no_capacity")
	assert_eq(s.supplies.locks.to_snapshot(), before)


func test_workbench_lantern_preserves_the_first_charcoal_as_its_initial_fuel() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	for spec: Array in [
		[&"wood", 10],
		[&"stone", 4],
		[&"rope", 2],
		[&"scrap", 4],
		[&"copper_wire", 1],
		[&"charcoal", 2]
	]:
		assert_true(
			(
				s
				. supplies
				. inventory
				. add(&"pack", F.stack(StringName("test_" + String(spec[0])), spec[0], spec[1]))
				. ok
			)
		)
	var cell := Vector2i(250, 413)
	s.player.position = s.grid.cell_to_world(cell + Vector2i.DOWN)
	assert_true(s.start_building(&"b_workbench", cell, 0).ok)
	s.advance_simulation(31.0)
	var bench: StringName = s.buildings.facilities.keys()[0]
	assert_true(
		s.supplies.start_craft(&"r_lantern", &"", s.player.position, &"", &"", &"", bench).ok
	)
	s.advance_simulation(10.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(13.0)
	var lamp: ItemStack
	for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if item.definition_id == &"lantern":
			lamp = item
	assert_not_null(lamp)
	if lamp == null:
		return
	assert_eq(s.supplies.lights.fuel(lamp.instance_id), 360.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"charcoal"), 1)
	assert_true(s.supplies.equipment.toggle(lamp.instance_id).ok)
	s.supplies.lights.equipment_changed()
	assert_true(s.supplies.lights.toggle().ok)
	assert_eq(s.supplies.lights.fuel(lamp.instance_id), 360.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"charcoal", 0), 1)
	s.supplies.lights.advance(360.0, false)
	assert_true(s.supplies.lights.toggle().ok)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"charcoal", 0), 0)
	await wait_process_frames(2)


func test_open_air_storm_context_extinguishes_the_real_carried_light() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	_carry(s, &"storm_torch", &"torch")
	assert_true(s.supplies.lights.toggle().ok)
	var storm_minute := -1.0
	for day: int in 8:
		var plan := s.weather.day_plan(day)
		for slot: int in plan.size():
			if plan[slot] == &"storm":
				storm_minute = day * 1440.0 + slot * 240.0 + 11.0
				break
		if storm_minute >= 0.0:
			break
	assert_gte(storm_minute, 0.0)
	s.world_clock.game_minutes = storm_minute
	assert_eq(s.buildings.shelter_at(s.player.position, true), &"", "无遮挡沿用建筑服务的空标识")
	var controls: Node = s.held_items.get("_lighting")
	assert_true(controls.call("exposed_storm"))
	controls.call("advance", 0.0)
	assert_false(s.supplies.lights.lit)
	assert_eq(s.supplies.lights.fuel(&"storm_torch"), 120.0)


func test_two_torches_are_independent_and_crafting_keeps_stable_ids_across_restore() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var lights: Variant = _lights(s)
	if lights == null:
		return
	for spec: Array in [[&"wood", 2], [&"resin", 1]]:
		assert_true(
			(
				s
				. supplies
				. inventory
				. add(&"pack", F.stack(StringName("test_" + String(spec[0])), spec[0], spec[1]))
				. ok
			)
		)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_torch").ok)
	var action_id: StringName = s.supplies.active.action_id
	s.advance_simulation(3.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	var notes: Array[String] = []
	s.supplies.feedback.connect(func(message: String) -> void: notes.append(message))
	s.advance_simulation(5.0)
	assert_eq(notes.count("完成制作：火炬 × 2"), 1, "普通制作仍须清楚报告完整产量")
	var torches: Array[ItemStack] = []
	for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if item.definition_id == &"torch":
			torches.append(item)
	assert_eq(torches.size(), 2)
	if torches.size() != 2:
		return
	assert_eq(torches[0].instance_id, StringName("crafted_" + String(action_id)))
	assert_ne(torches[0].instance_id, torches[1].instance_id)
	assert_true(s.supplies.equipment.toggle(torches[0].instance_id).ok)
	lights = _lights(s)
	lights.equipment_changed()
	assert_true(lights.toggle().ok)
	lights.advance(30.0, false)
	assert_eq(lights.fuel(torches[0].instance_id), 90.0)
	assert_eq(lights.fuel(torches[1].instance_id), 120.0)
	await wait_process_frames(2)

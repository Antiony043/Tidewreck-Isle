extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, id: StringName, count: int, durability := 0.0) -> void:
	var item := F.stack(StringName("test_" + String(id)), id, count)
	item.durability = durability
	assert_true(s.supplies.inventory.add(&"pack", item).ok)


func test_spear_knife_condition_mid_craft_restore_and_move_cancel_preserve_materials() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_not_null(s.definitions.get_definition(&"r_spear"), "需要真实手工木矛配方")
	if s.definitions.get_definition(&"r_spear") == null:
		return
	_stock(s, &"wood", 3)
	_stock(s, &"fiber", 2)
	s.open_crafting()
	assert_eq(s.start_crafting(&"r_spear").code, &"needs_knife")
	_stock(s, &"salvage_knife", 1, 35.0)
	s.close_crafting()
	s.open_crafting()
	assert_true(s.start_crafting(&"r_spear").ok)
	s.advance_simulation(2.0)
	s.player.position.x += 1.0
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"wood"), 3)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_salvage_knife").durability, 35.0)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_spear").ok)
	var action_id := s.supplies.active.action_id
	s.advance_simulation(3.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(6.1)
	var item := s.supplies.inventory.get_item(&"pack", StringName("crafted_" + String(action_id)))
	assert_not_null(item)
	if item != null:
		assert_eq(item.definition_id, &"spear")
		assert_eq(item.durability, 60.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"fiber", 0), 0)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_salvage_knife").durability, 35.0)
	await wait_process_frames(2)


func test_iron_axe_and_machete_require_workbench_and_pay_exact_design_costs() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_not_null(s.definitions.get_definition(&"r_metal_axe"), "需要实际铁斧和砍刀制作")
	if s.definitions.get_definition(&"r_metal_axe") == null:
		return
	for spec: Array in [[&"wood", 12], [&"stone", 4], [&"rope", 3], [&"scrap", 14]]:
		_stock(s, spec[0], spec[1])
	var cell := Vector2i(250, 413)
	s.player.position = s.grid.cell_to_world(cell + Vector2i.DOWN)
	assert_true(s.start_building(&"b_workbench", cell, 0).ok)
	s.advance_simulation(31.0)
	var bench: StringName = s.buildings.facilities.keys()[0]
	assert_eq(
		s.supplies.start_craft(&"r_metal_axe", &"", s.player.position).code, &"requires_bench"
	)
	assert_true(
		s.supplies.start_craft(&"r_metal_axe", &"", s.player.position, &"", &"", &"", bench).ok
	)
	s.advance_simulation(23.0)
	assert_true(
		s.supplies.start_craft(&"r_machete", &"", s.player.position, &"", &"", &"", bench).ok
	)
	s.advance_simulation(30.1)
	var counts := s.supplies.crafting.ingredient_counts(&"")
	for id: StringName in [&"wood", &"stone", &"rope", &"scrap", &"cloth"]:
		assert_eq(counts.get(id, 0), 0)
	assert_eq(counts.get(&"metal_axe", 0), 1)
	assert_eq(counts.get(&"machete", 0), 1)


func test_broken_new_weapons_use_existing_repair_and_duplicate_completion_is_noop() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_not_null(s.definitions.get_definition(&"machete"))
	if s.definitions.get_definition(&"machete") == null:
		return
	_stock(s, &"machete", 1)
	_stock(s, &"scrap", 1)
	_stock(s, &"fiber", 2)
	var started := s.supplies.crafting.start(
		&"r_repair_light", &"", &"", &"", &"test_machete", &"fixture_bench"
	)
	assert_true(started.ok)
	var id: StringName = started.changed_ids[0]
	var action := s.supplies.locks.get_action(id)
	assert_true(s.supplies.locks.advance_action(id, 0.0, 10.0).ok)
	assert_true(s.supplies.locks.complete_outputs(id, s.supplies.crafting.outputs_for(action)).ok)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_machete").durability, 50.0)
	assert_true(s.supplies.locks.complete_outputs(id, s.supplies.crafting.outputs_for(action)).ok)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_machete").durability, 50.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"scrap", 0), 0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"fiber", 0), 0)

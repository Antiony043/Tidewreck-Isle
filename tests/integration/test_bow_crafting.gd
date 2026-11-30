extends "res://addons/gut/test.gd"

const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, id: StringName, count: int) -> void:
	var item := F.stack(StringName("test_" + String(id)), id, count)
	if id == &"salvage_knife":
		item.durability = 35.0
	assert_true(s.supplies.inventory.add(&"pack", item).ok)


func test_arrows_require_and_retain_usable_knife_across_mid_craft_disk_restore() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_not_null(s.definitions.get_definition(&"r_arrow"), "需要按GDD实际制箭配方")
	if s.definitions.get_definition(&"r_arrow") == null:
		return
	for spec: Array in [[&"wood", 2], [&"stone", 1], [&"fiber", 1]]:
		_stock(s, spec[0], spec[1])
	s.open_crafting()
	assert_eq(s.start_crafting(&"r_arrow").code, &"needs_knife")
	_stock(s, &"salvage_knife", 1)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_arrow").ok)
	assert_eq(s.supplies.inventory.available_quantity(&"pack", &"test_salvage_knife"), 0)
	s.advance_simulation(3.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(5.0)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"arrow"), 6)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"test_salvage_knife").durability, 35.0)
	var counts := s.supplies.crafting.ingredient_counts(&"")
	assert_eq(counts.get(&"wood", 0), 0)
	assert_eq(counts.get(&"stone", 0), 0)
	assert_eq(counts.get(&"fiber", 0), 0)
	await wait_process_frames(2)


func test_bow_plan_gate_real_bench_and_mid_craft_restore() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_not_null(s.definitions.get_definition(&"r_bow"), "需要实际工作台制弓配方")
	if s.definitions.get_definition(&"r_bow") == null:
		return
	for spec: Array in [[&"wood", 16], [&"stone", 4], [&"rope", 4], [&"sinew", 1]]:
		_stock(s, spec[0], spec[1])
	var cell := Vector2i(250, 413)
	s.player.position = s.grid.cell_to_world(cell + Vector2i.DOWN)
	assert_true(s.start_building(&"b_workbench", cell, 0).ok)
	s.advance_simulation(31.0)
	var bench: StringName = s.buildings.facilities.keys()[0]
	assert_eq(
		s.supplies.start_craft(&"r_bow", &"", s.player.position, &"", &"", &"", bench).code,
		&"missing_blueprint"
	)
	s.expedition.read_note(&"bp_bow")
	assert_true(s.supplies.start_craft(&"r_bow", &"", s.player.position, &"", &"", &"", bench).ok)
	s.advance_simulation(10.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(21.0)
	var counts := s.supplies.crafting.ingredient_counts(&"")
	assert_eq(counts.get(&"bow", 0), 1)
	assert_eq(counts.get(&"wood", 0), 2)
	assert_eq(counts.get(&"rope", 0), 0)
	assert_eq(counts.get(&"sinew", 0), 0)
	await wait_process_frames(2)


func test_primary_and_backup_bow_plans_and_old_save_upgrade() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var site := s.world_state.entities.get_entity(&"fishing_bow_chart")
	assert_not_null(site, "渔具铺挂图必须是实际交互点")
	if site == null:
		return
	s.player.position = site.position
	assert_true(s.inspect_target(site.instance_id).ok)
	assert_true(s.expedition.has_plan(&"bp_bow"))
	var snapshot := SessionRestorer.capture(s)
	snapshot.erase("ranged")
	snapshot.world.entities = snapshot.world.entities.filter(
		func(row: Dictionary) -> bool: return row.id != "fishing_bow_chart"
	)
	var candidate: GameSession = autofree(
		preload("res://scenes/session/game_session.tscn").instantiate()
	)
	add_child(candidate)
	candidate.set_process(false)
	assert_true(SessionRestorer.restore(candidate, snapshot, 23).ok)
	assert_not_null(candidate.world_state.entities.get_entity(&"fishing_bow_chart"))
	assert_true(candidate.combat.ranged.shots.is_empty())
	var other := _start()
	other.active_session.relay._on_cache_opened(&"ranger_cache")
	assert_true(other.active_session.expedition.has_plan(&"bp_bow"))

extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _ready_for_repair(s: GameSession) -> bool:
	assert_true(s.buildings.has_method("start_repair"), "缺少设施修理规则")
	assert_not_null(s.get("_maintenance"), "缺少正式设施维护入口")
	return s.buildings.has_method("start_repair") and s.get("_maintenance") != null


func _stock(s: GameSession, item: StringName, amount: int) -> void:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = item
	stack.quantity = amount
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)


func _fire(s: GameSession) -> StringName:
	_stock(s, &"wood", 4)
	_stock(s, &"stone", 6)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_firepit", Vector2i(250, 413), 0).ok)
	s.advance_simulation(7.6)
	var id: StringName = s.buildings.facilities.keys().back()
	s.buildings.facilities[id].health = 50.0
	return id


func test_open_maintenance_pause_start_and_resume_repair_from_disk() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _ready_for_repair(s):
		return
	var id := _fire(s)
	_stock(s, &"wood", 4)
	_stock(s, &"scrap", 2)
	assert_true(s.inspect_target(id).ok)
	var panel: Control = s.get("_maintenance")
	var shortcut: Button = s._camp.get_node("%Maintenance")
	assert_true(shortcut.visible)
	shortcut.pressed.emit()
	assert_true(panel.visible)
	assert_false(s._camp.visible)
	s.set_focus_paused(true)
	s.set_focus_paused(false)
	assert_same(get_viewport().gui_get_focus_owner(), panel.get_node("Center/Paper/Rows/Repair"))
	var now := s.world_clock.game_minutes
	s.advance_simulation(20.0)
	assert_eq(s.world_clock.game_minutes, now)
	panel.get_node("Center/Paper/Rows/Repair").pressed.emit()
	assert_false(panel.visible)
	assert_not_null(s.supplies.active)
	var action_id := s.supplies.active.action_id
	assert_eq(s.supplies.active.action_type, &"repair_facility")
	s.advance_simulation(6.0)
	assert_eq(s.buildings.facilities[id].health, 50.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	assert_eq(s.supplies.active.action_id, action_id)
	s.advance_simulation(9.1)
	assert_null(s.supplies.active)
	assert_eq(s.buildings.facilities[id].health, 150.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 2)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"scrap", 0), 1)
	assert_true(s.supplies.locks.complete(action_id).ok)
	assert_eq(s.buildings.facilities[id].health, 150.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	assert_eq(app.active_session.buildings.facilities[id].health, 150.0)
	await get_tree().process_frame


func test_destroyed_target_pending_save_loads_and_releases_materials_without_revival() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _ready_for_repair(s):
		return
	var id := _fire(s)
	_stock(s, &"wood", 2)
	_stock(s, &"scrap", 1)
	assert_true(s.supplies.call("start_facility_repair", id, s.player.position).ok)
	s.advance_simulation(1.5)
	s.buildings.facilities[id].health = 0.0
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_eq(s.buildings.facilities[id].health, 0.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 2)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"scrap", 0), 1)
	await get_tree().process_frame


func test_movement_cancels_repair_and_full_or_destroyed_facilities_cannot_start() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _ready_for_repair(s):
		return
	var id := _fire(s)
	_stock(s, &"wood", 2)
	_stock(s, &"scrap", 1)
	assert_true(s.supplies.call("start_facility_repair", id, s.player.position).ok)
	s.advance_simulation(3.0)
	s.player.position += Vector2.RIGHT
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_eq(s.buildings.facilities[id].health, 50.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 2)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"scrap", 0), 1)
	s.buildings.facilities[id].health = 170.0
	assert_true(s.supplies.call("start_facility_repair", id, s.player.position).ok)
	s.advance_simulation(15.1)
	assert_eq(s.buildings.facilities[id].health, 180.0)
	assert_false(s.supplies.call("start_facility_repair", id, s.player.position).ok)
	s.buildings.facilities[id].health = 0.0
	assert_false(s.supplies.call("start_facility_repair", id, s.player.position).ok)
	await get_tree().process_frame


func test_bad_repair_snapshot_preserves_existing_session_and_materials() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if not _ready_for_repair(s):
		return
	var id := _fire(s)
	_stock(s, &"wood", 2)
	_stock(s, &"scrap", 1)
	assert_true(s.supplies.call("start_facility_repair", id, s.player.position).ok)
	s.advance_simulation(1.5)
	var before := SessionRestorer.capture(s)
	for defect: String in ["material", "target", "duration", "clock", "parameter", "full"]:
		var bad := before.duplicate(true)
		for action: Dictionary in bad.supplies.actions:
			if action.action_id != bad.active:
				continue
			match defect:
				"material":
					action.reservations[0].quantity = 1
				"target":
					action.target_instance_id = "relay_console"
				"duration":
					action.remaining_duration = 11.0
				"clock":
					action.clock_unit = "real_seconds"
				"parameter":
					action.parameters.bonus = true
				"full":
					bad.facilities[0].health = 180.0
			bad.supplies.inventory.reservations[bad.active] = action.reservations.duplicate(true)
		assert_true(app.saves.write_slot(1, "manual_1", bad).ok)
		assert_false(app.load_game("manual_1").ok, defect)
		assert_same(app.active_session, s)
		assert_eq(SessionRestorer.capture(s), before)
	await get_tree().process_frame


func test_maintenance_is_available_from_storage_workbench_and_radio_interfaces() -> void:
	for kind: StringName in [&"b_chest", &"b_workbench", &"b_radio_desk"]:
		var app := _start()
		var s: GameSession = app.active_session
		s.expedition.repaired = true
		var definition: BuildingDefinition = s.definitions.get_definition(kind)
		for material: StringName in definition.materials:
			_stock(s, material, definition.materials[material])
		s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
		assert_true(s.start_building(kind, Vector2i(250, 413), 0).ok)
		s.advance_simulation(definition.duration_game_minutes * 1.5 + 0.1)
		var id: StringName = s.buildings.facilities.keys().back()
		s.buildings.facilities[id].health = 50.0
		_stock(s, &"wood", 2)
		_stock(s, &"scrap", 1)
		assert_true(s.inspect_target(id).ok)
		var panel: Control = s.get("_maintenance")
		assert_true(panel.shortcut.visible, String(kind))
		if not panel.shortcut.visible:
			continue
		panel.shortcut.pressed.emit()
		assert_eq(panel.facility_id, id)
		assert_false(s._journal.visible)
		assert_false(s._craft_panel.visible)
		assert_false(s._inventory_panel.visible)
		panel.get_node("Center/Paper/Rows/Repair").pressed.emit()
		s.advance_simulation(15.1)
		assert_null(s.supplies.active)
		assert_eq(s.buildings.facilities[id].health, 150.0)
		await get_tree().process_frame

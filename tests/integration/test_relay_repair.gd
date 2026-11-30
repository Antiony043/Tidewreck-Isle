extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const LEGACY_WORLD := preload("res://tests/fixtures/legacy_world.gd")


func test_reading_either_repair_manual_unlocks_siting_and_battery_needs_a_real_bench() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var before := s.start_building(&"b_repair_bench", Vector2i(258, 416), 0)
	assert_eq(before.code, &"missing_blueprint", "先读渔具铺维修册或山腰仓备份")
	var desk := s.world_state.entities.get_entity(&"fishing_manual")
	assert_not_null(desk)
	if desk == null:
		return
	s.player.position = desk.position
	assert_true(s.inspect_target(desk.instance_id).ok)
	s.get_node("%Journal").dismiss()
	assert_true(s.get("expedition").has_plan(&"bp_repair"))
	s.open_crafting()
	assert_false(s.start_crafting(&"r_battery").ok, "徒手无法制作蓄电组")


func test_radio_installation_requires_two_field_results_and_real_materials() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var console := s.world_state.entities.get_entity(&"relay_console")
	s.player.position = console.position
	assert_true(s.inspect_target(console.instance_id).ok)
	var install: Button = s.get_node_or_null("%Journal/%Install")
	assert_not_null(install, "站点控制台可请求安装")
	if install == null:
		return
	install.pressed.emit()
	assert_false(s.expedition.done(&"m_06"))


func _visit(s: GameSession, id: StringName) -> void:
	var e := s.world_state.entities.get_entity(id)
	s.player.position = e.position
	assert_true(s.inspect_target(id).ok)
	s.get_node("%Journal").dismiss()


func _take_stock(s: GameSession, id: StringName) -> void:
	var e := s.world_state.entities.get_entity(id)
	s.player.position = e.position
	assert_true(s.inspect_target(id).ok)
	s.advance_simulation(3.0)
	for item: ItemStack in s.supplies.inventory.get_inventory(id).stacks:
		assert_true(s.transfer_item(id, item.instance_id, item.quantity).ok)
	s.close_inventory()


func test_repair_chain_consumes_once_survives_interrupt_and_restores_forecast() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	_visit(s, &"ridge_toolrack")
	for id: StringName in [&"charcoal_shed", &"fishing_spares", &"estuary_spares"]:
		_take_stock(s, id)
	# 起始海岸远离山脊野猪路径，避免施工 30 秒夹具被真实战斗中断。
	var cell := Vector2i(258, 416)
	s.player.position = s.grid.cell_to_world(cell + Vector2i.DOWN)
	var result := s.start_building(&"b_repair_bench", cell, 0)
	assert_true(result.ok, String(result.code))
	if not result.ok:
		return
	s.advance_simulation(46.0)
	var b: BuildingState = s.buildings.facilities.values()[0]
	assert_true(s.inspect_target(b.instance_id).ok)
	assert_eq(s.start_crafting(&"r_battery").code, &"missing_blueprint")
	s.close_crafting()
	_visit(s, &"observation_table")
	s.player.position = s.world_state.entities.get_entity(b.instance_id).position
	assert_true(s.inspect_target(b.instance_id).ok)
	var before := s.supplies.crafting.ingredient_counts(&"")
	assert_true(s.start_crafting(&"r_battery").ok)
	s.player.position += Vector2(12, 0)
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.crafting.ingredient_counts(&""), before)
	s.player.position = s.world_state.entities.get_entity(b.instance_id).position
	assert_true(s.inspect_target(b.instance_id).ok)
	assert_true(s.start_crafting(&"r_battery").ok)
	s.advance_simulation(18.0)
	var action_id := s.supplies.active.action_id
	var time_left := s.supplies.locks.remaining(action_id)
	assert_gt(time_left, 0.0)
	assert_true(app.save_game("manual_1").ok)
	assert_true(app.load_game("manual_1").ok)
	s = app.active_session
	assert_eq(s.supplies.active.action_id, action_id)
	assert_almost_eq(s.supplies.active.remaining_duration, time_left, 0.00001)
	s.advance_simulation(90.0)
	assert_true(s.expedition.done(&"m_05"))
	var packed := s.supplies.crafting.ingredient_counts(&"")
	assert_eq(packed.get(&"battery_pack"), 1)
	assert_eq(packed[&"charcoal"], before[&"charcoal"] - 2)
	assert_eq(before[&"electronics"] - packed[&"electronics"], 4)
	_visit(s, &"quarry_toolroom")
	s.player.position = s.world_state.entities.get_entity(&"marsh_monitor").position
	assert_true(s.inspect_target(&"marsh_monitor").ok)
	var journal: ExpeditionPanel = s.get_node("%Journal")
	journal.test_frequency.emit(Vector3i(2, 1, 3))
	journal.dismiss()
	s.player.position = s.world_state.entities.get_entity(&"relay_console").position
	assert_true(s.inspect_target(&"relay_console").ok)
	var battery := s.supplies.inventory.get_item(
		&"pack", StringName("crafted_" + String(action_id))
	)
	assert_true(
		s.supplies.inventory.transfer(&"pack", &"fishing_spares", battery.instance_id, 1).ok
	)
	var short_of_power := s.supplies.crafting.ingredient_counts(&"")
	journal.install_requested.emit()
	assert_false(s.expedition.repaired)
	assert_eq(short_of_power, s.supplies.crafting.ingredient_counts(&""))
	assert_string_contains(journal.get_node("%Result").text, "蓄电组")
	assert_true(
		s.supplies.inventory.transfer(&"fishing_spares", &"pack", battery.instance_id, 1).ok
	)
	journal.install_requested.emit()
	assert_true(s.expedition.done(&"m_06"))
	var after := s.supplies.crafting.ingredient_counts(&"")
	assert_eq(after.get(&"battery_pack", 0), 0)
	assert_eq(packed[&"copper_wire"] - after[&"copper_wire"], 4)
	assert_eq(packed[&"scrap"] - after[&"scrap"], 6)
	journal.install_requested.emit()
	assert_eq(s.supplies.crafting.ingredient_counts(&""), after)
	assert_string_contains(journal.get_node("%Result").text, "24 小时预报")
	assert_true(app.save_game("manual_2").ok)
	assert_true(app.load_game("manual_2").ok)
	s = app.active_session
	assert_true(s.expedition.repaired)
	assert_true(s._island.get_node("Objects/relay_console/PowerLamp").visible)
	assert_true(s.inspect_target(&"relay_console").ok)
	assert_false(s.get_node("%Journal/%Install").visible)
	assert_string_contains(s.get_node("%Journal/%Result").text, "24 小时预报")
	s.get_node("%Journal").dismiss()
	var wood := s.world_state.entities.get_entity(&"coast_wood_01")
	s.player.position = wood.position
	assert_true(s.inspect_target(wood.instance_id).ok)
	var radio_cell := cell + Vector2i(4, -11)
	s.player.position = s.grid.cell_to_world(radio_cell + Vector2i(1, 2))
	var radio_result := s.start_building(&"b_radio_desk", radio_cell, 0)
	assert_true(radio_result.ok, String(radio_result.code))
	if not radio_result.ok:
		return
	s.advance_simulation(46.0)
	assert_eq(s.buildings.facilities.size(), 2)
	if s.buildings.facilities.size() < 2:
		return
	var radio: BuildingState = null
	for facility: BuildingState in s.buildings.facilities.values():
		if facility.definition_id == &"b_radio_desk":
			radio = facility
			break
	assert_not_null(radio)
	if radio == null:
		return
	assert_eq(radio.definition_id, &"b_radio_desk")
	assert_true(s.inspect_target(radio.instance_id).ok)
	assert_string_contains(s.get_node("%Journal/%Result").text, "24 小时预报")
	assert_false(s.get_node("%Journal/%Install").visible)
	await get_tree().process_frame


func test_restoring_survey_release_keeps_flags_and_adds_fresh_supply_boxes_once() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	_visit(s, &"quarry_toolroom")
	var v2 := SessionRestorer.capture(s)
	v2.expedition.erase("battery")
	v2.expedition.erase("repaired")
	var boxes := ["ranger_cache", "charcoal_shed", "estuary_spares", "fishing_spares"]
	var sites := [
		"fishing_manual", "observation_table", "ridge_toolrack", "rescue_buoy", "ridge_loose_stone"
	]
	v2.world.entities = v2.world.entities.filter(
		func(e: Dictionary) -> bool:
			return (
				e.id not in boxes
				and e.id not in sites
				and e.id != "estuary_shellfish"
				and not String(e.id).begins_with("forest_berry_")
				and not String(e.id).begins_with("forest_grass_")
				and not String(e.id).begins_with("forest_herb_")
				and e.id != "water_treatment_rack"
				and not String(e.id).begins_with("ridge_ore_")
				and not String(e.id).begins_with("quarry_ore_")
				and not String(e.id).begins_with("drift_")
				and e.kind != "fish_anchor"
				and e.id not in ["charcoal_toolboard", "east_dock_box"]
				and not String(e.id).begins_with("archive_z")
			)
	)
	v2.supplies.inventory.inventories = v2.supplies.inventory.inventories.filter(
		func(i: Dictionary) -> bool: return i.container_id not in boxes
	)
	LEGACY_WORLD.remove_medical_caches(v2)
	var restored := SessionRestorer.restore(s, v2, 2)
	assert_true(restored.ok, String(restored.code))
	if not restored.ok:
		return
	assert_true(s.expedition.done(&"m_03"))
	assert_false(s.expedition.done(&"m_06"))
	_take_stock(s, &"estuary_spares")
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"electronics"], 8)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	s = app.active_session
	assert_true(s.supplies.inventory.get_inventory(&"estuary_spares").stacks.is_empty())
	assert_true(s.world_state.entities.get_entity(&"estuary_spares").opened)
	assert_true(s.expedition.done(&"m_03"))
	await get_tree().process_frame

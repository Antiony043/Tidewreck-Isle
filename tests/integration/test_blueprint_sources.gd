extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const SOURCES: Array[Dictionary] = [
	{"plan": &"bp_bow", "source": &"fishing_bow_chart", "record": &"bp_bow"},
	{"plan": &"bp_bow", "source": &"ranger_cache", "record": &"bp_bow"},
	{"plan": &"bp_smoker", "source": &"charcoal_toolboard", "record": &"bp_smoker"},
	{"plan": &"bp_smoker", "source": &"east_dock_box", "record": &"bp_smoker"},
	{"plan": &"bp_distiller", "source": &"archive_z04_b", "record": &"note_z04_b"},
	{"plan": &"bp_distiller", "source": &"water_treatment_rack", "record": &"bp_distiller"},
	{"plan": &"bp_repair", "source": &"fishing_manual", "record": &"bp_repair"},
	{"plan": &"bp_repair", "source": &"ridge_toolrack", "record": &"bp_repair"},
	{"plan": &"bp_hut", "source": &"line_camp_ledger", "record": &"bp_hut"},
	{"plan": &"bp_hut", "source": &"maintenance_quarters_cabinet", "record": &"bp_hut"},
	{"plan": &"bp_salve", "source": &"clinic_reward_cache", "record": &"bp_salve"},
	{"plan": &"bp_salve", "source": &"sealed_medicine_shelf", "record": &"bp_salve"},
	{"plan": &"bp_battery", "source": &"observation_table", "record": &"note_z08_a"}
]


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	app.active_session.player.set_physics_process(false)
	return app


func _inspect(s: GameSession, id: StringName) -> OperationResult:
	var site := s.world_state.entities.get_entity(id)
	assert_not_null(site, String(id))
	assert_true(s.grid.is_walkable(s.grid.world_to_cell(site.position)), String(id))
	# Position is a fixture. Knowledge still goes through the public interaction request.
	s.player.position = site.position
	var result := s.inspect_target(id)
	assert_true(result.ok, "%s: %s" % [id, result.code])
	return result


func _close(s: GameSession) -> void:
	s._journal.dismiss()
	s.close_inventory()


func test_each_fixed_primary_or_backup_independently_unlocks_and_survives_disk(
	row: Dictionary = use_parameters(SOURCES)
) -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_false(s.expedition.has_plan(row.plan))
	if row.source == &"clinic_reward_cache":
		for id: StringName in [&"archive_z03_b", &"archive_z05_b"]:
			_inspect(s, id)
			_close(s)
	assert_false(s.expedition.has_plan(row.plan), "前提记录不提前发放图纸")
	var pack := s.supplies.inventory.get_inventory(&"pack").to_snapshot()
	var cache := s.supplies.inventory.get_inventory(row.source)
	var cache_before: Dictionary = cache.to_snapshot() if cache != null else {}
	_inspect(s, row.source)
	if cache != null:
		assert_false(s.expedition.has_plan(row.plan), "搜索尚未完成不能提前发知识")
		s.advance_simulation(3.1)
		assert_true(s._inventory_panel.visible)
		assert_true(s.world_state.entities.get_entity(row.source).opened)
		assert_eq(s.supplies.inventory.get_inventory(row.source).to_snapshot(), cache_before)
	else:
		assert_true(s._journal.visible)
		assert_eq(s._journal.open_note, row.record)
	assert_true(s.expedition.has_plan(row.plan), str(row))
	assert_eq(s.expedition.read_notes.count(row.record), 1)
	assert_eq(s.supplies.inventory.get_inventory(&"pack").to_snapshot(), pack)
	_close(s)
	var inventory := s.supplies.inventory.to_snapshot()
	var notes := s.expedition.read_notes.duplicate()
	_inspect(s, row.source)
	assert_null(s.supplies.active, "固定来源重复访问不能再启动搜索")
	assert_eq(s.expedition.read_notes, notes)
	assert_eq(s.supplies.inventory.to_snapshot(), inventory)
	_close(s)
	assert_true(app.save_game("quick").ok)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, String(loaded.code))
	if not loaded.ok:
		return
	assert_not_same(app.active_session, s)
	s = app.active_session
	s.set_process(false)
	s.player.set_physics_process(false)
	await wait_process_frames(2)
	assert_true(s.expedition.has_plan(row.plan))
	assert_eq(s.expedition.read_notes, notes)
	_inspect(s, row.source)
	assert_null(s.supplies.active)
	assert_eq(s.expedition.read_notes, notes)
	assert_eq(s.supplies.inventory.to_snapshot(), inventory)
	print(
		"BLUEPRINT_MATRIX ",
		JSON.stringify(
			{
				"id": row.plan,
				"source": row.source,
				"record": row.record,
				"phase": "independent_source_disk_reread",
				"count": s.expedition.read_notes.count(row.record)
			}
		)
	)
	_close(s)


func _stock(s: GameSession, id: StringName, quantity: int) -> void:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = id
	stack.quantity = quantity
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)


func test_signal_blueprint_comes_from_completed_contact_and_both_radios_reread_without_payment(
) -> void:
	var app := _start()
	var s: GameSession = app.active_session
	assert_false(s.expedition.has_plan(&"bp_signal"))
	for id: StringName in [&"relay_console", &"quarry_toolroom", &"observation_table"]:
		_inspect(s, id)
		_close(s)
	_inspect(s, &"marsh_monitor")
	s._journal.get_node("%DialA").select(1)
	s._journal.get_node("%DialC").select(2)
	s._journal.get_node("%Tune").pressed.emit()
	assert_true(s.expedition.frequency_known)
	_close(s)
	for id: StringName in RelayControls.INSTALL_COST:
		_stock(s, id, RelayControls.INSTALL_COST[id])
	_inspect(s, &"relay_console")
	s._journal.get_node("%Install").pressed.emit()
	assert_true(s.expedition.repaired)
	assert_false(s.expedition.has_plan(&"bp_signal"), "安装和拥有材料不冒充成功联络")
	_close(s)
	# Fixed daylight/weather setup; contact is requested and settled by the real service.
	s.world_clock.game_minutes = 500.0
	s.weather.day_plan(0)
	s.weather._plans[0] = ["clear", "clear", "clear", "clear", "clear", "clear"]
	var pack := s.supplies.inventory.get_inventory(&"pack").to_snapshot()
	_inspect(s, &"relay_console")
	s._journal.get_node("%Call").pressed.emit()
	assert_not_null(s.supplies.active)
	assert_false(s.expedition.has_plan(&"bp_signal"))
	s.advance_simulation(18.1)
	assert_true(s.expedition.has_plan(&"bp_signal"))
	assert_eq(s.expedition.read_notes.count(&"radio_reply"), 1)
	assert_eq(s.supplies.inventory.get_inventory(&"pack").to_snapshot(), pack)
	_close(s)
	var definition: BuildingDefinition = s.definitions.get_definition(&"b_radio_desk")
	for id: StringName in definition.materials:
		_stock(s, id, definition.materials[id])
	var origin := Vector2i(248, 413)
	var area := PlacementRules.footprint(definition, origin, 0)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, definition))
	var built := s.start_building(&"b_radio_desk", origin, 0)
	assert_true(built.ok, String(built.code))
	if not built.ok:
		return
	var radio_id := s.supplies.active.target_instance_id
	s.advance_simulation(definition.duration_game_minutes * 1.5)
	assert_true(s.buildings.facilities.has(radio_id))
	var inventory := s.supplies.inventory.to_snapshot()
	var notes := s.expedition.read_notes.duplicate()
	for after_reload: bool in [false, true]:
		if after_reload:
			assert_true(app.save_game("quick").ok)
			var loaded: OperationResult = app.load_game("quick")
			assert_true(loaded.ok, String(loaded.code))
			if not loaded.ok:
				return
			s = app.active_session
			s.set_process(false)
			s.player.set_physics_process(false)
			await wait_process_frames(2)
		for id: StringName in [&"relay_console", radio_id]:
			_inspect(s, id)
			assert_eq(s._journal.open_note, &"radio_reply")
			assert_false(s._journal.get_node("%Call").visible)
			assert_true(s.expedition.has_plan(&"bp_signal"))
			assert_eq(s.expedition.read_notes, notes)
			assert_eq(s.supplies.inventory.to_snapshot(), inventory)
			assert_null(s.supplies.active, "重新查看联络资料不再次开始收费或联络动作")
			print(
				"BLUEPRINT_MATRIX ",
				JSON.stringify(
					{
						"id": "bp_signal",
						"source": "relay_console" if id == &"relay_console" else "b_radio_desk",
						"record": "radio_reply",
						"phase": "disk_reread" if after_reload else "contact_reread",
						"count": s.expedition.read_notes.count(&"radio_reply")
					}
				)
			)
			_close(s)

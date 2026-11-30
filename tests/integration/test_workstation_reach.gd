extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const ORIGIN := Vector2i(248, 413)
const OUTWARD := [Vector2.DOWN, Vector2.RIGHT, Vector2.UP, Vector2.LEFT]


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	var started: OperationResult = app.start_game()
	assert_true(started.ok, String(started.code))
	app.active_session.set_process(false)
	return app


func _stock(s: GameSession, costs: Dictionary) -> void:
	for id: StringName in costs:
		var amount: int = costs[id]
		var definition: ItemDefinition = s.definitions.get_definition(id)
		while amount > 0:
			var stack := ItemStack.new()
			stack.instance_id = s.supplies.inventory._new_instance_id()
			stack.definition_id = id
			stack.quantity = mini(amount, definition.stack_limit)
			stack.durability = definition.max_durability
			amount -= stack.quantity
			var added := s.supplies.inventory.add(&"pack", stack)
			assert_true(added.ok, String(added.code))


func _build(s: GameSession, kind: StringName, facing := 0, origin := ORIGIN) -> StringName:
	var definition: BuildingDefinition = s.definitions.get_definition(kind)
	_stock(s, definition.materials)
	var area := PlacementRules.footprint(definition, origin, facing)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, facing, definition))
	var started := s.start_building(kind, origin, facing)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return &""
	var id := s.supplies.active.target_instance_id
	s.advance_simulation(definition.duration_game_minutes * 1.5)
	assert_true(s.buildings.facilities.has(id))
	return id


func _door(s: GameSession, id: StringName) -> Vector2:
	return s.world_state.entities.get_entity(id).position


func _light(s: GameSession, id: StringName) -> void:
	_stock(s, {&"match": 1, &"wood": 1})
	var inspected := s.inspect_target(id)
	assert_true(inspected.ok)
	var lit := s.tend_campfire(id)
	assert_true(lit.ok, String(lit.code))
	assert_true(s.buildings.facilities[id].lit)


func _open(s: GameSession, id: StringName) -> void:
	if s._craft_panel.visible:
		s.close_crafting()
	if s._camp.visible:
		s._camp.dismiss()
	var inspected := s.inspect_target(id)
	assert_true(inspected.ok, String(inspected.code))
	if s.buildings.facilities[id].definition_id == &"b_firepit":
		s.open_camp_kitchen()


func _quantity(s: GameSession, id: StringName) -> int:
	var result := 0
	for stack: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if stack.definition_id == id:
			result += stack.quantity
	return result


func test_lit_fire_four_facings_accept_entry_40_and_reject_41() -> void:
	for facing: int in 4:
		var app := _start()
		var s: GameSession = app.active_session
		var id := _build(s, &"b_firepit", facing)
		_light(s, id)
		_stock(s, {&"wood": 2, &"stone": 1, &"clay": 3})
		var side := Vector2(-OUTWARD[facing].y, OUTWARD[facing].x)
		var door := _door(s, id)
		s.player.position = door + side * 41.0
		assert_eq(s.inspect_target(id).code, &"out_of_range")
		assert_false(s.buildings.can_cook(id, s.player.position))
		s.player.position = door + side * 40.0
		assert_gt(s.player.position.distance_to(s.grid.cell_to_world(ORIGIN)), 40.0)
		_open(s, id)
		var inventory := s.supplies.inventory.to_snapshot()
		var locks := s.supplies.locks.to_snapshot()
		s.player.position = door + side * 41.0
		assert_eq(s.start_crafting(&"r_pot").code, &"requires_lit_fire")
		assert_null(s.supplies.active)
		assert_eq(s.supplies.inventory.to_snapshot(), inventory)
		assert_eq(s.supplies.locks.to_snapshot(), locks)
		s.player.position = door + side * 40.0
		var started := s.start_crafting(&"r_pot")
		assert_true(started.ok, "入口40px应可炊煮，朝向%d：%s" % [facing, started.code])
		if started.ok:
			assert_eq(s.supplies.active.parameters.fire, String(id))
			s.supplies.cancel()


func test_fire_center_offset_matches_natural_failure_and_cold_fire_still_rejects() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_firepit")
	_light(s, id)
	_stock(s, {&"wood": 2, &"stone": 1, &"clay": 3})
	s.player.position = _door(s, id) + Vector2(28, 1)
	assert_almost_eq(s.player.position.distance_to(_door(s, id)), 28.017851, 0.00001)
	assert_almost_eq(
		s.player.position.distance_to(s.grid.cell_to_world(ORIGIN)), 32.756679, 0.00001
	)
	_open(s, id)
	var started := s.start_crafting(&"r_pot")
	assert_true(started.ok, "火已燃且入口28px，不应误报requires_lit_fire")
	if started.ok:
		s.supplies.cancel()
	_open(s, id)
	s.facilities.advance(61.0, -1.0)
	assert_false(s.buildings.facilities[id].lit)
	var before := s.supplies.locks.to_snapshot()
	var rejected := s.start_crafting(&"r_pot")
	assert_eq(rejected.code, &"requires_lit_fire")
	assert_eq(s.supplies.locks.to_snapshot(), before)


func test_workbench_and_maintenance_share_entry_40_with_41_rejected() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_workbench")
	_stock(s, {&"fiber": 8})
	s.player.position = _door(s, id) + Vector2.DOWN * 40.0
	_open(s, id)
	var started := s.start_crafting(&"r_cloth")
	assert_true(started.ok, String(started.code))
	if started.ok:
		s.supplies.cancel()
	var damaged := s.buildings.damage(id, 10.0)
	assert_true(damaged.ok)
	assert_true(s.buildings.evaluate_repair(id, s.player.position).ok)
	assert_true(s.buildings.evaluate_dismantle(id, s.player.position).ok)
	assert_false(s.buildings.at_crafting_bench(id, s.player.position, &"b_repair_bench"))
	s.player.position += Vector2.DOWN
	assert_false(s.buildings.at_crafting_bench(id, s.player.position, &"b_workbench"))
	assert_eq(s.buildings.evaluate_repair(id, s.player.position).code, &"out_of_range")
	assert_eq(s.buildings.evaluate_dismantle(id, s.player.position).code, &"out_of_range")
	var ruined := s.buildings.damage(id, 1000.0)
	assert_true(ruined.ok)
	s.player.position = _door(s, id)
	assert_false(s.buildings.at_crafting_bench(id, s.player.position, &"b_workbench"))
	assert_eq(s.buildings.evaluate_repair(id, s.player.position).code, &"facility_ruined")


func test_bed_entry_40_starts_sleep_but_41_food_and_ruins_still_reject() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_lean_to")
	s.player.position = _door(s, id) + Vector2.DOWN * 40.0
	_open(s, id)
	var started := s.start_sleep(id)
	assert_true(started.ok, String(started.code))
	if started.ok:
		assert_eq(s.sleep_controller.action.target_instance_id, id)
		assert_eq(s.sleep_controller.action.remaining_duration, 480.0)
		assert_eq(s.sleep_controller.time_scale, 12.0)
		assert_eq(s.player.position, s.buildings.bed_position(id))
		s.sleep_controller.wake()
	s._camp.dismiss()
	s.player.position = _door(s, id) + Vector2.DOWN * 41.0
	var before := s.player.position
	assert_eq(s.start_sleep(id).code, &"bed_unavailable")
	assert_eq(s.player.position, before)
	s.player.position = _door(s, id) + Vector2.DOWN * 40.0
	s.survival_state.satiety = 20.0
	assert_eq(s.start_sleep(id).code, &"needs_food_or_water")
	s.survival_state.satiety = 65.0
	var ruined := s.buildings.damage(id, 1000.0)
	assert_true(ruined.ok)
	assert_eq(s.start_sleep(id).code, &"bed_unavailable")
	assert_null(s.sleep_controller.action)


func test_wall_blocks_cooking_bench_bed_and_maintenance_at_close_range() -> void:
	for kind: StringName in [&"b_firepit", &"b_workbench", &"b_lean_to"]:
		var app := _start()
		var s: GameSession = app.active_session
		var id := _build(s, kind)
		if kind == &"b_firepit":
			_light(s, id)
		var door := _door(s, id)
		s.player.position = door + Vector2.RIGHT * 24.0
		_stock(s, {&"wood": 2, &"stone": 1, &"clay": 3, &"fiber": 8})
		_open(s, id)
		var blocked := s.grid.world_to_cell(door) + Vector2i.RIGHT
		s.buildings.rules.navigation.set_footprint(Rect2i(blocked, Vector2i.ONE), true)
		var inventory := s.supplies.inventory.to_snapshot()
		var locks := s.supplies.locks.to_snapshot()
		if kind == &"b_lean_to":
			assert_eq(s.start_sleep(id).code, &"bed_unavailable")
			assert_null(s.sleep_controller.action)
		else:
			var recipe: StringName = &"r_pot" if kind == &"b_firepit" else &"r_cloth"
			var code: StringName = (
				&"requires_lit_fire" if kind == &"b_firepit" else &"requires_bench"
			)
			assert_eq(s.start_crafting(recipe).code, code, "开窗后仍须复查遮挡")
		assert_null(s.supplies.active)
		assert_eq(s.supplies.inventory.to_snapshot(), inventory)
		assert_eq(s.supplies.locks.to_snapshot(), locks)
		s.close_crafting()
		s._camp.dismiss()
		assert_eq(s.inspect_target(id).code, &"occluded")
		if kind == &"b_firepit":
			assert_false(s.buildings.can_cook(id, s.player.position), "不能绕过F的墙遮挡炊煮")
		elif kind == &"b_workbench":
			assert_false(s.buildings.at_crafting_bench(id, s.player.position, kind))
		else:
			assert_false(s.buildings.bed_available(id, s.player.position))
		var damaged := s.buildings.damage(id, 10.0)
		assert_true(damaged.ok)
		assert_eq(s.buildings.evaluate_repair(id, s.player.position).code, &"occluded")
		if kind != &"b_firepit":
			assert_eq(s.buildings.evaluate_dismantle(id, s.player.position).code, &"occluded")


func test_hut_bed_anchor_matches_f_and_maintenance_without_crossing_wall() -> void:
	for facing: int in 4:
		var app := _start()
		var s: GameSession = app.active_session
		s.expedition.read_note(&"bp_hut")
		var origin := Vector2i(240, 380)
		var id := _build(s, &"b_hut", facing, origin)
		var definition: BuildingDefinition = s.definitions.get_definition(&"b_hut")
		s.player.position = s.buildings.bed_position(id)
		assert_gt(s.player.position.distance_to(_door(s, id)), 40.0)
		_open(s, id)
		assert_true(s.buildings.bed_available(id, s.player.position))
		var slept := s.start_sleep(id)
		assert_true(slept.ok, "室内床位不能缩回入口半径，朝向%d：%s" % [facing, slept.code])
		s.sleep_controller.wake()
		s._camp.dismiss()
		var damaged := s.buildings.damage(id, 10.0)
		assert_true(damaged.ok)
		_stock(s, {&"wood": 2, &"scrap": 1})
		assert_true(s.buildings.evaluate_dismantle(id, s.player.position).ok)
		var repaired := s.supplies.start_facility_repair(id, s.player.position)
		assert_true(repaired.ok, String(repaired.code))
		s.supplies.cancel()
		var outside := (
			origin + PlacementRules.rotate_cell(Vector2i(-1, 1), definition.footprint, facing)
		)
		s.player.position = s.grid.cell_to_world(outside)
		assert_true(s.grid.is_walkable(outside), "隔墙起点必须是合法可站立位置")
		assert_eq(s.player.position.distance_to(s.buildings.bed_position(id)), 32.0)
		assert_eq(s.inspect_target(id).code, &"occluded")
		assert_false(s.buildings.bed_available(id, s.player.position))
		var inventory := s.supplies.inventory.to_snapshot()
		var locks := s.supplies.locks.to_snapshot()
		var position := s.player.position
		assert_eq(s.start_sleep(id).code, &"bed_unavailable")
		assert_eq(s.supplies.start_facility_repair(id, position).code, &"occluded")
		assert_eq(s.supplies.start_dismantle(id, position).code, &"occluded")
		assert_null(s.sleep_controller.action)
		assert_null(s.supplies.active)
		assert_eq(s.player.position, position, "隔墙睡眠失败不能传送进屋")
		assert_eq(s.supplies.inventory.to_snapshot(), inventory)
		assert_eq(s.supplies.locks.to_snapshot(), locks)
		assert_eq(s.buildings.facilities[id].health, definition.max_health - 10.0)


func test_workbench_in_four_facing_huts_rechecks_real_wall_after_open() -> void:
	# 合成材料只用于布置真实建造与请求链，不作为自然经营证据。
	var bench_origins := [Vector2i(1, 3), Vector2i(3, 3), Vector2i(3, 2), Vector2i(2, 1)]
	var outside_cells := [Vector2i(-1, 4), Vector2i(6, 4), Vector2i(4, -1), Vector2i(-1, 1)]
	for facing: int in 4:
		var app := _start()
		var s: GameSession = app.active_session
		s.expedition.read_note(&"bp_hut")
		var origin := Vector2i(240, 380)
		var hut := _build(s, &"b_hut", facing, origin)
		var bench := _build(s, &"b_workbench", facing, origin + bench_origins[facing])
		assert_eq(s.grid.floor_owners[s.buildings.facilities[bench].origin], hut)
		var recipe: RecipeDefinition = s.definitions.get_definition(&"r_cloth")
		_stock(s, {&"fiber": 16})
		_open(s, bench)
		var quantity := _quantity(s, recipe.output_definition_id)
		var started := s.start_crafting(&"r_cloth")
		assert_true(started.ok, "室内工作台朝向%d：%s" % [facing, started.code])
		if not started.ok:
			continue
		s.advance_simulation(recipe.duration_game_minutes * 1.5)
		assert_null(s.supplies.active)
		assert_eq(_quantity(s, recipe.output_definition_id), quantity + recipe.output_quantity)
		_open(s, bench)
		var inventory := s.supplies.inventory.to_snapshot()
		var locks := s.supplies.locks.to_snapshot()
		var outside: Vector2i = origin + outside_cells[facing]
		s.player.position = s.grid.cell_to_world(outside)
		assert_true(s.grid.is_walkable(outside))
		assert_lte(s.player.position.distance_to(_door(s, bench)), 40.0)
		assert_false(
			s.grid.has_line_of_sight(s.player.position, _door(s, bench)),
			"夹具必须隔着实墙而非门洞，朝向%d" % facing
		)
		assert_eq(s.start_crafting(&"r_cloth").code, &"requires_bench", "开窗不能绕过真实屋墙，朝向%d" % facing)
		assert_null(s.supplies.active)
		assert_eq(s.supplies.inventory.to_snapshot(), inventory)
		assert_eq(s.supplies.locks.to_snapshot(), locks)
		s.close_crafting()
		assert_eq(s.inspect_target(bench).code, &"occluded")


func test_lookout_accepts_entry_40_and_rejects_41_without_survey() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var id := _build(s, &"b_lookout")
	s.player.position = _door(s, id) + Vector2.DOWN * 40.0
	_open(s, id)
	s.player.position += Vector2.DOWN
	var before := s.expedition.surveyed_landmarks.duplicate()
	var rejected: OperationResult = s._maintenance._survey_from_lookout(id)
	assert_eq(rejected.code, &"out_of_range")
	assert_eq(s.expedition.surveyed_landmarks, before)
	s.player.position -= Vector2.DOWN
	var surveyed: OperationResult = s._maintenance._survey_from_lookout(id)
	assert_true(surveyed.ok, String(surveyed.code))
	assert_true(s._journal.visible)
	assert_gt(s.expedition.surveyed_landmarks.size(), before.size())


func test_fire_and_bench_actions_disk_restore_at_new_reach_and_finish_once() -> void:
	for kind: StringName in [&"b_firepit", &"b_workbench"]:
		var app := _start()
		var s: GameSession = app.active_session
		var id := _build(s, kind)
		var recipe: StringName = &"r_pot" if kind == &"b_firepit" else &"r_cloth"
		var definition: RecipeDefinition = s.definitions.get_definition(recipe)
		if kind == &"b_firepit":
			_light(s, id)
		_stock(s, definition.materials)
		s.player.position = _door(s, id) + Vector2.RIGHT * 40.0
		_open(s, id)
		var quantity := _quantity(s, definition.output_definition_id)
		var started := s.start_crafting(recipe)
		assert_true(started.ok, String(started.code))
		if not started.ok:
			continue
		s.advance_simulation(3.0)
		var action := s.supplies.locks.get_action(s.supplies.active.action_id)
		var snapshot := action.to_snapshot()
		var inventory := s.supplies.inventory.to_snapshot()
		var position := s.player.position
		var saved: OperationResult = app.save_game("quick")
		assert_true(saved.ok, String(saved.code))
		var loaded: OperationResult = app.load_game("quick")
		assert_true(loaded.ok, String(loaded.code))
		s = app.active_session
		s.set_process(false)
		assert_not_null(s.supplies.active)
		if s.supplies.active == null:
			continue
		assert_eq(s.supplies.active.to_snapshot(), snapshot)
		assert_eq(s.supplies.inventory.to_snapshot(), inventory)
		assert_eq(s.player.position, position)
		print(
			"WORKSTATION_DISK_RESTORED ",
			recipe,
			" ",
			snapshot.action_id,
			" remaining=",
			snapshot.remaining_duration
		)
		s.advance_simulation(s.supplies.active.remaining_duration * 1.5)
		assert_null(s.supplies.active)
		assert_eq(
			_quantity(s, definition.output_definition_id), quantity + definition.output_quantity
		)
		s.advance_simulation(3.0)
		assert_eq(
			_quantity(s, definition.output_definition_id), quantity + definition.output_quantity
		)
		await get_tree().process_frame

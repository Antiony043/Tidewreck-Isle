extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const MATRIX := preload("res://tests/fixtures/recipe_matrix.gd")
const SECONDS_PER_MINUTE := 1.5
const ORIGIN := Vector2i(248, 413)


func _stock(s: GameSession, id: StringName, amount: int = 1) -> StringName:
	var definition: ItemDefinition = s.definitions.get_definition(id)
	var item := ItemStack.new()
	item.instance_id = s.supplies.inventory._new_instance_id()
	item.definition_id = id
	item.quantity = amount
	item.durability = definition.max_durability
	if definition.shelf_life_game_minutes > 0.0:
		item.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
	var added := s.supplies.inventory.add(&"pack", item)
	assert_true(added.ok, "%s 合成物资: %s" % [id, added.code])
	return item.instance_id


func _clear_pack(s: GameSession) -> void:
	for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		assert_true(s.supplies.inventory.remove(&"pack", item.instance_id, item.quantity).ok)
	s._quickbar.slots.fill("")


func _prepare(row: Dictionary) -> Dictionary:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	var context := {"app": app, "station": &"", "pot": &"", "target": &"", "kept": []}
	if row.station != &"":
		var building: BuildingDefinition = s.definitions.get_definition(row.station)
		if building.required_plan != &"":
			s.expedition.read_note(building.required_plan)
		for id: StringName in building.materials:
			_stock(s, id, building.materials[id])
		var area := PlacementRules.footprint(building, ORIGIN, 0)
		s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, building))
		var started := s.start_building(row.station, ORIGIN, 0)
		assert_true(started.ok, "%s 建造工位: %s" % [row.id, started.code])
		if not started.ok:
			return context
		context.station = s.supplies.active.target_instance_id
		s.advance_simulation(building.duration_game_minutes * SECONDS_PER_MINUTE)
		if row.station == &"b_firepit":
			_stock(s, &"wood")
			_stock(s, &"match")
			assert_true(s.inspect_target(context.station).ok)
			assert_true(s.tend_campfire(context.station).ok)
			s._camp.dismiss()
	_clear_pack(s)
	for id: StringName in row.materials:
		_stock(s, id, row.materials[id])
	if row.id in [&"r_arrow", &"r_spear"]:
		context.kept.append(_stock(s, &"salvage_knife"))
	if row.id in [&"r_boil", &"r_stew", &"r_tea"]:
		context.pot = _stock(s, &"clay_pot")
		context.kept.append(context.pot)
		var liquid: StringName = &"raw_water" if row.id == &"r_boil" else &"clean_water"
		assert_true(s.supplies.liquids.fill(context.pot, liquid, 1.0).ok)
	if row.id == &"r_boil":
		context.target = context.pot
	elif row.id == &"r_salve":
		context.pot = _stock(s, &"canteen")
		context.kept.append(context.pot)
		assert_true(s.supplies.liquids.fill(context.pot, &"clean_water", 1.0).ok)
	elif row.id in [&"r_repair_light", &"r_repair_cloth"]:
		var id: StringName = &"pickaxe" if row.id == &"r_repair_light" else &"rain_cloak"
		context.target = _stock(s, id)
		var definition: ItemDefinition = s.definitions.get_definition(id)
		var item := s.supplies.inventory.get_item(&"pack", context.target)
		item.durability = definition.max_durability * 0.25
		# get_item 返回副本；通过正式损耗入口准备需要修理的物品。
		while s.supplies.inventory.get_item(&"pack", context.target).durability > item.durability:
			assert_true(s.supplies.inventory.wear_tool(context.target).ok)
	return context


func _start_recipe(s: GameSession, row: Dictionary, context: Dictionary) -> OperationResult:
	s.close_crafting()
	if row.station == &"":
		s.open_crafting()
	else:
		var inspected := s.inspect_target(context.station)
		assert_true(inspected.ok, "%s 打开工位: %s" % [row.id, inspected.code])
		if row.station == &"b_firepit":
			s.open_camp_kitchen()
	return s.start_crafting(row.id, context.pot, context.target)


func _expect_rejection(
	s: GameSession, row: Dictionary, context: Dictionary, code: StringName
) -> void:
	var before := s.supplies.locks.to_snapshot()
	var minute := s.world_clock.game_minutes
	var result := _start_recipe(s, row, context)
	assert_eq(result.code, code, "%s 条件拒绝" % row.id)
	assert_eq(s.supplies.locks.to_snapshot(), before, "%s 拒绝不改物资/锁" % row.id)
	assert_eq(s.world_clock.game_minutes, minute, "%s 拒绝不推进时间" % row.id)
	assert_null(s.supplies.active, "%s 拒绝不创建动作" % row.id)


func _resources(s: GameSession) -> Dictionary:
	var result := {}
	for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		result[item.instance_id] = [
			item.definition_id,
			item.quantity,
			item.durability,
			item.liquid_definition_id,
			item.liquid_volume_l,
		]
	return result


func _counts(s: GameSession) -> Dictionary:
	var result := {}
	for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		result[item.definition_id] = result.get(item.definition_id, 0) + item.quantity
	return result


func _check_conditions(s: GameSession, row: Dictionary, context: Dictionary) -> void:
	if MATRIX.PLANS.has(row.id):
		_expect_rejection(s, row, context, &"missing_blueprint")
		# 蓄电组知识的正本是观察站记录，不把 bp_battery 当成可直接阅读物。
		var note: StringName = &"note_z08_a" if row.id == &"r_battery" else MATRIX.PLANS[row.id]
		s.expedition.read_note(note)
		assert_true(s.expedition.has_plan(MATRIX.PLANS[row.id]))
	if row.station != &"":
		var before := s.supplies.locks.to_snapshot()
		var missing := s.supplies.start_craft(
			row.id, &"", s.player.position, &"", context.pot, context.target
		)
		assert_false(missing.ok, "%s 无工作设施不得制作" % row.id)
		assert_eq(s.supplies.locks.to_snapshot(), before)
	for id: StringName in row.materials:
		for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
			if item.definition_id == id:
				assert_true(s.supplies.inventory.remove(&"pack", item.instance_id, 1).ok)
				break
		_expect_rejection(s, row, context, &"insufficient_items")
		_stock(s, id)
	if row.id in [&"r_arrow", &"r_spear"]:
		assert_true(s.supplies.inventory.remove(&"pack", context.kept[0], 1).ok)
		_expect_rejection(s, row, context, &"needs_knife")
		context.kept[0] = _stock(s, &"salvage_knife")
	if row.id == &"r_boil" or MATRIX.WATER_COST.has(row.id):
		assert_true(s.supplies.liquids.empty(context.pot, true).ok)
		var code: StringName = (
			&"requires_raw_water_pot" if row.id == &"r_boil" else &"needs_clean_water"
		)
		_expect_rejection(s, row, context, code)
		var liquid: StringName = &"raw_water" if row.id == &"r_boil" else &"clean_water"
		assert_true(s.supplies.liquids.fill(context.pot, liquid, 1.0).ok)
	if row.id in [&"r_stew", &"r_tea"]:
		var vessel := _stock(s, &"canteen")
		assert_true(s.supplies.liquids.transfer(context.pot, vessel, 1.0).ok)
		assert_true(s.supplies.inventory.remove(&"pack", context.pot, 1).ok)
		_expect_rejection(s, row, context, &"needs_pot")
		context.pot = _stock(s, &"clay_pot")
		context.kept[0] = context.pot
		assert_true(s.supplies.liquids.transfer(vessel, context.pot, 1.0).ok)
		assert_true(s.supplies.inventory.remove(&"pack", vessel, 1).ok)


func _check_output(
	s: GameSession, row: Dictionary, context: Dictionary, before: Dictionary
) -> void:
	var counts := _counts(s)
	for id: StringName in row.materials:
		assert_eq(
			counts.get(id, 0), before.get(id, 0) - row.materials[id], "%s 成本 %s" % [row.id, id]
		)
	for id: StringName in context.kept:
		var kept := s.supplies.inventory.get_item(&"pack", id)
		assert_not_null(kept, "%s 保留用具身份" % row.id)
		if kept != null:
			var definition: ItemDefinition = s.definitions.get_definition(kept.definition_id)
			assert_eq(kept.durability, definition.max_durability, "%s 用具不损耗" % row.id)
	if row.id == &"r_boil":
		var pot := s.supplies.inventory.get_item(&"pack", context.pot)
		assert_eq(pot.liquid_definition_id, &"clean_water")
		assert_eq(pot.liquid_volume_l, 1.0)
	elif row.output == &"":
		var target := s.supplies.inventory.get_item(&"pack", context.target)
		var definition: ItemDefinition = s.definitions.get_definition(target.definition_id)
		assert_eq(target.durability, definition.max_durability * 0.75, "%s 修理+50%%" % row.id)
		assert_eq(counts.get(target.definition_id, 0), before.get(target.definition_id, 0))
	else:
		assert_eq(
			counts.get(row.output, 0), before.get(row.output, 0) + row.quantity, "%s 产量" % row.id
		)
		var definition: ItemDefinition = s.definitions.get_definition(row.output)
		for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
			if item.definition_id == row.output:
				assert_eq(item.durability, definition.max_durability, "%s 成品耐久" % row.id)
	if MATRIX.WATER_COST.has(row.id):
		assert_eq(
			s.supplies.inventory.get_item(&"pack", context.pot).liquid_volume_l,
			1.0 - MATRIX.WATER_COST[row.id],
			"%s 实际耗水" % row.id
		)


func test_each_recipe_pays_design_cost_cancels_and_resumes_once(
	row: Dictionary = use_parameters(MATRIX.rows())
) -> void:
	var context := _prepare(row)
	var app: Node = context.app
	var s: GameSession = app.active_session
	var recipe: RecipeDefinition = s.definitions.get_definition(row.id)
	assert_eq(recipe.materials, row.materials, "%s 设计材料" % row.id)
	assert_eq(recipe.output_definition_id, row.output, "%s 设计产物" % row.id)
	assert_eq(recipe.output_quantity, row.quantity, "%s 设计产量" % row.id)
	assert_eq(recipe.duration_game_minutes, row.minutes, "%s 设计时长" % row.id)
	assert_eq(recipe.output_volume_l, 1.0 if row.id == &"r_boil" else 0.0)
	assert_eq(recipe.restores_durability, row.output == &"")
	_check_conditions(s, row, context)
	var resources := _resources(s)
	var before := _counts(s)
	var started := _start_recipe(s, row, context)
	assert_true(started.ok, "%s 启动: %s" % [row.id, started.code])
	if not started.ok:
		return
	assert_eq(s.supplies.active.total_duration, row.minutes, "%s 动作时长" % row.id)
	assert_eq(s.supplies.active.clock_unit, &"game_minutes")
	assert_eq(_resources(s), resources, "%s 启动只预留" % row.id)
	s.advance_simulation(row.minutes * 0.5 * SECONDS_PER_MINUTE)
	s.supplies.cancel()
	assert_null(s.supplies.active)
	assert_eq(_resources(s), resources, "%s 取消保留材料、水、工具" % row.id)
	assert_eq(s.supplies.crafting.ingredient_counts(&""), before, "%s 取消解除全部预留" % row.id)
	started = _start_recipe(s, row, context)
	assert_true(started.ok, "%s 取消后重启: %s" % [row.id, started.code])
	if not started.ok:
		return
	var action_id := s.supplies.active.action_id
	s.advance_simulation(row.minutes * 0.5 * SECONDS_PER_MINUTE)
	assert_true(app.save_game("quick").ok, "%s 临时盘保存" % row.id)
	var repository: SaveRepository = app.saves
	assert_true(
		FileAccess.file_exists(repository.slot_path(app.profile, "quick")), "%s 磁盘快存存在" % row.id
	)
	var saved := repository.read_slot(app.profile, "quick")
	assert_true(saved.ok, "%s 磁盘快存可读: %s" % [row.id, saved.code])
	if not saved.ok:
		return
	assert_eq(saved.state.active, String(action_id), "%s 磁盘动作身份" % row.id)
	var saved_action: Dictionary = {}
	for action: Dictionary in saved.state.supplies.actions:
		if action.action_id == String(action_id):
			saved_action = action
			break
	assert_false(saved_action.is_empty(), "%s 磁盘保留进行中动作" % row.id)
	if saved_action.is_empty():
		return
	assert_almost_eq(saved_action.remaining_duration, row.minutes * 0.5, 0.00001)
	s.supplies.cancel()
	assert_null(s.supplies.active, "%s 加载前取消内存动作" % row.id)
	var loaded: OperationResult = app.load_game("quick")
	assert_true(loaded.ok, "%s 中途恢复: %s" % [row.id, loaded.code])
	if not loaded.ok:
		return
	assert_not_same(app.active_session, s, "%s 加载创建新会话" % row.id)
	s = app.active_session
	s.set_process(false)
	await wait_process_frames(2)
	assert_not_null(s.supplies.active, "%s 恢复进行中动作" % row.id)
	if s.supplies.active == null:
		return
	assert_eq(s.supplies.active.action_id, action_id, "%s 恢复动作身份" % row.id)
	assert_almost_eq(s.supplies.active.remaining_duration, row.minutes * 0.5, 0.00001)
	s.advance_simulation((s.supplies.active.remaining_duration - 0.1) * SECONDS_PER_MINUTE)
	assert_not_null(s.supplies.active, "%s 不得提前结算" % row.id)
	assert_eq(_resources(s), resources, "%s 完成前不扣料/发奖" % row.id)
	s.advance_simulation(0.1 * SECONDS_PER_MINUTE + 0.00001)
	assert_null(s.supplies.active, "%s 到时完成" % row.id)
	_check_output(s, row, context, before)
	var completed := _resources(s)
	assert_true(s.supplies.locks.complete(action_id).ok)
	s.advance_simulation(SECONDS_PER_MINUTE)
	assert_eq(_resources(s), completed, "%s 重复完成不重复扣料/产出" % row.id)


func test_catalog_partition_has_no_unexecuted_ordinary_recipe() -> void:
	var ids: Array[StringName] = []
	for row: Dictionary in MATRIX.rows():
		assert_false(ids.has(row.id), "%s 不重复" % row.id)
		ids.append(row.id)
	assert_eq(ids.size(), 33)
	var catalog: ContentCatalog = load("res://data/catalog.tres")
	var actual: Array[StringName] = []
	for definition: Resource in catalog.definitions:
		if definition is RecipeDefinition:
			actual.append(definition.definition_id)
	var expected := ids.duplicate()
	expected.append_array(MATRIX.FACILITY.keys())
	actual.sort()
	expected.sort()
	assert_eq(actual, expected, "新增/移除配方必须明确归入个人执行矩阵或设施路由")
	assert_eq(SmokerState.RECIPES, [&"r_smoke_fish", &"r_smoke_meat"])
	assert_eq(KilnState.RECIPES, [&"r_charcoal", &"r_refine"])
	for id: StringName in MATRIX.FACILITY_LIQUID:
		assert_null(catalog_definition(catalog, id), "%s 属于设施液体生产" % id)
		assert_not_null(catalog_definition(catalog, MATRIX.FACILITY_LIQUID[id]))


func test_workbench_and_repair_bench_cannot_substitute_for_each_other(
	id: StringName = use_parameters([&"r_cloth", &"r_battery"])
) -> void:
	for row: Dictionary in MATRIX.rows():
		if row.id != id:
			continue
		row.station = &"b_repair_bench" if id == &"r_cloth" else &"b_workbench"
		var context := _prepare(row)
		var s: GameSession = context.app.active_session
		if id == &"r_battery":
			s.expedition.read_note(&"note_z08_a")
		_expect_rejection(s, row, context, &"requires_bench")


func catalog_definition(catalog: ContentCatalog, id: StringName) -> Resource:
	for definition: Resource in catalog.definitions:
		if definition.definition_id == id:
			return definition
	return null

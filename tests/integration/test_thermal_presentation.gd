extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const ORIGIN := Vector2i(250, 412)


func _start() -> GameSession:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app.active_session


func _stock(s: GameSession, container: StringName, kind: StringName, amount: int) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = kind
	stack.quantity = amount
	var definition: ItemDefinition = s.definitions.get_definition(kind)
	if definition.shelf_life_game_minutes > 0.0:
		stack.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
	var result := s.supplies.inventory.add(container, stack)
	assert_true(result.ok, String(result.code))
	return stack.instance_id


func _build(s: GameSession, kind: StringName) -> BuildingState:
	var definition: BuildingDefinition = s.definitions.get_definition(kind)
	if definition.required_plan != &"":
		s.expedition.read_note(definition.required_plan)
	for material: StringName in definition.materials:
		_stock(s, &"pack", material, definition.materials[material])
	var area := PlacementRules.footprint(definition, ORIGIN, 0)
	s.player.position = s.grid.cell_to_world(PlacementRules.entrance(area, 0, definition))
	var started := s.start_building(kind, ORIGIN, 0)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return null
	var id := s.supplies.active.target_instance_id
	s.advance_simulation(definition.duration_game_minutes * 1.5)
	return s.buildings.facilities[id]


func _art(s: GameSession, facility: BuildingState) -> Sprite2D:
	return s._island.get_node("Objects/" + String(facility.instance_id) + "/Visual")


func test_thermal_art_keeps_original_materials_geometry_and_pixel_scale() -> void:
	var s := _start()
	for row: Array in [
		[&"b_kiln", Vector2i(2, 2), Vector2(160, 40), {&"stone": 16, &"clay": 6, &"scrap": 2}],
		[
			&"b_distiller",
			Vector2i(2, 1),
			Vector2(192, 32),
			{&"scrap": 8, &"stone": 6, &"copper_wire": 2}
		],
		[&"b_smoker", Vector2i(2, 1), Vector2(192, 32), {&"wood": 8, &"stone": 4, &"rope": 2}]
	]:
		var definition: BuildingDefinition = s.definitions.get_definition(row[0])
		assert_eq(definition.footprint, row[1])
		assert_eq(definition.texture.get_size(), row[2])
		assert_eq(definition.materials, row[3])
		assert_eq(definition.visual_frames, 4)
		var art := Sprite2D.new()
		for facing: int in 4:
			WorldView.orient_building(art, definition, facing)
			assert_eq(art.scale, Vector2.ONE)
			assert_true(art.centered)
			assert_eq(art.position, Vector2.ZERO)
			assert_almost_eq(art.rotation, -facing * PI / 2.0, 0.000001)
		art.free()


func test_solid_production_frames_follow_start_output_cancel_collect_and_restore(
	kind: StringName = use_parameters([&"b_kiln", &"b_smoker"])
) -> void:
	var s := _start()
	var facility := _build(s, kind)
	if facility == null:
		return
	var kiln := kind == &"b_kiln"
	var machine: Variant = facility.kiln if kiln else facility.smoker
	var art := _art(s, facility)
	assert_eq(art.frame, 0)
	s.player.position = s.world_state.entities.get_entity(facility.instance_id).position
	assert_true(s.inspect_target(facility.instance_id).ok)
	assert_true(s._camp.visible)
	var costs := {&"wood": 12} if kiln else {&"raw_fish": 4, &"salt": 2, &"wood": 4}
	for material: StringName in costs:
		_stock(s, machine.input_id, material, costs[material])
	if kiln:
		assert_true(machine.start(&"r_charcoal").ok)
	else:
		assert_true(machine.enqueue(&"r_smoke_fish").ok)
	assert_eq(art.frame, 1, "真实开始后有火烟，不能等下一次UI操作才刷新")
	var preview: AtlasTexture = s._camp.get_node("%Preview").texture
	assert_eq(preview.region.position.x, art.texture.get_width() / 4.0)
	assert_true(machine.advance(120.0 if kiln else 60.0).ok)
	assert_eq(art.frame, 3, "完成后冷机待取")
	preview = s._camp.get_node("%Preview").texture
	assert_eq(preview.region.position.x, art.texture.get_width() * 3.0 / 4.0)
	if kiln:
		assert_true(machine.start(&"r_charcoal").ok)
	else:
		assert_true(machine.enqueue(&"r_smoke_fish").ok)
	assert_eq(art.frame, 2, "新批工作与既有产出可以同时显示")
	var snapshot: Dictionary = SnapshotCodec.json_copy(SessionRestorer.capture(s))
	for query: int in 10:
		assert_eq(WorldView.facility_frame(facility), 2)
	assert_eq(SnapshotCodec.json_copy(SessionRestorer.capture(s)), snapshot, "绘制查询不结算或推进时间")
	var restored := _start()
	assert_true(SessionRestorer.restore(restored, snapshot).ok)
	var again: BuildingState = restored.buildings.facilities[facility.instance_id]
	var again_art := _art(restored, again)
	assert_eq(again_art.frame, 2, "中途读档首个设施画面即读取正式状态")
	var again_machine: Variant = again.kiln if kiln else again.smoker
	if kiln:
		assert_true(again_machine.cancel().ok)
	else:
		assert_true(again_machine.cancel(0).ok)
	assert_eq(again_art.frame, 3)
	var output: ItemStack = (
		restored.supplies.inventory.get_inventory(again_machine.output_id).stacks[0]
	)
	assert_true(again_machine.collect(output.instance_id, output.quantity).ok)
	assert_eq(again_art.frame, 0)
	assert_true(restored.buildings.damage(again.instance_id, again.health).ok)
	assert_eq(again_art.hframes, 1)
	assert_eq(again_art.frame, 0, "残骸不恢复成完整设施工况")


func test_zero_remaining_full_output_stops_flames_and_does_not_repeat_notifications(
	kind: StringName = use_parameters([&"b_kiln", &"b_smoker"])
) -> void:
	var s := _start()
	var facility := _build(s, kind)
	if facility == null:
		return
	var kiln := kind == &"b_kiln"
	var machine: Variant = facility.kiln if kiln else facility.smoker
	var costs := {&"wood": 6} if kiln else {&"raw_fish": 2, &"salt": 1, &"wood": 2}
	for material: StringName in costs:
		_stock(s, machine.input_id, material, costs[material])
	var blocker := &"scrap" if kiln else &"smoked_meat"
	var limit: int = s.definitions.get_definition(blocker).stack_limit
	for slot: int in 10:
		_stock(s, machine.output_id, blocker, limit)
	if kiln:
		assert_true(machine.start(&"r_charcoal").ok)
	else:
		assert_true(machine.enqueue(&"r_smoke_fish").ok)
	assert_eq(_art(s, facility).frame, 2)
	watch_signals(machine)
	assert_eq(machine.advance(120.0 if kiln else 60.0).code, &"no_capacity")
	assert_eq(_art(s, facility).frame, 3, "产出满且余时为零不能继续冒工作烟")
	assert_signal_emit_count(machine, "contents_changed", 1)
	assert_eq(machine.advance(10.0).code, &"no_capacity")
	assert_signal_emit_count(machine, "contents_changed", 1, "持续等待不逐帧重复刷新")
	var snapshot: Dictionary = SnapshotCodec.json_copy(SessionRestorer.capture(s))
	var restored := _start()
	assert_true(SessionRestorer.restore(restored, snapshot).ok)
	assert_eq(_art(restored, restored.buildings.facilities[facility.instance_id]).frame, 3)


func test_distiller_waiting_flag_does_not_fake_work_and_draw_updates_receiver() -> void:
	var s := _start()
	var facility := _build(s, &"b_distiller")
	if facility == null:
		return
	var machine := facility.distiller
	var art := _art(s, facility)
	assert_eq(art.frame, 0)
	var pot := _stock(s, &"pack", &"clay_pot", 1)
	_stock(s, &"pack", &"charcoal", 2)
	assert_true(s.supplies.liquids.fill(pot, &"sea_water", 2.0).ok)
	assert_true(machine.pour(pot, 2.0, s.supplies.locks).ok)
	assert_true(machine.add_fuel(2, s.supplies.inventory, s.supplies.locks).ok)
	assert_true(machine.start().ok)
	assert_eq(art.frame, 1)
	machine.advance(10.0)
	assert_true(machine.running)
	assert_eq(machine.remaining, 0.0)
	assert_eq(art.frame, 3, "仍开机但海水不足时炉火与蒸汽应停，已有清水仍可辨")
	assert_true(s.supplies.liquids.fill(pot, &"sea_water", 2.0).ok)
	assert_true(machine.pour(pot, 2.0, s.supplies.locks).ok)
	machine.advance(1.0)
	assert_eq(art.frame, 2, "普通下一步重启批次，与清水可取组合")
	assert_true(machine.stop().ok)
	assert_eq(art.frame, 3)
	assert_true(machine.draw(pot, 1.0, s.supplies.inventory, s.supplies.liquids).ok)
	assert_eq(art.frame, 0)
	assert_eq(machine.output_l, 0.0)
	assert_eq(s.supplies.inventory.get_item(&"pack", pot).liquid_definition_id, &"clean_water")

extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	return app


func _supports_batches(session: Node) -> bool:
	for method: Dictionary in session.get_method_list():
		if method.name == "start_crafting":
			var supported: bool = method.args.size() == 4
			assert_true(supported, "制作入口应接收玩家选择的批次数量")
			return supported
	return false


func test_three_batches_reserve_total_materials_cancel_and_finish_once() -> void:
	var app := _start()
	var s: Node = app.active_session
	if not _supports_batches(s):
		return
	var gather: WorldEntityState = s.world_state.entities.get_entity(&"coast_fiber_01")
	s.player.position = gather.position
	assert_true(s.inspect_target(gather.instance_id).ok)
	var inv: InventoryService = s.supplies.inventory
	var before: int = inv.get_item(&"pack", &"coast_fiber_01").quantity
	s.player.position = s.world_state.entities.get_entity(&"coast_stone_01").position
	assert_true(s.inspect_target(&"coast_stone_01").ok)
	s.open_crafting()
	assert_true(s.callv("start_crafting", [&"r_stone_knife", &"", &"", 3]).ok)
	var cost: int = s.definitions.get_definition(&"r_stone_knife").materials[&"fiber"] * 3
	assert_eq(inv.available_quantity(&"pack", &"coast_fiber_01"), before - cost)
	s.supplies.cancel()
	assert_eq(inv.available_quantity(&"pack", &"coast_fiber_01"), before)
	s.open_crafting()
	assert_true(s.callv("start_crafting", [&"r_stone_knife", &"", &"", 3]).ok)
	var duration: float = s.definitions.get_definition(&"r_stone_knife").duration_game_minutes * 3
	s.advance_simulation(duration * 1.5)
	assert_eq(inv.get_item(&"pack", &"coast_fiber_01").quantity, before - cost)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"stone_knife", 0), 3)
	s.advance_simulation(10.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"stone_knife", 0), 3)


func test_batch_midpoint_resumes_and_forged_count_preserves_live_session() -> void:
	var app := _start()
	var s: Node = app.active_session
	if not _supports_batches(s):
		return
	s.player.position = s.world_state.entities.get_entity(&"coast_fiber_01").position
	assert_true(s.inspect_target(&"coast_fiber_01").ok)
	s.open_crafting()
	assert_true(s.callv("start_crafting", [&"r_rope", &"", &"", 2]).ok)
	s.advance_simulation(1.5)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	await wait_process_frames(2)
	s = app.active_session
	s.set_process(false)
	var saved := SessionRestorer.capture(s)
	var action: Dictionary = saved.supplies.actions[0]
	assert_eq(action.parameters.batches, 2.0)
	var forged := saved.duplicate(true)
	forged.supplies.actions[0].parameters.batches = 3
	assert_true(app.saves.write_slot(1, "manual_1", forged).ok)
	assert_false(app.load_game("manual_1").ok)
	assert_same(app.active_session, s)
	s.advance_simulation(100.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"rope", 0), 2)


func test_invalid_or_unaffordable_batch_keeps_all_materials() -> void:
	var app := _start()
	var s: Node = app.active_session
	if not _supports_batches(s):
		return
	s.open_crafting()
	var before: Dictionary = s.supplies.locks.to_snapshot()
	for count: int in [0, -1, 100]:
		assert_false(s.callv("start_crafting", [&"r_rope", &"", &"", count]).ok)
		assert_eq(s.supplies.locks.to_snapshot(), before)
	assert_false(s.callv("start_crafting", [&"r_rope", &"", &"", 3]).ok)
	assert_eq(s.supplies.locks.to_snapshot(), before)


func test_each_lantern_keeps_paid_initial_fuel_after_batch_resume() -> void:
	var app := _start()
	var s: Node = app.active_session
	for row: Array in [[&"wood", 10], [&"stone", 4], [&"rope", 2]]:
		assert_true(
			(
				s
				. supplies
				. inventory
				. add(&"pack", F.stack(StringName("build_" + row[0]), row[0], row[1]))
				. ok
			)
		)
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(&"b_workbench", Vector2i(250, 413), 0).ok)
	s.advance_simulation(31.0)
	var bench: StringName = s.buildings.facilities.keys()[0]
	var recipe: RecipeDefinition = s.definitions.get_definition(&"r_lantern")
	for id: StringName in recipe.materials:
		assert_true(
			(
				s
				. supplies
				. inventory
				. add(&"pack", F.stack(StringName("batch_" + id), id, recipe.materials[id] * 2))
				. ok
			)
		)
	assert_true(s.inspect_target(bench).ok)
	assert_true(s.start_crafting(&"r_lantern", &"", &"", 2).ok)
	s.advance_simulation(10.0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	await wait_process_frames(2)
	s = app.active_session
	s.set_process(false)
	s.advance_simulation(35.0)
	var count := 0
	for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if item.definition_id == &"lantern":
			count += 1
			assert_eq(s.supplies.lights.fuel(item.instance_id), 360.0)
	assert_eq(count, 2)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"charcoal", 0), 0)
	assert_true(app.save_game("quick").ok)
	assert_true(app.load_game("quick").ok)
	await wait_process_frames(2)
	for item: ItemStack in app.active_session.supplies.inventory.get_inventory(&"pack").stacks:
		if item.definition_id == &"lantern":
			assert_eq(app.active_session.supplies.lights.fuel(item.instance_id), 360.0)

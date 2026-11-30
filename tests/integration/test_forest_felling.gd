extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var s: Node = app.active_session
	s.set_process(false)
	return s


func _visit(s: Node, id: StringName) -> OperationResult:
	s.player.position = s.world_state.entities.get_entity(id).position
	return s.inspect_target(id)


func _craft_axe(s: Node) -> void:
	for id: StringName in [&"coast_wood_01", &"coast_fiber_01", &"coast_stone_01"]:
		assert_true(_visit(s, id).ok)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_stone_axe").ok)
	s.advance_simulation(12)


func _axe(inv: InventoryService) -> ItemStack:
	for stack: ItemStack in inv.get_inventory(&"pack").stacks:
		if stack.definition_id == &"stone_axe":
			return stack
	return null


func test_forest_axe_produces_wood_and_resin_and_regrows_after_three_days() -> void:
	var s := _start()
	var trees: Array[WorldEntityState] = []
	for e: WorldEntityState in s.world_state.entities.get_all():
		if e.kind == &"tree" and e.position.distance_to(Vector2(3080, 5256)) < 16 * 36:
			trees.append(e)
	assert_gte(trees.size(), 12, "棕榈林至少十二棵可伐木")
	if trees.is_empty():
		return
	var tree := trees[0]
	s.player.position = tree.position + Vector2(66, 24)
	s._process(0.0)
	assert_string_contains(s.get_node("%Slice").text, "棕榈林")
	assert_false(s.get_node("%Prompt").text.contains("救生袋"), "林中空地提示应随探索场景变化")
	assert_eq(_visit(s, tree.instance_id).code, &"needs_axe")
	_craft_axe(s)
	var inv: InventoryService = s.supplies.inventory
	assert_true(_visit(s, tree.instance_id).ok)
	s.advance_simulation(1.5)
	s.player.position += Vector2.RIGHT
	s.advance_simulation(0.1)
	assert_null(s.supplies.active)
	assert_false(tree.depleted)
	assert_eq(_axe(inv).durability, 60.0)
	assert_true(_visit(s, tree.instance_id).ok)
	s.advance_simulation(6.0)
	assert_true(tree.depleted)
	assert_almost_eq(tree.regrow_at - s.world_clock.game_minutes, 4320.0, 0.01)
	assert_eq(inv.get_item(&"pack", &"coast_wood_01").quantity, 12)
	assert_eq(_axe(inv).durability, 59.0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"resin", 0), 1)
	assert_eq(_visit(s, tree.instance_id).code, &"depleted")
	var restored := WorldState.new()
	assert_true(
		restored.restore_snapshot(JSON.parse_string(JSON.stringify(s.world_state.to_snapshot()))).ok
	)
	var saved := restored.entities.get_entity(tree.instance_id)
	assert_almost_eq(saved.regrow_at, tree.regrow_at, 0.00001)
	restored.regrow_due(saved.regrow_at - 0.01)
	assert_true(saved.depleted)
	restored.regrow_due(saved.regrow_at)
	assert_false(saved.depleted)


func test_full_pack_or_building_over_a_stump_preserves_tree_state() -> void:
	var s := _start()
	var tree: WorldEntityState = s.world_state.entities.get_entity(&"palm_tree_01")
	assert_not_null(tree)
	if tree == null:
		return
	_craft_axe(s)
	var inv: InventoryService = s.supplies.inventory
	# Wood can merge into an existing slot, but resin needs another one.
	var snapshot := inv.to_snapshot()
	for box: Dictionary in snapshot.inventories:
		if box.container_id == "pack":
			box.slot_limit = box.stacks.size()
	assert_true(inv.restore(snapshot).ok)
	var before := inv.to_snapshot()
	assert_eq(_visit(s, tree.instance_id).code, &"no_capacity")
	assert_eq(inv.to_snapshot(), before)
	assert_false(tree.depleted)
	var whistle := inv.get_item(&"pack", &"start_whistle")
	assert_true(inv.remove(&"pack", whistle.instance_id, 1).ok)
	assert_true(_visit(s, tree.instance_id).ok)
	assert_true(inv.add(&"pack", whistle).ok)
	s.advance_simulation(6.0)
	assert_false(tree.depleted)
	assert_eq(_axe(inv).durability, 60.0)
	assert_eq(inv.get_item(&"pack", &"coast_wood_01").quantity, 6)
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"resin", 0), 0)
	assert_true(inv.remove(&"pack", whistle.instance_id, 1).ok)
	assert_true(_visit(s, tree.instance_id).ok)
	s.advance_simulation(6.0)
	var stone: WorldEntityState = s.world_state.entities.get_entity(&"coast_stone_01")
	s.world_clock.game_minutes = stone.regrow_at
	s.advance_simulation(1.5)
	assert_true(_visit(s, stone.instance_id).ok)
	var site: Vector2i = s.grid.world_to_cell(tree.position)
	s.player.position = s.grid.cell_to_world(site + Vector2i.DOWN)
	var built: OperationResult = s.start_building(&"b_firepit", site, 0)
	assert_true(built.ok, String(built.code))
	s.advance_simulation(7.5)
	s.world_clock.game_minutes = tree.regrow_at
	s.advance_simulation(1.5)
	assert_true(tree.depleted, "营地占用的树桩不能重新长出树")

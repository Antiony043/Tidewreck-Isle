extends GutTest

const Fixture := preload("res://tests/fixtures/inventory_fixture.gd")
const WorldFixture := preload("res://tests/fixtures/world_fixture.gd")
const Island := preload("res://data/world/island_layout.tres")
const Items := preload("res://src/session/ground_items.gd")
var session: GameSession


func before_each() -> void:
	session = GameSession.new()
	session.definitions = Fixture.registry()
	session.survival_system = SurvivalSystem.new(session.survival_state, session.survival_rules)
	session.injury_service = InjuryService.new(session.survival_state)
	session.supplies = SupplyActions.new(
		session.definitions, session.survival_system, session.injury_service, session.world_state
	)
	assert_true(session.supplies.inventory.register_inventory(Fixture.container(&"pack")).ok)
	assert_true(session.grid.initialize(WorldFixture.layout()).ok)
	session.player = PlayerController.new()
	session.add_child(session.player)
	session.player.position = session.grid.cell_to_world(Vector2i(6, 10))
	session._inventory_panel = InventoryPanel.new()
	session.add_child(session._inventory_panel)
	session.interaction.grid = session.grid
	session.interaction.world_state = session.world_state
	session.interaction.player = session.player


func after_each() -> void:
	session.free()


func _items() -> GroundItems:
	var items := Items.new()
	add_child_autofree(items)
	assert_true(items.attach(session).ok)
	return items


func _drop(items, id: StringName, kind: StringName, quantity: int = 1) -> StringName:
	assert_true(session.supplies.inventory.add(&"pack", Fixture.stack(id, kind, quantity)).ok)
	var result: OperationResult = items.drop_from_pack(id, quantity)
	assert_true(result.ok)
	return result.changed_ids[0] if result.ok else &""


func test_exact_drop_preserves_reserved_original_and_rejects_without_empty_leaks() -> void:
	var items = _items()
	var inventory := session.supplies.inventory
	assert_true(inventory.add(&"pack", Fixture.stack(&"wood_stack", &"wood", 10)).ok)
	var action := PersonalActionState.new(&"craft", &"player_1", &"recipe", 4.0)
	assert_true(
		(
			session
			. supplies
			. locks
			. start(
				action,
				[
					{
						"action_id": String(action.action_id),
						"material_instance_id": "wood_stack",
						"source_container_id": "pack",
						"quantity": 4
					}
				]
			)
			. ok
		)
	)
	var before := session.supplies.locks.to_snapshot()
	assert_eq(items.drop_from_pack(&"wood_stack", 7).code, &"reserved_items")
	assert_eq(session.supplies.locks.to_snapshot(), before)
	assert_eq(items.references().size(), 0)
	var result: OperationResult = items.drop_from_pack(&"wood_stack", 6)
	assert_true(result.ok)
	if not result.ok:
		return
	var bag: StringName = result.changed_ids[0]
	assert_eq(inventory.get_item(&"pack", &"wood_stack").quantity, 4)
	assert_eq(inventory.available_quantity(&"pack", &"wood_stack"), 0)
	var moved := inventory.get_inventory(bag).stacks[0]
	assert_ne(moved.instance_id, &"wood_stack")
	assert_eq(moved.quantity, 6)
	assert_eq(items.references()[0].position, session.player.position)
	assert_eq(items.references()[0].kind, &"ground_bag")
	assert_true(items.references()[0].opened)
	assert_false(items.references()[0].depleted)
	assert_eq(items.references()[0].regrow_at, -1.0)
	assert_eq(inventory.get_inventory(bag).slot_limit, 24)
	assert_eq(inventory.get_inventory(bag).soft_weight_limit_kg, 0.0)
	assert_eq(items.get_child_count(), 1, "真实世界袋图已建立")
	assert_true(session.grid.is_walkable(session.grid.world_to_cell(session.player.position)))


func test_closed_paused_dead_blocked_foot_and_invalid_quantity_keep_inventory_unchanged() -> void:
	var items = _items()
	assert_true(session.supplies.inventory.add(&"pack", Fixture.stack(&"wood", &"wood", 3)).ok)
	var before := session.supplies.inventory.to_snapshot()
	session._inventory_panel.hide()
	assert_eq(items.drop_from_pack(&"wood", 1).code, &"input_blocked")
	session._inventory_panel.show()
	session.manual_paused = true
	assert_eq(items.drop_from_pack(&"wood", 1).code, &"input_blocked")
	session.manual_paused = false
	session.focus_paused = true
	assert_eq(items.drop_from_pack(&"wood", 1).code, &"input_blocked")
	session.focus_paused = false
	session.survival_state.health = 0
	assert_eq(items.drop_from_pack(&"wood", 1).code, &"input_blocked")
	session.survival_state.health = 100
	assert_eq(items.drop_from_pack(&"wood", 0).code, &"invalid_quantity")
	assert_eq(items.drop_from_pack(&"wood", 4).code, &"insufficient_items")
	session.player.position = session.grid.cell_to_world(Vector2i(8, 10))
	assert_eq(items.drop_from_pack(&"wood", 1).code, &"blocked_position")
	assert_eq(session.supplies.inventory.to_snapshot(), before)
	assert_eq(items.to_snapshot(), [])
	assert_eq(session.world_state.entities.get_all().size(), 0)


func test_equipped_item_rejected_and_unequipped_whole_stack_keeps_identity() -> void:
	var items = _items()
	var definition := ItemDefinition.new()
	definition.definition_id = &"test_coat"
	definition.equipment_slot = &"body"
	assert_true(session.definitions.register(definition).ok)
	assert_true(session.supplies.inventory.add(&"pack", Fixture.stack(&"coat", &"test_coat")).ok)
	assert_true(session.supplies.equipment.toggle(&"coat").ok)
	assert_eq(items.drop_from_pack(&"coat", 1).code, &"equipped_item")
	assert_eq(items.references().size(), 0)
	assert_true(session.supplies.equipment.toggle(&"coat").ok)
	var result: OperationResult = items.drop_from_pack(&"coat", 1)
	assert_true(result.ok)
	assert_eq(
		session.supplies.inventory.get_inventory(result.changed_ids[0]).stacks[0].instance_id,
		&"coat"
	)


func test_liquid_durability_origins_and_food_decay_keep_inventory_owner_rules() -> void:
	var items = _items()
	for stack: ItemStack in [
		Fixture.stack(&"water", &"vessel"),
		Fixture.stack(&"knife", &"knife"),
		Fixture.stack(&"food", &"food", 2)
	]:
		if stack.instance_id == &"water":
			stack.liquid_definition_id = &"clean_water"
			stack.liquid_volume_l = 0.5
		stack.origin_definition_ids = [stack.definition_id]
		assert_true(session.supplies.inventory.add(&"pack", stack).ok)
		var result: OperationResult = items.drop_from_pack(stack.instance_id, stack.quantity)
		assert_true(result.ok)
		assert_eq(
			session.supplies.inventory.get_inventory(result.changed_ids[0]).stacks[0].to_snapshot(),
			stack.to_snapshot()
		)
	session.supplies.decay.advance(7.0)
	for entity: WorldEntityState in items.references():
		var stack := session.supplies.inventory.get_inventory(entity.instance_id).stacks[0]
		if stack.instance_id == &"food":
			assert_eq(stack.freshness_remaining_game_minutes, 93.0)


func test_merge_only_what_fits_into_full_target_and_preserves_reservations_and_dates() -> void:
	var items = _items()
	var source := _drop(items, &"source_wood", &"wood", 5)
	var target := _drop(items, &"target_wood", &"wood", 19)
	for index: int in 23:
		assert_true(
			(
				session
				. supplies
				. inventory
				. add(target, Fixture.stack(StringName("knife_%d" % index), &"knife"))
				. ok
			)
		)
	var action := PersonalActionState.new(&"craft", &"player_1", &"recipe", 4.0)
	assert_true(
		(
			session
			. supplies
			. locks
			. start(
				action,
				[
					{
						"action_id": String(action.action_id),
						"material_instance_id": "source_wood",
						"source_container_id": String(source),
						"quantity": 1
					}
				]
			)
			. ok
		)
	)
	var dates: Array = items.to_snapshot()
	var result: OperationResult = items.merge_available(source, target)
	assert_true(result.ok)
	assert_eq(result.code, &"partial_transfer")
	assert_eq(session.supplies.inventory.get_item(target, &"target_wood").quantity, 20)
	assert_eq(session.supplies.inventory.get_item(source, &"source_wood").quantity, 4)
	assert_eq(session.supplies.inventory.available_quantity(source, &"source_wood"), 3)
	assert_eq(items.to_snapshot(), dates)
	var before := session.supplies.locks.to_snapshot()
	assert_eq(items.merge_available(source, target).code, &"no_capacity")
	assert_eq(session.supplies.locks.to_snapshot(), before)
	assert_eq(items.references().size(), 2)


func test_empty_bag_reclaim_respects_live_action_then_ignores_cancelled_history() -> void:
	var items = _items()
	var bag := _drop(items, &"wood", &"wood")
	var sprite: Node = items.get_child(0)
	assert_true(session.supplies.inventory.transfer_all(bag, &"pack").ok)
	var action := PersonalActionState.new(&"craft", &"player_1", bag, 4.0)
	assert_true(session.supplies.locks.start(action, []).ok)
	session.supplies.active = action
	assert_false(items.reclaim_empty(bag), "空袋仍被正式未完成动作引用")
	assert_not_null(session.world_state.entities.get_entity(bag))
	session.supplies.cancel()
	assert_true(items.reclaim_empty(bag), "取消后残留动作历史不应永远扣留空袋")
	assert_false(is_instance_valid(sprite), "已回收的自有Sprite同步释放，无脱离树的临时孤儿")
	assert_null(session.supplies.inventory.get_inventory(bag))
	assert_null(session.world_state.entities.get_entity(bag))
	assert_eq(items.get_child_count(), 0)
	assert_false(items.reclaim_empty(bag))
	assert_eq(session.supplies.inventory.get_item(&"pack", &"wood").quantity, 1)


func test_neighbor_choices_require_both_reachable_and_bag_distance_at_most_two_metres() -> void:
	var items = _items()
	var target := _drop(items, &"target", &"wood")
	session.player.position = session.grid.cell_to_world(Vector2i(7, 10))
	var close := _drop(items, &"close", &"wood")
	var choices: Array = items.nearby_entries(target)
	assert_eq(choices.size(), 1)
	assert_eq(choices[0].id, close)
	assert_eq(choices[0].slots, 1)
	assert_eq(choices[0].distance_m, 1.0)
	session.player.position = session.grid.cell_to_world(Vector2i(9, 10))
	var hidden := _drop(items, &"hidden", &"wood")
	session.player.position = session.grid.cell_to_world(Vector2i(7, 10))
	assert_eq(items.merge_available(close, hidden).code, &"occluded")
	assert_eq(items.nearby_entries(close).size(), 1)
	session.player.position = session.grid.cell_to_world(Vector2i(6, 10)) + Vector2(0, 41)
	assert_eq(items.nearby_entries(target), [])
	assert_eq(items.merge_available(close, target).code, &"out_of_range")


func test_marker_expiry_hides_only_marker_and_real_cave_spaces_stay_separate() -> void:
	var items = _items()
	var layout := Island
	assert_true(session.grid.initialize(layout).ok)
	session.player.position = session.grid.cell_to_world(layout.spawn_cell)
	_drop(items, &"surface", &"wood")
	for index: int in layout.caves.size():
		session.player.position = session.grid.cell_to_world(
			layout.caves[index].portals[0].inside_cell
		)
		_drop(items, StringName("cave_%d" % index), &"wood")
	var before := session.supplies.inventory.to_snapshot()
	var at := session.world_clock.game_minutes
	assert_eq(items.marker_entries(&"surface", at).size(), 1)
	for cave: Dictionary in layout.caves:
		var markers: Array = items.marker_entries(StringName(cave.id), at + 1439.999)
		assert_eq(markers.size(), 1)
		assert_eq(markers[0].cell, cave.portals[0].inside_cell)
		assert_eq(markers[0].title, "地面袋")
		assert_eq(items.marker_entries(StringName(cave.id), at + 1440.0), [])
	assert_eq(items.marker_entries(&"surface", at + 1440.0), [])
	assert_eq(items.references().size(), 3)
	assert_eq(session.supplies.inventory.to_snapshot(), before)


func test_restore_strict_metadata_preserves_existing_candidate_on_rejection() -> void:
	var items = _items()
	_drop(items, &"wood", &"wood")
	var original: Array = items.to_snapshot()
	assert_true(items.restore(original, session.world_clock.game_minutes).ok)
	for bad: Variant in [
		null, {}, [null], [{"id": "ground_bag_bad", "created_at": 0.0}], [original[0], original[0]]
	]:
		assert_false(items.restore(bad, session.world_clock.game_minutes).ok)
		assert_eq(items.to_snapshot(), original)
	for at: float in [-1.0, INF, NAN, session.world_clock.game_minutes + 1.0]:
		var bad := original.duplicate(true)
		bad[0].created_at = at
		assert_false(items.restore(bad, session.world_clock.game_minutes).ok)
		assert_eq(items.to_snapshot(), original)
	assert_false(items.restore([], session.world_clock.game_minutes).ok, "不能留下孤儿世界袋/库存")
	assert_true(items.validate_positions())
	session.grid.occupied[session.grid.world_to_cell(session.player.position)] = true
	assert_false(items.validate_positions())


func test_restore_accepts_expired_empty_bag_but_rejects_wrong_inventory_contract() -> void:
	var items = _items()
	var bag := _drop(items, &"wood", &"wood")
	assert_true(session.supplies.inventory.transfer_all(bag, &"pack").ok)
	var rows: Array = items.to_snapshot()
	assert_true(items.restore(rows, session.world_clock.game_minutes + 2000).ok)
	assert_eq(items.references().size(), 1)
	var encoded := session.supplies.inventory.to_snapshot()
	for inventory: Dictionary in encoded.inventories:
		if inventory.container_id == String(bag):
			inventory.slot_limit = 23
	assert_true(session.supplies.inventory.restore(encoded).ok)
	assert_false(items.restore(rows, session.world_clock.game_minutes + 2000).ok)
	assert_eq(items.to_snapshot(), rows)


func test_unequipped_torch_fuel_follows_original_item_into_bag_and_back() -> void:
	var items := _items()
	var definition := ItemDefinition.new()
	definition.definition_id = &"torch"
	definition.equipment_slot = &"light"
	assert_true(session.definitions.register(definition).ok)
	assert_true(session.supplies.inventory.add(&"pack", Fixture.stack(&"torch", &"torch")).ok)
	assert_true(session.supplies.equipment.toggle(&"torch").ok)
	assert_true(session.supplies.lights.toggle().ok)
	session.supplies.lights.advance(7.0, false)
	assert_eq(session.supplies.lights.fuel(&"torch"), 113.0)
	assert_eq(items.drop_from_pack(&"torch", 1).code, &"equipped_item")
	assert_true(session.supplies.equipment.toggle(&"torch").ok)
	session.supplies.lights.equipment_changed()
	var before := session.supplies.lights.to_snapshot()
	var result := items.drop_from_pack(&"torch", 1)
	assert_true(result.ok)
	assert_eq(session.supplies.lights.to_snapshot(), before)
	assert_true(session.supplies.inventory.transfer_all(result.changed_ids[0], &"pack").ok)
	assert_true(items.reclaim_empty(result.changed_ids[0]))
	assert_eq(session.supplies.lights.to_snapshot(), before)
	assert_eq(session.supplies.lights.fuel(&"torch"), 113.0)


func test_complete_merge_reclaims_only_empty_source_and_preserves_target_creation() -> void:
	var items := _items()
	var source := _drop(items, &"source", &"wood")
	session.world_clock.game_minutes += 1.0
	var target := _drop(items, &"target", &"wood")
	var target_record: Dictionary = items.to_snapshot()[1]
	var result := items.merge_available(source, target)
	assert_true(result.ok)
	assert_eq(result.code, &"ok")
	assert_eq(result.changed_ids[0], target)
	assert_null(session.supplies.inventory.get_inventory(source))
	assert_null(session.world_state.entities.get_entity(source))
	assert_eq(session.supplies.inventory.get_item(target, &"target").quantity, 2)
	assert_eq(items.to_snapshot(), [target_record])
	assert_eq(items.get_child_count(), 1)

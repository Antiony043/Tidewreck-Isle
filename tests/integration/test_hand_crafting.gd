extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var session: Node = app.active_session
	session.set_process(false)
	return session


func _gather(session: Node, id: StringName) -> void:
	session.player.position = session.world_state.entities.get_entity(id).position
	assert_true(session.inspect_target(id).ok)


func test_first_knife_from_collected_materials_cancels_pauses_and_settles_once() -> void:
	var session := _start()
	assert_true(session.has_method("start_crafting"), "采集后可从制作面板制作石刀")
	if not session.has_method("start_crafting"):
		return
	var inv: InventoryService = session.supplies.inventory
	_gather(session, &"coast_stone_01")
	_gather(session, &"coast_fiber_01")
	session.open_crafting()
	assert_true(session.start_crafting(&"r_stone_knife").ok)
	assert_eq(inv.available_quantity(&"pack", &"coast_stone_01"), 6)
	session.advance_simulation(3.0)
	session.player.position += Vector2.RIGHT
	session.advance_simulation(0.1)
	assert_eq(inv.available_quantity(&"pack", &"coast_stone_01"), 8)
	session.open_crafting()
	assert_true(session.start_crafting(&"r_stone_knife").ok)
	assert_false(session.start_crafting(&"r_stone_knife").ok)
	session.advance_simulation(3)
	session.set_paused(true)
	session.advance_simulation(90)
	assert_eq(inv.get_item(&"pack", &"coast_stone_01").quantity, 8)
	session.set_paused(false)
	session.advance_simulation(4.5)
	assert_eq(inv.get_item(&"pack", &"coast_stone_01").quantity, 6)
	assert_eq(inv.get_item(&"pack", &"coast_fiber_01").quantity, 7)
	session.advance_simulation(30)
	var count := 0
	for stack: ItemStack in inv.get_inventory(&"pack").stacks:
		if stack.definition_id == &"stone_knife":
			count += stack.quantity
			assert_eq(stack.durability, 40.0)
	assert_eq(count, 1)


func test_missing_material_or_full_output_keeps_every_stack_and_time() -> void:
	var session := _start()
	assert_true(session.has_method("start_crafting"))
	if not session.has_method("start_crafting"):
		return
	var inv: InventoryService = session.supplies.inventory
	session.open_crafting()
	var before: Dictionary = session.supplies.locks.to_snapshot()
	assert_eq(session.start_crafting(&"r_stone_knife").code, &"insufficient_items")
	assert_eq(session.supplies.locks.to_snapshot(), before)
	session.close_crafting()
	_gather(session, &"coast_stone_01")
	_gather(session, &"coast_fiber_01")
	for index: int in range(24 - inv.get_inventory(&"pack").stacks.size()):
		var filler := ItemStack.new()
		filler.definition_id = &"whistle"
		filler.instance_id = StringName("extra_%d" % index)
		assert_true(inv.add(&"pack", filler).ok)
	session.open_crafting()
	before = session.supplies.locks.to_snapshot()
	assert_eq(session.start_crafting(&"r_stone_knife").code, &"no_capacity")
	assert_eq(session.supplies.locks.to_snapshot(), before)


func test_cancelled_zero_time_crafting_cannot_create_output_without_locks() -> void:
	var session := _start()
	_gather(session, &"coast_stone_01")
	_gather(session, &"coast_fiber_01")
	session.open_crafting()
	assert_true(session.start_crafting(&"r_stone_knife").ok)
	var action: PersonalActionState = session.supplies.active
	var output: ItemStack = session.supplies.crafting.output_for(action)
	var locks: ReservationService = session.supplies.locks
	locks.advance_action(action.action_id, 0.0, 5.0)
	session.supplies.cancel()
	var before := locks.to_snapshot()
	assert_false(locks.complete(action.action_id, output).ok)
	assert_eq(locks.to_snapshot(), before)


func test_full_pack_can_replace_used_stack_and_later_lost_space_preserves_inputs() -> void:
	var session := _start()
	var inv: InventoryService = session.supplies.inventory
	inv.remove(&"pack", &"start_cloth", 1)
	for i: int in range(20):
		var extra := ItemStack.new()
		extra.definition_id = &"whistle"
		extra.instance_id = StringName("filler_%d" % i)
		inv.add(&"pack", extra)
	session.open_crafting()
	assert_true(session.start_crafting(&"r_bandage").ok, "用完最后的布条会腾出一个物品格")
	session.advance_simulation(4.5)
	assert_null(inv.get_item(&"pack", &"start_cloth"))
	var bandages := 0
	for item: ItemStack in inv.get_inventory(&"pack").stacks:
		if item.definition_id == &"bandage":
			bandages += item.quantity
	assert_eq(bandages, 2)
	for i: int in 3:
		inv.remove(&"pack", StringName("filler_%d" % i), 1)
	_gather(session, &"coast_stone_01")
	_gather(session, &"coast_fiber_01")
	session.open_crafting()
	assert_true(session.start_crafting(&"r_stone_knife").ok)
	var extra := ItemStack.new()
	extra.definition_id = &"whistle"
	extra.instance_id = &"last_slot"
	assert_true(inv.add(&"pack", extra).ok)
	session.advance_simulation(7.5)
	assert_eq(inv.available_quantity(&"pack", &"coast_stone_01"), 8)
	assert_eq(inv.available_quantity(&"pack", &"coast_fiber_01"), 8)
	assert_null(session.supplies.active)

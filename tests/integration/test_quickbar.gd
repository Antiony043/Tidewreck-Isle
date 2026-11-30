extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var s: Node = app.active_session
	s.set_process(false)
	return s


func _slot(s: Node, number: int) -> void:
	var key := InputEventAction.new()
	key.action = StringName("quick_slot_%d" % number)
	key.pressed = true
	s._input(key)


func test_assign_from_bag_and_drink_in_world_without_duplicating_inventory() -> void:
	var s := _start()
	var bar := s.get_node_or_null("%Quickbar")
	assert_not_null(bar, "正式 HUD 有六个快捷栏")
	if bar == null:
		return
	var inv: InventoryService = s.supplies.inventory
	var before := inv.to_snapshot()
	s.open_inventory()
	var list: ItemList = s.get_node("%InventoryPanel/%PackList")
	list.select(0)
	_slot(s, 4)
	assert_eq(bar.slots.size(), 6)
	assert_eq(bar.slots[3], &"start_canteen")
	assert_eq(bar.slots.count(&"start_canteen"), 1)
	assert_eq(inv.to_snapshot(), before)
	s.close_inventory()
	_slot(s, 4)
	assert_true(s.held_items.use_quick_item().ok)
	s.advance_simulation(1.5)
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.25)
	assert_eq(bar.slots[3], &"start_canteen")
	assert_true(s.inspect_target(&"coast_crate_01").ok)
	s.advance_simulation(3)
	assert_true(s.transfer_item(&"pack", &"start_canteen", 1).ok)
	assert_eq(bar.slots[3], &"")
	assert_eq(inv.get_item(&"coast_crate_01", &"start_canteen").liquid_volume_l, 0.25)
	s.close_inventory()
	assert_false(s.held_items.use_quick_item().ok)


func test_wheel_cycles_overlapping_targets_and_otherwise_changes_held_slot() -> void:
	var s := _start()
	var bar := s.get_node_or_null("%Quickbar")
	assert_not_null(bar)
	if bar == null:
		return
	var bag: WorldEntityState = s.world_state.entities.get_entity(&"coast_crate_01")
	var other := WorldEntityState.new()
	other.instance_id = &"nearby_sign"
	other.kind = &"landmark"
	other.position = bag.position + Vector2(2, 0)
	assert_true(s.world_state.entities.register(other).ok)
	s.player.position = bag.position
	_slot(s, 2)
	assert_eq(bar.selected, 1)
	s.held_items.cycle_held_or_target(1, bag.position)
	assert_eq(s.interaction.nearest_target(bag.position).instance_id, other.instance_id)
	assert_eq(bar.selected, 1)
	s.held_items.cycle_held_or_target(1, bag.position + Vector2(100, 0))
	assert_eq(bar.selected, 2)
	s.set_paused(true)
	_slot(s, 5)
	assert_eq(bar.selected, 2)

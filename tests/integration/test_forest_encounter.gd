extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	app.get_node("MainMenu/%StartButton").pressed.emit()
	var s: Node = app.active_session
	s.set_process(false)
	return s


func _axe(s: Node) -> StringName:
	for source: StringName in [&"coast_stone_01", &"coast_fiber_01", &"coast_wood_01"]:
		s.player.position = s.world_state.entities.get_entity(source).position
		assert_true(s.inspect_target(source).ok)
	s.open_crafting()
	assert_true(s.start_crafting(&"r_stone_axe").ok)
	s.advance_simulation(12.0)
	for stack: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if stack.definition_id == &"stone_axe":
			assert_true(s.get_node("%Quickbar").bind_item(2, stack.instance_id))
			return stack.instance_id
	fail_test("手工制作应产出石斧")
	return &""


func test_melee_hit_once_miss_and_carcass_inventory_survives_reopening() -> void:
	var s := _start()
	var boar: Node = s.get_node_or_null("WorldViewport/Island/ForestBoar")
	assert_not_null(boar, "林地有会行动的岩背野猪")
	if boar == null:
		return
	var id := _axe(s)
	var inv: InventoryService = s.supplies.inventory
	boar.phase = &"stunned"
	boar.remaining = 10.0
	s.player.position = boar.position + Vector2(16, 0)
	assert_true(s.held_items.swing_at(s.player.position + Vector2.RIGHT * 25).ok)
	s.advance_simulation(0.75)
	assert_eq(boar.health, 80.0)
	assert_eq(inv.get_item(&"pack", id).durability, 60.0)
	s.player.position = boar.position + Vector2(16, 0)
	assert_true(s.held_items.swing_at(boar.position).ok)
	assert_false(s.held_items.swing_at(boar.position).ok)
	s.set_paused(true)
	s.advance_simulation(4.0)
	assert_eq(boar.health, 80.0)
	s.set_paused(false)
	s.advance_simulation(0.19)
	assert_eq(boar.health, 80.0)
	s.advance_simulation(0.02)
	assert_eq(boar.health, 65.0)
	s.advance_simulation(0.54)
	assert_eq(boar.health, 65.0)
	assert_eq(inv.get_item(&"pack", id).durability, 59.0)
	for hit: int in 5:
		s.survival_state.stamina = 100
		s.player.position = boar.position + Vector2(13, 0)
		assert_true(s.held_items.swing_at(boar.position).ok)
		s.advance_simulation(0.75)
	assert_eq(boar.health, 0.0)
	assert_eq(inv.get_item(&"pack", id).durability, 54.0)
	var remains := inv.get_inventory(&"forest_boar_01")
	assert_not_null(remains)
	if remains == null:
		return
	assert_eq(remains.stacks.size(), 3)
	assert_eq(remains.stacks[0].definition_id, &"raw_meat")
	assert_eq(remains.stacks[0].quantity, 4)
	assert_eq(remains.stacks[1].quantity, 2)
	assert_eq(remains.stacks[2].quantity, 1)
	assert_eq(s.world_state.entities.get_entity(&"forest_boar_01").kind, &"carcass")
	assert_eq(s.inspect_target(&"forest_boar_01").code, &"needs_knife")
	s.open_crafting()
	assert_true(s.start_crafting(&"r_stone_knife").ok)
	s.advance_simulation(7.5)
	var knife: ItemStack
	for item: ItemStack in inv.get_inventory(&"pack").stacks:
		if item.definition_id == &"stone_knife":
			knife = item
	assert_not_null(knife)
	if knife == null:
		return
	assert_true(s.inspect_target(&"forest_boar_01").ok)
	assert_eq(s.supplies.active.remaining_duration, 5.0)
	assert_true(s.supplies.action_hint().begins_with("剥取"))
	s.advance_simulation(3.0)
	assert_false(s.world_state.entities.get_entity(&"forest_boar_01").opened)
	s.supplies.cancel()
	assert_eq(inv.get_item(&"pack", knife.instance_id).durability, 40.0)
	assert_true(s.inspect_target(&"forest_boar_01").ok)
	s.advance_simulation(7.5)
	assert_true(s.world_state.entities.get_entity(&"forest_boar_01").opened)
	assert_eq(inv.get_item(&"pack", knife.instance_id).durability, 39.0)
	var meat_id := remains.stacks[0].instance_id
	assert_true(s.transfer_item(&"forest_boar_01", meat_id, 1).ok)
	s.close_inventory()
	assert_true(s.inspect_target(&"forest_boar_01").ok)
	assert_null(s.supplies.active)
	assert_eq(inv.get_item(&"pack", knife.instance_id).durability, 39.0)
	assert_eq(inv.get_item(&"forest_boar_01", meat_id).quantity, 3)


func test_boar_telegraphs_and_commits_to_line_then_stuns_on_tree() -> void:
	var s := _start()
	var boar: Node = s.get_node_or_null("WorldViewport/Island/ForestBoar")
	assert_not_null(boar)
	if boar == null:
		return
	var tree: WorldEntityState = s.world_state.entities.get_entity(&"palm_tree_04")
	boar.position = tree.position + Vector2(52, 0)
	boar.facing = Vector2.LEFT
	s.player.position = tree.position + Vector2(19, 0)
	s.advance_simulation(0.5)
	assert_eq(boar.phase, &"warning")
	var health: float = s.survival_state.health
	s.player.position += Vector2(0, 35)
	s.advance_simulation(1.7)
	assert_eq(boar.phase, &"stunned")
	assert_eq(s.survival_state.health, health)
	s.advance_simulation(0.35)
	assert_eq(boar.phase, &"stunned")


func test_dead_boar_never_registers_its_drop_container_twice() -> void:
	var s := _start()
	var boar: ForestBoar = s.combat.boars[0]
	boar.receive_hit(80.0, s.player.position)
	var before: Dictionary = s.supplies.inventory.to_snapshot()
	watch_signals(boar)
	boar.receive_hit(1.0, s.player.position)
	assert_signal_emit_count(boar, "died", 0)
	assert_eq(s.supplies.inventory.to_snapshot(), before)
	await get_tree().process_frame

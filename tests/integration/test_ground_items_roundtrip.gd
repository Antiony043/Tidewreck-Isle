extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const F := preload("res://tests/fixtures/inventory_fixture.gd")


func _start() -> Node:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	app.active_session.set_process(false)
	assert_not_null(app.active_session.get("ground_items"), "实际会话必须拥有地面袋组件")
	return app


func test_real_inventory_drop_signal_f_open_and_take_all_reclaim_only_the_empty_bag() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var ground: GroundItems = s.get("ground_items")
	if ground == null:
		return
	assert_true(s.supplies.inventory.add(&"pack", F.stack(&"ground_route_wood", &"wood", 5)).ok)
	s.open_inventory()
	s._inventory_panel.drop_requested.emit(&"ground_route_wood", 3)
	assert_eq(ground.references().size(), 1)
	if ground.references().is_empty():
		return
	var bag := ground.references()[0]
	assert_eq(s.supplies.inventory.get_item(&"pack", &"ground_route_wood").quantity, 2)
	assert_eq(s.supplies.inventory.get_inventory(bag.instance_id).stacks[0].quantity, 3)
	assert_eq(s._inventory_panel.other_id, &"", "丢弃后仍保留背包工作区")
	s.close_inventory()
	assert_true(s.inspect_target(bag.instance_id).ok, "统一真实交互入口打开自己的袋，不走搜索奖励")
	assert_eq(s._inventory_panel.other_id, bag.instance_id)
	assert_true(s.held_items.take_all_items().ok)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"ground_route_wood").quantity, 5)
	assert_null(s.world_state.entities.get_entity(bag.instance_id))
	assert_null(s.supplies.inventory.get_inventory(bag.instance_id))
	assert_true(ground.references().is_empty())
	assert_eq(s._inventory_panel.other_id, &"", "取空后不能继续引用已移除的袋")
	assert_true(s._inventory_panel.visible)


func test_newly_dropped_bag_wins_over_spawn_hint_and_wheel_can_still_select_the_hint() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var previous := s.interaction.nearest_target(s.player.position)
	assert_eq(previous.instance_id, &"poi_z01_02")
	s.open_inventory()
	s._inventory_panel.drop_requested.emit(&"start_biscuit", 1)
	var ground: GroundItems = s.get("ground_items")
	assert_eq(ground.references().size(), 1)
	if ground.references().is_empty():
		return
	var bag := ground.references()[0]
	s.close_inventory()
	var target := s.interaction.nearest_target(s.player.position + Vector2.RIGHT * 160.0)
	assert_eq(target.instance_id, bag.instance_id, "背包收起后默认F应打开刚放在脚边的袋")
	if target.instance_id != bag.instance_id:
		return
	assert_true(s.interaction.cycle_overlapping(1, s.player.position))
	assert_eq(s.interaction.nearest_target(s.player.position).instance_id, previous.instance_id)


func test_candidate_restore_preserves_nonempty_bag_identity_water_and_marker_expiry() -> void:
	var app := _start()
	var s: GameSession = app.active_session
	var ground: GroundItems = s.get("ground_items")
	if ground == null:
		return
	var vessel: ItemStack
	for item: ItemStack in s.supplies.inventory.get_inventory(&"pack").stacks:
		if item.definition_id == &"canteen":
			vessel = item
	assert_not_null(vessel)
	s.open_inventory()
	s._inventory_panel.drop_requested.emit(vessel.instance_id, 1)
	assert_eq(ground.references().size(), 1)
	if ground.references().is_empty():
		return
	var id := ground.references()[0].instance_id
	var at := ground.references()[0].position
	var before := SessionRestorer.capture(s)
	var now := s.world_clock.game_minutes
	assert_eq(ground.marker_entries(&"surface", now + 1439.0).size(), 1)
	assert_true(ground.marker_entries(&"surface", now + 1440.0).is_empty())
	assert_not_null(s.supplies.inventory.get_item(id, vessel.instance_id), "过期只隐藏标记，物品仍在")
	var orphaned := before.duplicate(true)
	orphaned.ground_bags = []
	assert_false(app._enter(orphaned, false, SaveRepository.CONTENT_VERSION).ok)
	assert_same(app.active_session, s, "孤立袋身份不能替换当前会话")
	assert_eq_deep(SessionRestorer.capture(s), before)
	assert_true(app._enter(before, false, SaveRepository.CONTENT_VERSION).ok)
	var restored: GameSession = app.active_session
	restored.set_process(false)
	assert_eq_deep(SessionRestorer.capture(restored), before)
	assert_eq(restored.world_state.entities.get_entity(id).position, at)
	assert_eq_deep(
		restored.supplies.inventory.get_item(id, vessel.instance_id).to_snapshot(),
		vessel.to_snapshot()
	)
	assert_eq_deep(before.ground_bags, restored.get("ground_items").to_snapshot())


func test_current_missing_bag_table_rejects_candidate_and_legacy_defaults_without_mutating_input(
) -> void:
	var app := _start()
	var s: GameSession = app.active_session
	if s.get("ground_items") == null:
		return
	var current := SessionRestorer.capture(s)
	var missing := current.duplicate(true)
	missing.erase("ground_bags")
	assert_false(app._enter(missing, false, SaveRepository.CONTENT_VERSION).ok)
	assert_same(app.active_session, s)
	assert_eq_deep(SessionRestorer.capture(s), current)
	var old_input := missing.duplicate(true)
	assert_true(app._enter(missing, false, 35).ok)
	app.active_session.set_process(false)
	assert_eq_deep(missing, old_input)
	var upgraded := SessionRestorer.capture(app.active_session)
	assert_eq_deep(upgraded.ground_bags, [])
	upgraded.erase("ground_bags")
	assert_eq_deep(upgraded, missing)

extends "res://addons/gut/test.gd"

const INVENTORY := preload("res://scenes/ui/inventory_panel.tscn")
const JOURNAL := preload("res://scenes/ui/expedition_panel.tscn")
const CATALOG := preload("res://data/catalog.tres")
const LAYOUT := preload("res://data/world/island_layout.tres")
const F := preload("res://tests/fixtures/inventory_fixture.gd")
var _marker_calls: Array[Array] = []


func _inventory() -> InventoryPanel:
	var panel: InventoryPanel = autofree(INVENTORY.instantiate())
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.size = Vector2(1280, 720)
	add_child(panel)
	return panel


func _registry() -> DefinitionRegistry:
	var registry := DefinitionRegistry.new()
	assert_true(registry.load_catalog(CATALOG).ok)
	return registry


func test_discard_is_an_explicit_quantity_request_and_never_selection_or_drag() -> void:
	var panel := _inventory()
	var drop := panel.get_node_or_null("%DropGround") as Button
	assert_not_null(drop, "缺少明确按量丢到脚边的按钮")
	assert_true(panel.has_signal("drop_requested"))
	if drop == null or not panel.has_signal("drop_requested"):
		return
	var pack := F.container(&"pack")
	pack.stacks = [F.stack(&"food_1", &"biscuit", 5)]
	var other := F.container(&"ground_bag_target", 24, 0.0)
	other.stacks = [F.stack(&"wood_1", &"wood", 3)]
	var before := [pack.to_snapshot(), other.to_snapshot()]
	panel.present(pack, other, "地面袋", _registry(), [])
	watch_signals(panel)
	panel.get_node("%PackList").item_selected.emit(0)
	panel.get_node("%PackList").item_activated.emit(0)
	panel.get_node("%Quantity").value = 2
	assert_eq(drop.text, "丢到脚边 2 件")
	assert_false(drop.disabled)
	assert_signal_not_emitted(panel, "drop_requested")
	assert_signal_not_emitted(panel, "use_requested")
	var grid: InventoryItemGrid = panel.get_node("%PackList")
	grid._drop_data(
		Vector2.ZERO, {"inventory_source": other.container_id, "item": &"wood_1", "quantity": 3}
	)
	assert_signal_not_emitted(panel, "drop_requested", "跨栏拖放仍只转移")
	drop.pressed.emit()
	assert_signal_emitted_with_parameters(panel, "drop_requested", [&"food_1", 2])
	assert_signal_not_emitted(panel, "use_requested")
	assert_eq([pack.to_snapshot(), other.to_snapshot()], before)
	panel.get_node("%CacheList").select(0)
	panel.get_node("%CacheList").item_selected.emit(0)
	assert_true(drop.disabled, "外部物品不能丢弃到脚边")
	drop.pressed.emit()
	assert_signal_emit_count(panel, "drop_requested", 1)


func test_discard_respects_available_quantity_and_equipped_state_without_editing_inventory(
) -> void:
	var panel := _inventory()
	var drop := panel.get_node_or_null("%DropGround") as Button
	assert_not_null(drop)
	if drop == null:
		return
	var registry := _registry()
	var inventory := InventoryService.new(registry)
	var pack := F.container(&"pack")
	pack.stacks = [F.stack(&"food_1", &"biscuit", 5), F.stack(&"cloak_1", &"rain_cloak")]
	pack.stacks[1].durability = 100.0
	assert_true(inventory.register_inventory(pack).ok)
	var equipment := EquipmentService.new(inventory)
	assert_true(equipment.toggle(&"cloak_1").ok)
	panel.inventory = inventory
	panel.equipment = equipment
	panel.present(inventory.get_inventory(&"pack"), null, "", registry, [])
	var list: ItemList = panel.get_node("%PackList")
	var row: Dictionary = list.get_item_metadata(0)
	row.reserved = 3
	list.set_item_metadata(0, row)
	list.item_selected.emit(0)
	watch_signals(panel)
	var before := inventory.to_snapshot()
	panel.get_node("%Quantity").value = 3
	assert_true(drop.disabled, "所选数量不能包含预留部分")
	drop.pressed.emit()
	assert_signal_not_emitted(panel, "drop_requested")
	panel.get_node("%Quantity").value = 2
	assert_false(drop.disabled)
	drop.pressed.emit()
	assert_signal_emitted_with_parameters(panel, "drop_requested", [&"food_1", 2])
	panel.select_pack_item(&"cloak_1")
	assert_true(drop.disabled, "装备须先从原装备入口卸下")
	drop.pressed.emit()
	assert_signal_emit_count(panel, "drop_requested", 1)
	assert_eq(inventory.to_snapshot(), before)


func test_merge_uses_injected_neighbors_and_clears_previous_container_target() -> void:
	var panel := _inventory()
	assert_true(panel.has_method("refresh_ground_options"), "缺少真实邻袋注入入口")
	assert_true(panel.has_signal("merge_requested"))
	if not panel.has_method("refresh_ground_options") or not panel.has_signal("merge_requested"):
		return
	var pack := F.container(&"pack")
	var target := F.container(&"ground_bag_target", 24, 0.0)
	panel.present(pack, target, "地面袋", _registry(), [])
	var neighbors: Array[Dictionary] = [
		{"id": &"ground_bag_source", "name": "地面袋 · 西侧", "slots": 8, "distance_m": 1.2}
	]
	var before := neighbors.duplicate(true)
	panel.call("refresh_ground_options", target.container_id, neighbors)
	var choices: OptionButton = panel.get_node("%GroundSources")
	var merge: Button = panel.get_node("%MergeGround")
	assert_true(panel.get_node("%GroundMerge").visible)
	assert_eq(merge.text, "合并可装物品")
	assert_false(merge.disabled)
	assert_string_contains(choices.get_item_text(0), "8 / 24格")
	assert_string_contains(choices.get_item_text(0), "1.2米")
	watch_signals(panel)
	merge.pressed.emit()
	assert_signal_emitted_with_parameters(
		panel, "merge_requested", [&"ground_bag_source", &"ground_bag_target"]
	)
	assert_eq(neighbors, before, "邻项只读")
	panel.present(pack, F.container(&"old_chest"), "箱子", _registry(), [])
	assert_false(panel.get_node("%GroundMerge").visible)
	merge.pressed.emit()
	assert_signal_emit_count(panel, "merge_requested", 1, "旧目标不能透传到另一个容器")
	panel.call("refresh_ground_options", &"ground_bag_target", neighbors)
	assert_false(panel.get_node("%GroundMerge").visible, "注入目标须与当前打开容器一致")


func _markers(space: StringName, now: float) -> Array[Dictionary]:
	_marker_calls.append([space, now])
	var rows: Array[Dictionary] = []
	var entries: Array[Dictionary] = [
		{"id": &"bag_surface", "space": &"surface", "cell": Vector2i(258, 416)},
		{"id": &"bag_resonance", "space": &"cave_resonance", "cell": Vector2i(25, 64)},
		{"id": &"bag_tidal", "space": &"cave_tidal", "cell": Vector2i(424, 445)}
	]
	for row: Dictionary in entries:
		if row.space == space and now < 1440.0:
			rows.append(
				{"id": row.id, "cell": row.cell, "title": "地面袋", "description": "8 / 24格；内容永久保留。"}
			)
	return rows


func test_ground_map_provider_is_space_and_time_aware_without_editing_exploration_or_pins() -> void:
	var panel: ExpeditionPanel = autofree(JOURNAL.instantiate())
	add_child(panel)
	assert_true(panel.has_method("set_ground_marker_provider"), "缺少地面袋地图提供者入口")
	if not panel.has_method("set_ground_marker_provider"):
		return
	var book := ExpeditionLog.new()
	book.pin = Vector2i(24, 64)
	book.explored[Vector2i(16, 26)] = true
	var before := book.to_snapshot()
	var chart: IslandChart = panel.get_node("%Chart")
	chart.grid = WorldGrid.new()
	assert_true(chart.grid.initialize(LAYOUT).ok)
	panel.call("set_ground_marker_provider", _markers, 1000.0)
	for cell: Vector2i in [Vector2i(256, 416), Vector2i(24, 64), Vector2i(424, 445)]:
		panel.present(book, LAYOUT, cell, [], &"", &"", true)
		var bags := chart.map_markers().filter(
			func(row: Dictionary) -> bool: return row.kind == &"ground_bag"
		)
		assert_eq(bags.size(), 1)
		if bags.size() == 1:
			assert_eq(LAYOUT.space_at(Vector2i(bags[0].cell)), LAYOUT.space_at(cell))
			assert_eq(bags[0].priority, 160)
			if cell == Vector2i(24, 64):
				assert_string_contains(bags[0].description, "9 东 / 48 南")
		assert_string_contains(panel.get_node("%MapLegend").text, "袋形 地面袋")
		assert_true(_marker_calls.has([LAYOUT.space_at(cell), 1000.0]))
	panel.call("set_ground_marker_provider", _markers, 1440.0)
	assert_false(
		chart.map_markers().any(func(row: Dictionary) -> bool: return row.kind == &"ground_bag")
	)
	assert_eq(book.to_snapshot(), before)


func test_ground_controls_remain_scroll_reachable_at_largest_text() -> void:
	var panel := _inventory()
	assert_not_null(panel.get_node_or_null("%DropGround"))
	assert_true(panel.has_method("refresh_ground_options"))
	if not panel.has_node("%DropGround") or not panel.has_method("refresh_ground_options"):
		return
	var pack := F.container(&"pack")
	pack.stacks = [F.stack(&"food_1", &"biscuit", 5)]
	var target := F.container(&"ground_bag_target", 24, 0.0)
	panel.present(pack, target, "地面袋", _registry(), [])
	var neighbors: Array[Dictionary] = [
		{"id": &"ground_bag_source", "name": "营地西侧的地面袋", "slots": 24, "distance_m": 1.9}
	]
	panel.call("refresh_ground_options", target.container_id, neighbors)
	panel.apply_preferences({"ui_scale": 1.5, "text_scale": 1.4})
	await wait_process_frames(4)
	var scroll: ScrollContainer = panel.get_node("Center/Paper/Scroll")
	assert_lte(scroll.get_child(0).size.x, scroll.size.x, "新按钮不得撑破现有最大字布局")
	for control_name: String in ["DropGround", "GroundSources", "MergeGround"]:
		var control: Control = panel.get_node("%" + control_name)
		scroll.ensure_control_visible(control)
		await wait_process_frames(2)
		assert_true(scroll.get_global_rect().encloses(control.get_global_rect()), control_name)

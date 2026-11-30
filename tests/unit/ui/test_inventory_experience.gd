extends "res://addons/gut/test.gd"

const CATALOG = preload("res://data/catalog.tres")
const PANEL = preload("res://scenes/ui/inventory_panel.tscn")
const F = preload("res://tests/fixtures/inventory_fixture.gd")


func test_every_inventory_recipe_and_building_definition_has_an_explicit_icon() -> void:
	var icons: Script = load("res://src/ui/item_icons.gd")
	assert_not_null(icons)
	if icons == null:
		return
	var catalog: ContentCatalog = CATALOG
	var unique_images: Dictionary = {}
	for definition: Definition in catalog.definitions:
		if definition is EnemyDefinition:
			continue
		var icon: Texture2D = icons.texture(definition.definition_id)
		assert_not_null(icon, String(definition.definition_id))
		if icon != null:
			assert_eq(icon.get_size(), Vector2(32, 32))
			if definition is ItemDefinition:
				var fingerprint := icon.get_image().get_data().hex_encode().sha256_text()
				assert_false(
					unique_images.has(fingerprint),
					"物品不能共用同一占位图：" + String(definition.definition_id)
				)
				unique_images[fingerprint] = definition.definition_id
	assert_null(icons.texture(&"nonexistent_definition"), "缺失不能被通用占位掩盖")


func test_inventory_icons_explicit_bulk_buttons_and_selection_do_not_consume() -> void:
	var panel: InventoryPanel = autofree(PANEL.instantiate())
	add_child(panel)
	var registry := DefinitionRegistry.new()
	registry.load_catalog(CATALOG)
	var pack := F.container(&"pack")
	pack.stacks = [F.stack(&"biscuit", &"biscuit", 2)]
	var box := F.container(&"box")
	box.stacks = [F.stack(&"wood", &"wood", 7)]
	watch_signals(panel)
	panel.present(pack, box, "海边箱子", registry, [])
	var list: ItemList = panel.get_node("%PackList")
	assert_not_null(list.get_item_icon(0), "正式背包必须显示物品图形")
	list.item_selected.emit(0)
	list.item_activated.emit(0)
	assert_signal_not_emitted(panel, "use_requested")
	assert_not_null(panel.get_node_or_null("%TakeAll"), "全部拿取是可见入口")
	assert_not_null(panel.get_node_or_null("%CacheStack"), "整组拿取是可见入口")
	assert_not_null(panel.get_node_or_null("%Quantity"), "指定数量是可见入口")
	assert_not_null(panel.get_node_or_null("%Split"), "拆分是可见入口")
	assert_not_null(panel.get_node_or_null("%DetailIcon"))
	assert_not_null(panel.get_node_or_null("%Body"))
	panel.get_node("%Use").pressed.emit()
	assert_signal_emit_count(panel, "use_requested", 1)


func test_quantity_split_bulk_and_drop_emit_requests_without_mutating_snapshots() -> void:
	var panel: InventoryPanel = autofree(PANEL.instantiate())
	add_child(panel)
	var registry := DefinitionRegistry.new()
	registry.load_catalog(CATALOG)
	var pack := F.container(&"pack")
	pack.stacks = [F.stack(&"biscuit", &"biscuit", 5)]
	var box := F.container(&"box")
	box.stacks = [F.stack(&"wood", &"wood", 7)]
	var before := [pack.to_snapshot(), box.to_snapshot()]
	panel.present(pack, box, "海边箱子", registry, [])
	watch_signals(panel)
	panel.get_node("%TakeAll").pressed.emit()
	assert_signal_emit_count(panel, "take_all_requested", 1)
	panel.get_node("%CacheList").select(0)
	panel.get_node("%CacheList").item_selected.emit(0)
	panel.get_node("%CacheStack").pressed.emit()
	assert_signal_emitted_with_parameters(panel, "move_requested", [&"box", &"wood", 7])
	panel.get_node("%PackList").select(0)
	panel.get_node("%PackList").item_selected.emit(0)
	panel.get_node("%Quantity").value = 2
	panel.get_node("%Split").pressed.emit()
	assert_signal_emitted_with_parameters(panel, "split_requested", [&"pack", &"biscuit", 2])
	panel.get_node("%MoveQuantity").pressed.emit()
	assert_signal_emitted_with_parameters(panel, "move_requested", [&"pack", &"biscuit", 2], 1)
	var grid: InventoryItemGrid = panel.get_node("%PackList")
	var payload := {"inventory_source": &"box", "item": &"wood", "quantity": 7}
	assert_true(grid._can_drop_data(Vector2.ZERO, payload))
	grid._drop_data(Vector2.ZERO, payload)
	assert_signal_emit_count(panel, "move_requested", 3)
	assert_eq([pack.to_snapshot(), box.to_snapshot()], before)


func test_ui_150_enlarges_grid_and_scroll_keeps_bulk_controls_reachable() -> void:
	var panel: InventoryPanel = autofree(PANEL.instantiate())
	add_child(panel)
	var registry := DefinitionRegistry.new()
	registry.load_catalog(CATALOG)
	var pack := F.container(&"pack")
	pack.stacks = [F.stack(&"biscuit", &"biscuit", 2)]
	var box := F.container(&"box")
	box.stacks = [F.stack(&"wood", &"wood", 7)]
	panel.present(pack, box, "海边箱子", registry, [])
	panel.apply_preferences({"ui_scale": 1.5, "text_scale": 1.0})
	await get_tree().process_frame
	await get_tree().process_frame
	var scroll: ScrollContainer = panel.get_node("Center/Paper/Scroll")
	assert_eq(panel.get_node("%PackList").fixed_icon_size, Vector2i(72, 72))
	assert_gt(panel.get_node("%TakeAll").get_theme_font_size("font_size"), 17)
	assert_lte(scroll.get_child(0).size.x, scroll.size.x, "放大后不允许横向裁切")
	scroll.ensure_control_visible(panel.get_node("%TakeAll"))
	await get_tree().process_frame
	assert_true(scroll.get_global_rect().encloses(panel.get_node("%TakeAll").get_global_rect()))
	assert_true(panel.get_global_rect().encloses(panel.get_node("Center/Paper").get_global_rect()))
	panel.apply_preferences({"ui_scale": 1.5, "text_scale": 1.4})
	await get_tree().process_frame
	await get_tree().process_frame
	assert_lte(scroll.get_child(0).size.x, scroll.size.x, "最大文字配合150%界面仍可完整操作")
	panel.apply_preferences({"ui_scale": 1.0})
	assert_eq(panel.get_node("%TakeAll").get_theme_font_size("font_size"), 17, "恢复不累计倍率")

extends "res://addons/gut/test.gd"

const PANEL := preload("res://scenes/ui/crafting_panel.tscn")
const THEME := preload("res://assets/ui/game_theme.tres")
var _crafting: CraftingService
var _inventory: InventoryService
var _panel: CraftingPanel


func before_each() -> void:
	var definitions := DefinitionRegistry.new()
	assert_true(definitions.load_catalog(load("res://data/catalog.tres")).ok)
	_inventory = InventoryService.new(definitions)
	for id: StringName in [&"pack", &"box"]:
		var state := InventoryState.new()
		state.container_id = id
		assert_true(_inventory.register_inventory(state).ok)
	_crafting = CraftingService.new(definitions, _inventory, ReservationService.new(_inventory))
	_crafting.knows_plan = func(_id: StringName) -> bool: return false
	_panel = autofree(PANEL.instantiate())
	_panel.theme = THEME
	add_child(_panel)


func _add(id: StringName, count: int) -> void:
	var stack := ItemStack.new()
	stack.definition_id = id
	stack.instance_id = StringName("fixture_" + id)
	stack.quantity = count
	assert_true(_inventory.add(&"pack", stack).ok)


func _index(id: StringName) -> int:
	var list: ItemList = _panel.get_node("%Recipes")
	for index: int in list.item_count:
		if list.get_item_metadata(index) == id:
			return index
	return -1


func test_recipe_caption_distinguishes_boiling_and_tool_repair() -> void:
	assert_eq(CraftingPanel.recipe_title(&"r_boil", _crafting.definitions), "煮水 1 L")
	assert_eq(CraftingPanel.recipe_title(&"r_repair_light", _crafting.definitions), "轻型工具修理")
	var named := CraftingPanel.recipe_title(&"r_bait", _crafting.definitions, 3)
	assert_string_contains(named, "鱼饵")
	assert_string_contains(named, "×9")


func test_batch_control_updates_total_cost_duration_and_requested_quantity() -> void:
	_add(&"fiber", 12)
	var before := _inventory.to_snapshot()
	_panel.present(_crafting, &"")
	var batches := _panel.get_node_or_null("%Batches")
	assert_not_null(batches, "批量制作需要可操作数量入口")
	if batches == null:
		return
	var list: ItemList = _panel.get_node("%Recipes")
	list.select(_index(&"r_rope"))
	list.item_selected.emit(_index(&"r_rope"))
	batches.value = 3
	assert_string_contains(_panel.get_node("%Output").text, "× 3")
	assert_string_contains(_panel.get_node("%Duration").text, "18.0")
	assert_false(_panel.get_node("%Make").disabled)
	watch_signals(_panel)
	_panel.get_node("%Make").pressed.emit()
	assert_signal_emitted_with_parameters(_panel, "make_requested", [&"r_rope", &"", &"", 3])
	assert_eq(_inventory.to_snapshot(), before, "界面只提交数量，不能扣料或产出")


func test_recipe_cards_search_filter_and_refresh_keep_selection_without_consuming_materials(
) -> void:
	assert_true(_panel.has_node("%Search"), "制作工作区需要搜索与分类")
	if not _panel.has_node("%Search"):
		return
	_add(&"stone", 6)
	_add(&"fiber", 10)
	var before := _inventory.to_snapshot()
	_panel.present(_crafting, &"")
	var recipes: ItemList = _panel.get_node("%Recipes")
	assert_not_null(recipes.get_item_icon(_index(&"r_stone_knife")))
	assert_not_null(_panel.get_node("%ProductIcon").texture)
	assert_string_contains(_panel.get_node("%Duration").text, "7.5")
	var selected := _index(&"r_rope")
	recipes.select(selected)
	recipes.item_selected.emit(selected)
	_panel.get_node("%Search").text = "刀"
	_panel.get_node("%Search").text_changed.emit("刀")
	assert_eq(recipes.item_count, 1)
	_panel.get_node("%Search").text = ""
	_panel.get_node("%Search").text_changed.emit("")
	assert_eq(recipes.get_item_metadata(recipes.get_selected_items()[0]), &"r_rope")
	_panel.get_node("%OnlyCraftable").button_pressed = true
	assert_eq(_index(&"r_arrow"), -1, "缺少保留刀具时不属于可制作")
	_panel.present(_crafting, &"")
	assert_eq(recipes.get_item_metadata(recipes.get_selected_items()[0]), &"r_rope")
	assert_eq(_inventory.to_snapshot(), before, "查询和筛选不预留、不扣料")


func test_station_details_show_missing_materials_and_locked_blueprint_source() -> void:
	assert_true(_panel.has_node("%Condition"), "工位需要独立条件和产物详情")
	if not _panel.has_node("%Condition"):
		return
	_panel.present(_crafting, &"", &"fire_fixture", _inventory.get_inventory(&"pack"))
	assert_string_contains(_panel.get_node("%Title").text, "篝火")
	assert_string_contains(_panel.get_node("%IngredientRows").get_child(0).get_child(1).text, "缺")
	assert_true(_panel.get_node("%Make").disabled)
	_panel.present(_crafting, &"", &"", _inventory.get_inventory(&"pack"), &"bench", &"b_workbench")
	var index := _index(&"r_bow")
	_panel.get_node("%Recipes").select(index)
	_panel.get_node("%Recipes").item_selected.emit(index)
	assert_string_contains(_panel.get_node("%Condition").text, "图纸")
	assert_string_contains(_panel.get_node("%Notice").text, "渔具铺")
	assert_true(_panel.get_node("%Make").disabled)
	assert_not_null(_panel.get_node("%ProductIcon").texture)


func test_three_resolutions_and_large_ui_keep_actions_inside_panel_with_scrolling_details() -> void:
	assert_true(_panel.has_node("%DetailScroll"), "大字制作页需要独立详情滚动区")
	if not _panel.has_node("%DetailScroll"):
		return
	for resolution: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]:
		_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_panel.position = Vector2.ZERO
		_panel.size = resolution
		_panel.apply_preferences({"ui_scale": 1.5, "text_scale": 1.4})
		_panel.present(_crafting, &"")
		for frame: int in 3:
			await get_tree().process_frame
		var make: Button = _panel.get_node("%Make")
		assert_lte(make.get_global_rect().end.x, _panel.get_global_rect().end.x)
		assert_lte(make.get_global_rect().end.y, _panel.get_global_rect().end.y)
		assert_eq(
			_panel.get_node("%DetailScroll").horizontal_scroll_mode,
			ScrollContainer.SCROLL_MODE_DISABLED
		)
		assert_gte(_panel.get_node("%DetailScroll").size.y, 150.0)


func test_empty_large_search_keeps_message_and_header_inside_and_restores_selection() -> void:
	_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_panel.position = Vector2.ZERO
	_panel.size = Vector2(1280, 720)
	_panel.apply_preferences({"ui_scale": 1.5, "text_scale": 1.4})
	_panel.present(_crafting, &"")
	var recipes: ItemList = _panel.get_node("%Recipes")
	var selected: StringName = recipes.get_item_metadata(recipes.get_selected_items()[0])
	var before := _inventory.to_snapshot()
	var search: LineEdit = _panel.get_node("%Search")
	search.text = "fiber"
	search.text_changed.emit(search.text)
	await wait_process_frames(4)
	assert_eq(recipes.item_count, 0)
	for path: String in ["Paper", "%Close", "%Search", "%Empty"]:
		var control: Control = _panel.get_node(path)
		assert_true(control.is_visible_in_tree(), path)
		assert_true(_panel.get_global_rect().encloses(control.get_global_rect()), path)
	assert_false(_panel.get_node("%Make").visible, "无配方时不显示制作按钮")
	assert_false(_panel.get_node("%Batches").is_visible_in_tree())
	search.text = ""
	search.text_changed.emit(search.text)
	await wait_process_frames(3)
	assert_gt(recipes.item_count, 0)
	assert_eq(recipes.get_item_metadata(recipes.get_selected_items()[0]), selected)
	assert_true(_panel.get_node("%Make").visible)
	assert_true(_panel.get_node("%Batches").is_visible_in_tree())
	assert_false(_panel.get_node("%Empty").visible)
	assert_eq(_inventory.to_snapshot(), before)

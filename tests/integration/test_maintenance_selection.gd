extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _stock(s: GameSession, item: StringName, amount: int) -> StringName:
	var stack := ItemStack.new()
	stack.instance_id = s.supplies.inventory._new_instance_id()
	stack.definition_id = item
	stack.quantity = amount
	assert_true(s.supplies.inventory.add(&"pack", stack).ok)
	return stack.instance_id


func _setup(kind: StringName) -> GameSession:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	if kind == &"b_radio_desk":
		s.expedition.repaired = true
	var definition: BuildingDefinition = s.definitions.get_definition(kind)
	for item: StringName in definition.materials:
		_stock(s, item, definition.materials[item])
	s.player.position = s.grid.cell_to_world(Vector2i(250, 414))
	assert_true(s.start_building(kind, Vector2i(250, 413), 0).ok)
	s.advance_simulation(definition.duration_game_minutes * 1.5 + 0.1)
	return s


func _open(s: GameSession) -> Control:
	assert_true(s.inspect_target(s.buildings.facilities.keys()[0]).ok)
	var entry: Button = s._maintenance.shortcut
	if not entry.visible:
		entry = s._camp.get_node("%Maintenance")
	assert_true(entry.is_visible_in_tree(), "从当前设施页的可见入口进入维护")
	entry.pressed.emit()
	s._maintenance.get_node("Center/Paper/Rows/Recover").pressed.emit()
	return s._maintenance.get_node("Center/Paper/Rows/Recovery")


func test_repeated_single_item_recovery_keeps_the_selected_stack() -> void:
	var s := _setup(&"b_chest")
	var id: StringName = s.buildings.facilities.keys()[0]
	var stone := _stock(s, &"stone", 2)
	var fiber := _stock(s, &"fiber", 2)
	assert_true(s.supplies.inventory.transfer(&"pack", id, stone, 2).ok)
	assert_true(s.supplies.inventory.transfer(&"pack", id, fiber, 2).ok)
	var page := _open(s)
	var items: OptionButton = page.get_node("Items")
	items.select(1)
	items.item_selected.emit(1)
	page.get_node("Take/One").grab_focus()
	page.get_node("Take/One").pressed.emit()
	assert_same(get_viewport().gui_get_focus_owner(), page.get_node("Take/One"))
	assert_eq(items.get_item_metadata(items.selected).instance, fiber)
	page.get_node("Take/One").pressed.emit()
	assert_eq(s.supplies.crafting.ingredient_counts(&"").get(&"fiber", 0), 2)
	assert_eq(s.supplies.inventory.get_item(id, stone).quantity, 2)
	await get_tree().process_frame


func test_repeated_water_recovery_keeps_the_selected_vessel() -> void:
	var s := _setup(&"b_rain_barrel")
	s.buildings.facilities.values()[0].barrel.water_l = 1.0
	var pot := _stock(s, &"clay_pot", 1)
	var page := _open(s)
	var vessels: OptionButton = page.get_node("Vessels")
	vessels.select(1)
	assert_eq(vessels.get_item_metadata(1), pot)
	page.get_node("Draw/Quarter").pressed.emit()
	assert_eq(vessels.get_item_metadata(vessels.selected), pot)
	page.get_node("Draw/Quarter").pressed.emit()
	assert_eq(s.supplies.inventory.get_item(&"pack", pot).liquid_volume_l, 0.5)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.5)
	await get_tree().process_frame


func test_maintenance_entries_stay_in_owner_headers_at_maximum_text() -> void:
	for kind: StringName in [&"b_workbench", &"b_chest", &"b_radio_desk"]:
		var s := _setup(kind)
		s.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		s.position = Vector2.ZERO
		s.size = Vector2(1280, 720)
		var settings := GameSettings.new()
		settings.values = settings.defaults()
		settings.values.ui_scale = 1.5
		settings.values.text_scale = 1.4
		settings.apply_ui(s)
		s._inventory_panel.apply_preferences(settings.values)
		s._craft_panel.apply_preferences(settings.values)
		s._journal.apply_preferences(settings.values)
		var id: StringName = s.buildings.facilities.keys()[0]
		assert_true(s.inspect_target(id).ok)
		await wait_process_frames(4)
		var page: Control
		var close: Button
		var body: Control
		match kind:
			&"b_workbench":
				page = s._craft_panel
				close = page.get_node("%Close")
				body = page.get_node("Paper/Column/Body")
			&"b_chest":
				page = s._inventory_panel
				close = page.get_node("%Close")
				body = page.get_node("Center/Paper/Scroll/Column/Columns")
			&"b_radio_desk":
				page = s._journal
				close = page.get_node("%CloseBook")
				body = page.get_node("%JournalBody")
		var entry: Button = s._maintenance.shortcut
		assert_true(entry.is_visible_in_tree())
		assert_same(entry.get_parent(), close.get_parent(), "维护入口应由当前页的 Header 排列")
		assert_true(page.get_global_rect().encloses(entry.get_global_rect()), "最大字下维护入口须完整留在当前页内")
		assert_true(close.get_parent().get_global_rect().encloses(entry.get_global_rect()))
		assert_false(entry.get_global_rect().intersects(body.get_global_rect()), "维护入口不能覆盖正文")
		assert_eq(entry.get_theme_font_size("font_size"), close.get_theme_font_size("font_size"))
		assert_gte(entry.size.y, 36.0)
		entry.pressed.emit()
		assert_true(s._maintenance.visible)
		assert_eq(s._maintenance.facility_id, id, "移入 Header 后仍维护同一设施")

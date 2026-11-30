extends "res://addons/gut/test.gd"


func test_barrel_panel_has_actual_water_controls() -> void:
	var path := "res://src/session/rain_barrel_panel.gd"
	assert_true(FileAccess.file_exists(path), "集雨桶需要取水与晒盐操作面板")
	if not FileAccess.file_exists(path):
		return
	var panel: Control = autofree(load(path).new())
	add_child(panel)
	assert_not_null(panel.get_node_or_null("Vessel"))
	assert_not_null(panel.get_node_or_null("Draw/Quarter"))
	assert_not_null(panel.get_node_or_null("Draw/Litre"))
	assert_not_null(panel.get_node_or_null("Mode/Switch"))
	await get_tree().process_frame


func test_actual_buttons_transfer_water_confirm_empty_and_switch_modes() -> void:
	var app: Node = autofree(preload("res://tests/fixtures/isolated_app.gd").instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var facility := BuildingState.new()
	facility.health = 180
	facility.barrel = RainBarrel.new()
	facility.barrel.advance(60, &"rain")
	var panel: RainBarrelPanel = autofree(RainBarrelPanel.new())
	add_child(panel)
	panel.present(facility, s.supplies)
	panel.get_node("Draw/Quarter").pressed.emit()
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.75)
	assert_eq(facility.barrel.water_l, 1.75)
	panel.get_node("Mode/Switch").pressed.emit()
	assert_string_contains(panel.get_node("Notice").text, "取回或倒空")
	panel.get_node("Mode/Empty").pressed.emit()
	assert_eq(facility.barrel.water_l, 1.75)
	panel.get_node("Mode/Empty").pressed.emit()
	assert_eq(facility.barrel.water_l, 0.0)
	panel.get_node("Mode/Switch").pressed.emit()
	assert_true(facility.barrel.salt_mode)
	panel.get_node("Pour/Quarter").pressed.emit()
	assert_string_contains(panel.get_node("Notice").text, "只能使用海水")
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.75)
	assert_true(s.supplies.liquids.empty(&"start_canteen", true).ok)
	for i: int in 2:
		assert_true(s.supplies.liquids.fill(&"start_canteen", &"sea_water", 1.0).ok)
		panel.get_node("Pour/Litre").pressed.emit()
	facility.barrel.advance(360, &"clear")
	panel.present(facility, s.supplies)
	assert_true(panel.get_node("Collect").is_visible_in_tree())
	panel.get_node("Collect").pressed.emit()
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"salt"], 4)
	assert_false(panel.get_node("Collect").is_visible_in_tree())
	panel.get_node("Mode/Switch").pressed.emit()
	assert_false(facility.barrel.salt_mode)
	await get_tree().process_frame

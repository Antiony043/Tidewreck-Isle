extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const KILN := preload("res://src/building/kiln_state.gd")
const DISTILLER := preload("res://src/building/distiller_state.gd")


func test_production_panels_expose_material_and_operation_controls() -> void:
	var paths := ["kiln_panel", "distiller_panel"]
	var controls := [
		["Pack/Items", "Input/All", "Output/All", "Recipe", "Work/Start", "Work/Stop"],
		["Vessel", "Pour/Litre", "Return/Quarter", "Draw/Litre", "Fuel/Add", "Work/Start"]
	]
	for i: int in paths.size():
		var path := "res://src/session/%s.gd" % paths[i]
		assert_true(FileAccess.file_exists(path), "需要实际设施操作面板：" + paths[i])
		if not FileAccess.file_exists(path):
			continue
		var panel: Control = autofree(load(path).new())
		add_child(panel)
		for control: String in controls[i]:
			assert_not_null(panel.get_node_or_null(control), control)
	await get_tree().process_frame


func test_kiln_buttons_load_reserve_cancel_and_collect_the_same_batch() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var inv := s.supplies.inventory
	var wood := ItemStack.new()
	wood.instance_id = &"ui_kiln_wood"
	wood.definition_id = &"wood"
	wood.quantity = 6
	assert_true(inv.add(&"pack", wood).ok)
	var facility := BuildingState.new()
	facility.health = 320
	facility.kiln = KILN.new(&"facility_kiln_ui", inv, s.supplies.locks)
	assert_true(facility.kiln.register_containers().ok)
	var panel: Control = autofree(load("res://src/session/kiln_panel.gd").new())
	add_child(panel)
	panel.present(facility, s.supplies)
	panel.get_node("Pack/All").pressed.emit()
	assert_null(inv.get_item(&"pack", wood.instance_id))
	assert_eq(inv.get_inventory(facility.kiln.input_id).stacks[0].quantity, 6)
	panel.get_node("Work/Start").pressed.emit()
	assert_ne(facility.kiln.action_id, &"")
	panel.get_node("Input/All").pressed.emit()
	assert_string_contains(panel.get_node("Notice").text, "正在加工")
	panel.get_node("Work/Stop").pressed.emit()
	assert_eq(facility.kiln.action_id, &"")
	panel.get_node("Input/All").pressed.emit()
	assert_eq(inv.get_item(&"pack", wood.instance_id).quantity, 6)
	panel.get_node("Pack/All").pressed.emit()
	panel.get_node("Work/Start").pressed.emit()
	facility.kiln.advance(120.0)
	panel.present(facility, s.supplies)
	assert_string_contains(panel.get_node("Status").text, "空闲")
	panel.get_node("Output/All").pressed.emit()
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"charcoal"], 4)
	assert_true(inv.get_inventory(facility.kiln.output_id).stacks.is_empty())
	var ore := ItemStack.new()
	ore.instance_id = &"ui_kiln_ore"
	ore.definition_id = &"ore"
	ore.quantity = 3
	assert_true(inv.add(&"pack", ore).ok)
	assert_true(facility.kiln.deposit(ore.instance_id, 3).ok)
	for stack: ItemStack in inv.get_inventory(&"pack").stacks:
		if stack.definition_id == &"charcoal":
			assert_true(facility.kiln.deposit(stack.instance_id, 2).ok)
	assert_true(facility.kiln.start(&"r_refine").ok)
	panel.get_node("Recipe").select(0)
	panel.present(facility, s.supplies)
	assert_eq(panel.get_node("Recipe").selected, 1, "重开作业面板应显示实际正在炼矿")
	await get_tree().process_frame


func test_distiller_buttons_preserve_vessel_produce_and_stop_before_refund() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	var inv := s.supplies.inventory
	var charcoal := ItemStack.new()
	charcoal.instance_id = &"ui_distiller_fuel"
	charcoal.definition_id = &"charcoal"
	charcoal.quantity = 2
	assert_true(inv.add(&"pack", charcoal).ok)
	var facility := BuildingState.new()
	facility.health = 220
	facility.distiller = DISTILLER.new()
	var panel: Control = autofree(load("res://src/session/distiller_panel.gd").new())
	add_child(panel)
	panel.present(facility, s.supplies)
	panel.get_node("Pour/Litre").pressed.emit()
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_volume_l, 0.5)
	assert_eq(facility.distiller.input_l, 0.0)
	assert_true(s.supplies.liquids.empty(&"start_canteen", true).ok)
	for i: int in 2:
		assert_true(s.supplies.liquids.fill(&"start_canteen", &"sea_water", 1.0).ok)
		panel.get_node("Pour/Litre").pressed.emit()
	panel.get_node("Fuel/Add").pressed.emit()
	panel.get_node("Fuel/Add").pressed.emit()
	panel.get_node("Work/Start").pressed.emit()
	assert_true(facility.distiller.running)
	panel.get_node("Return/Quarter").pressed.emit()
	assert_eq(facility.distiller.input_l, 2.0)
	facility.distiller.advance(10.0)
	panel.present(facility, s.supplies)
	assert_eq(facility.distiller.output_l, 1.0)
	panel.get_node("Draw/Litre").pressed.emit()
	assert_eq(facility.distiller.output_l, 0.0)
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_definition_id, &"clean_water")
	assert_eq(inv.get_item(&"pack", &"start_canteen").liquid_volume_l, 1.0)
	panel.get_node("Work/Stop").pressed.emit()
	panel.get_node("Fuel/Take").pressed.emit()
	assert_false(facility.distiller.running)
	assert_eq(facility.distiller.fuel, 0)
	assert_eq(s.supplies.crafting.ingredient_counts(&"")[&"charcoal"], 1)
	await get_tree().process_frame


func test_both_panels_fit_the_real_camp_window_at_minimum_viewport() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	for kind: StringName in [&"b_kiln", &"b_distiller"]:
		var facility := BuildingState.new()
		facility.definition_id = kind
		facility.health = 220
		if kind == &"b_kiln":
			facility.kiln = KILN.new(
				&"facility_kiln_layout", s.supplies.inventory, s.supplies.locks
			)
			assert_true(facility.kiln.register_containers().ok)
		else:
			facility.distiller = DISTILLER.new()
		s._camp.inspect_facility(facility, &"none", false)
		await get_tree().process_frame
		await get_tree().process_frame
		var paper: Control = s._camp.get_node("Center/Paper")
		var rect := paper.get_global_rect()
		assert_gte(rect.position.x, 0.0)
		assert_gte(rect.position.y, 0.0)
		assert_lte(rect.end.x, 1280.0)
		assert_lte(rect.end.y, 720.0)
		s._camp.dismiss()

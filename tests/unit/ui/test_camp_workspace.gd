extends "res://addons/gut/test.gd"

const PANEL := preload("res://scenes/session/camp_controls.tscn")
var _panel: CampControls


func before_each() -> void:
	var definitions := DefinitionRegistry.new()
	assert_true(definitions.load_catalog(load("res://data/catalog.tres")).ok)
	var island := Node2D.new()
	add_child_autofree(island)
	_panel = PANEL.instantiate()
	_panel.theme = load("res://assets/ui/game_theme.tres")
	add_child_autofree(_panel)
	_panel.knows_plan = func(_id: StringName) -> bool: return false
	_panel.attach(island, definitions, null)


func test_building_selection_survives_reopen_and_inspecting_a_different_facility() -> void:
	_panel.open({&"wood": 2, &"stone": 1})
	var choice: OptionButton = _panel.get_node("%BuildingChoice")
	var selected := CampControls.PLANS.find(&"b_hut")
	choice.select(selected)
	choice.item_selected.emit(selected)
	_panel.dismiss()
	var fire := BuildingState.new()
	fire.instance_id = &"fixture_fire"
	fire.definition_id = &"b_firepit"
	_panel.show_fire(fire)
	_panel.dismiss()
	_panel.open({&"wood": 8, &"stone": 1})
	assert_eq(choice.selected, selected, "查看工位后回到营建仍保留建筑选择")
	assert_eq(_panel.building_id, &"b_hut")
	assert_true(_panel.get_node("%ChooseFire").disabled, "图纸仍由规则知识决定")


func test_locked_blueprint_keeps_material_costs_visible_without_changing_counts() -> void:
	var counts: Dictionary[StringName, int] = {&"wood": 2, &"stone": 1}
	var before := counts.duplicate()
	_panel.open(counts)
	var choice: OptionButton = _panel.get_node("%BuildingChoice")
	var selected := CampControls.PLANS.find(&"b_hut")
	choice.select(selected)
	choice.item_selected.emit(selected)
	assert_string_contains(_panel.get_node("%Stock").text, "木料")
	assert_string_contains(_panel.get_node("%Stock").text, "缺")
	assert_eq(counts, before, "查看建筑不能扣除、预留或补发材料")

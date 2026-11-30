extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")
const SITE := Vector2i(248, 413)


func _start() -> GameSession:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var session: GameSession = app.active_session
	session.set_process(false)
	session.player.set_physics_process(false)
	return session


func _stock(session: GameSession, id: StringName, quantity: int, durability := -1.0) -> ItemStack:
	var stack := ItemStack.new()
	stack.instance_id = session.supplies.inventory._new_instance_id()
	stack.definition_id = id
	stack.quantity = quantity
	var definition: ItemDefinition = session.definitions.get_definition(id)
	stack.durability = definition.max_durability if durability < 0.0 else durability
	assert_true(session.supplies.inventory.add(&"pack", stack).ok)
	return stack


func _build(session: GameSession, kind: StringName) -> BuildingState:
	var definition: BuildingDefinition = session.definitions.get_definition(kind)
	for id: StringName in definition.materials:
		_stock(session, id, definition.materials[id])
	var area := PlacementRules.footprint(definition, SITE, 0)
	session.player.position = session.grid.cell_to_world(
		PlacementRules.entrance(area, 0, definition)
	)
	var started := session.start_building(kind, SITE, 0)
	assert_true(started.ok, String(started.code))
	if not started.ok:
		return null
	var id := session.supplies.active.target_instance_id
	session.advance_simulation(definition.duration_game_minutes * 1.5)
	return session.buildings.facilities[id]


func _inspect(session: GameSession, facility: BuildingState) -> CampControls:
	assert_true(session.inspect_target(facility.instance_id).ok)
	return session._camp


func test_fire_inspection_uses_actual_cold_and_lit_frames_without_mutating_state() -> void:
	var session := _start()
	var fire := _build(session, &"b_firepit")
	var definition: BuildingDefinition = session.definitions.get_definition(&"b_firepit")
	var before := SessionRestorer.capture(session)
	var panel := _inspect(session, fire)
	var preview: TextureRect = panel.get_node("%Preview")
	assert_true(preview.is_visible_in_tree(), "检查篝火时保留设施身份图")
	assert_true(preview.texture is AtlasTexture, "预览须裁出单帧，不能并排显示熄灭和燃烧")
	if preview.texture is AtlasTexture:
		var atlas := preview.texture as AtlasTexture
		assert_eq(atlas.atlas, definition.texture)
		assert_eq(atlas.region.position, Vector2.ZERO)
		assert_eq(
			atlas.region.size,
			Vector2(
				definition.texture.get_width() / float(definition.visual_frames),
				definition.texture.get_height()
			)
		)
	assert_eq(SessionRestorer.capture(session), before, "检查设施只读取正式状态")
	panel.dismiss()
	_stock(session, &"wood", 1)
	_stock(session, &"match", 1)
	_inspect(session, fire)
	panel.get_node("%ChooseFire").pressed.emit()
	assert_true(fire.lit)
	_inspect(session, fire)
	if preview.texture is AtlasTexture:
		assert_eq(
			(preview.texture as AtlasTexture).region.position.x,
			definition.texture.get_width() / float(definition.visual_frames)
		)
	assert_string_contains(panel.get_node("%Stock").text, "60.0 / 600")
	var inventory := session.supplies.inventory.to_snapshot()
	assert_eq(panel.get_viewport().gui_get_focus_owner(), panel.get_node("%Kitchen"), "燃烧时优先进入炊煮")
	panel.get_node("%Kitchen").pressed.emit()
	assert_true(session._craft_panel.visible)
	assert_eq(session._craft_panel.fire_id, fire.instance_id)
	assert_eq(session.supplies.inventory.to_snapshot(), inventory)


func test_cold_fire_lists_available_supplies_and_missing_costs_then_uses_rule_failure() -> void:
	var session := _start()
	var fire := _build(session, &"b_firepit")
	var panel := _inspect(session, fire)
	var stock: Label = panel.get_node("%Stock")
	assert_string_contains(stock.text, "可用木料 0")
	assert_string_contains(stock.text, "火柴 0")
	assert_string_contains(stock.text, "可用钻木器 0")
	assert_string_contains(panel.get_node("%ChooseFire").text, "缺")
	assert_string_contains(panel.get_node("%Drill").text, "缺")
	var before := session.supplies.inventory.to_snapshot()
	panel.get_node("%ChooseFire").pressed.emit()
	assert_true(panel.visible, "缺料仍提交正式规则并保留检查页")
	assert_string_contains(stock.text, "木料和火柴")
	assert_eq(session.supplies.inventory.to_snapshot(), before)
	assert_false(fire.lit)


func test_drill_feedback_excludes_broken_and_reserved_tools_without_reserving_anything() -> void:
	var session := _start()
	var fire := _build(session, &"b_firepit")
	_stock(session, &"drill", 1, 0.5)
	var reserved := _stock(session, &"drill", 1, 2.0)
	var action := PersonalActionState.new(&"craft", &"player_1", &"", 5.0)
	var lines: Array[Dictionary] = [
		{
			"source_container_id": "pack",
			"material_instance_id": String(reserved.instance_id),
			"action_id": String(action.action_id),
			"quantity": 1,
			"wear_tool": true
		}
	]
	assert_true(session.supplies.locks.start(action, lines).ok)
	var before := session.supplies.locks.to_snapshot()
	var panel := _inspect(session, fire)
	assert_string_contains(panel.get_node("%Stock").text, "可用钻木器 0")
	assert_eq(session.supplies.locks.to_snapshot(), before)
	_stock(session, &"drill", 1, 1.0)
	panel.show_fire(fire)
	assert_string_contains(panel.get_node("%Stock").text, "可用钻木器 1")


func test_residual_fuel_relighting_does_not_advertise_or_consume_extra_wood() -> void:
	var session := _start()
	var fire := _build(session, &"b_firepit")
	fire.fuel_minutes = 24.0
	_stock(session, &"match", 1)
	var panel := _inspect(session, fire)
	assert_string_contains(panel.get_node("%Stock").text, "余燃料可重燃")
	assert_false("缺木料" in panel.get_node("%ChooseFire").text)
	assert_string_contains(panel.get_node("%ChooseFire").text, "重燃")
	panel.get_node("%ChooseFire").pressed.emit()
	assert_true(fire.lit)
	assert_eq(fire.fuel_minutes, 24.0)
	assert_eq(session.supplies.crafting.ingredient_counts(&"").get(&"wood", 0), 0)


func test_lean_to_explains_sleep_and_calls_existing_sleep_request() -> void:
	var session := _start()
	var bed := _build(session, &"b_lean_to")
	var panel := _inspect(session, bed)
	var definition: BuildingDefinition = session.definitions.get_definition(&"b_lean_to")
	assert_true(panel.get_node("%Preview").is_visible_in_tree())
	assert_eq(panel.get_node("%Preview").texture, definition.roof_texture, "棚预览须显示屋顶外形")
	assert_string_contains(panel.get_node("%Heading").text, "一张床位")
	assert_string_contains(panel.get_node("%Heading").text, "普通雨")
	assert_string_contains(panel.get_node("%Stock").text, "暴雨会惊醒")
	assert_string_contains(panel.get_node("%Stock").text, "饱腹和水分均须大于 20")
	session.survival_state.hydration = 20.0
	panel.get_node("%ChooseFire").pressed.emit()
	assert_true(panel.visible)
	assert_null(session.sleep_controller.action)
	assert_string_contains(panel.get_node("%Stock").text, "大于 20")
	session.survival_state.hydration = 70.0
	panel.get_node("%ChooseFire").pressed.emit()
	assert_not_null(session.sleep_controller.action)
	if session.sleep_controller.action != null:
		assert_eq(session.sleep_controller.action.target_instance_id, bed.instance_id)
		assert_eq(session.sleep_controller.action.remaining_duration, 480.0)
		session.sleep_controller.wake()


func test_large_fire_and_shelter_workspace_keeps_return_and_scroll_actions_reachable() -> void:
	var session := _start()
	var preferences := GameSettings.new().defaults()
	preferences.ui_scale = 1.5
	preferences.text_scale = 1.4
	var panel := session._camp
	var settings := GameSettings.new()
	settings.values = preferences
	settings.apply_ui(session)
	var fire := BuildingState.new()
	fire.instance_id = &"layout_fire"
	fire.definition_id = &"b_firepit"
	fire.health = 180.0
	var burning := BuildingState.new()
	burning.instance_id = &"layout_burning"
	burning.definition_id = &"b_firepit"
	burning.health = 180.0
	burning.lit = true
	burning.fuel_minutes = 60.0
	var bed := BuildingState.new()
	bed.instance_id = &"layout_bed"
	bed.definition_id = &"b_lean_to"
	bed.health = 180.0
	for resolution: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1440)]:
		panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
		panel.position = Vector2.ZERO
		panel.size = resolution
		for facility: BuildingState in [fire, burning, bed]:
			panel.inspect_facility(facility, &"none", false)
			await wait_process_frames(4)
			var scroll: ScrollContainer = panel.get_node("%CampScroll")
			var back: Button = panel.get_node("%Back")
			assert_true(panel.get_global_rect().encloses(back.get_global_rect()))
			assert_true(
				panel.get_global_rect().encloses(panel.get_node("Center/Paper").get_global_rect()),
				"放大文字不能撑出营地窗口边界"
			)
			assert_gt(scroll.size.y, 100.0)
			assert_lte(scroll.get_child(0).size.x, scroll.size.x, "最大字号不应横向裁切")
			assert_eq(scroll.scroll_vertical, 0, "首开聚焦主操作不能滚走身份、状态和燃料")
			for identity: Control in [panel.get_node("%Preview"), panel.get_node("%Heading")]:
				var bounds := (
					scroll.get_global_rect()
					if scroll.is_ancestor_of(identity)
					else panel.get_global_rect()
				)
				assert_true(bounds.encloses(identity.get_global_rect()), "首屏必须看见完整设施身份和状态")
			var stock: Label = panel.get_node("%Stock")
			var first_line := Rect2(
				stock.global_position,
				Vector2(
					stock.size.x,
					stock.get_theme_font("font").get_height(stock.get_theme_font_size("font"))
				)
			)
			assert_true(scroll.get_global_rect().encloses(first_line), "首屏必须能读到燃料或休息说明首行")
			var primary: Button = panel.get_node("%Kitchen" if facility.lit else "%ChooseFire")
			assert_same(panel.get_viewport().gui_get_focus_owner(), primary)
			var primary_bounds := (
				scroll.get_global_rect()
				if scroll.is_ancestor_of(primary)
				else panel.get_global_rect()
			)
			assert_true(primary_bounds.encloses(primary.get_global_rect()), "首屏主操作必须完整可见")
			var secondary: Button = panel.get_node("%Drill" if facility == fire else "%ChooseFire")
			for step: int in 8:
				if panel.get_viewport().gui_get_focus_owner() == secondary:
					break
				var tab := InputEventKey.new()
				tab.keycode = KEY_TAB
				tab.pressed = true
				get_tree().root.push_input(tab, true)
				tab.pressed = false
				get_tree().root.push_input(tab, true)
				await wait_process_frames(2)
			assert_same(panel.get_viewport().gui_get_focus_owner(), secondary, "键盘须能到达次要操作")
			var secondary_bounds := (
				scroll.get_global_rect()
				if scroll.is_ancestor_of(secondary)
				else panel.get_global_rect()
			)
			assert_true(secondary_bounds.encloses(secondary.get_global_rect()), "键盘焦点须带动滚动显示整个操作")
			for step: int in 8:
				if panel.get_viewport().gui_get_focus_owner() == primary:
					break
				var tab := InputEventKey.new()
				tab.keycode = KEY_TAB
				tab.shift_pressed = true
				tab.pressed = true
				get_tree().root.push_input(tab, true)
				tab.pressed = false
				get_tree().root.push_input(tab, true)
				await wait_process_frames(2)
			assert_same(panel.get_viewport().gui_get_focus_owner(), primary)
			assert_eq(scroll.scroll_vertical, 0, "键盘返回主操作时须重新显示燃料或休息条件")
			first_line.position = stock.global_position
			assert_true(scroll.get_global_rect().encloses(first_line))
			panel.dismiss()


func test_camp_maintenance_uses_its_layout_without_overlaying_the_reading_area() -> void:
	var session := _start()
	var fire := _build(session, &"b_firepit")
	var panel := _inspect(session, fire)
	await wait_process_frames(4)
	assert_false(session._maintenance.shortcut.visible, "营地不能保留覆盖正文的浮动维护按钮")
	var maintenance := panel.find_child("Maintenance", true, false) as Button
	assert_not_null(maintenance, "营地布局须提供原设施维护入口")
	if maintenance == null:
		return
	assert_true(maintenance.is_visible_in_tree())
	assert_true(panel.get_global_rect().encloses(maintenance.get_global_rect()))
	var scroll: ScrollContainer = panel.get_node("%CampScroll")
	assert_false(scroll.get_global_rect().intersects(maintenance.get_global_rect()))
	maintenance.pressed.emit()
	assert_true(session._maintenance.visible)
	assert_eq(session._maintenance.facility_id, fire.instance_id)
	assert_false(panel.visible)

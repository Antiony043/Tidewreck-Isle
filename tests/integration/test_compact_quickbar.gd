extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> GameSession:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var session: GameSession = app.active_session
	session.set_process(false)
	return session


func test_six_slots_fit_a_content_width_strip_with_readable_icons_and_bindings() -> void:
	var session := _start()
	var bar: Quickbar = session.get_node("%Quickbar")
	assert_eq(bar.get_child_count(), 6)
	assert_between(bar.get_combined_minimum_size().x, 300.0, 340.0)
	for slot: Button in bar.get_children():
		assert_between(slot.get_combined_minimum_size().x, 44.0, 52.0)
		assert_between(slot.get_combined_minimum_size().y, 44.0, 52.0)
	assert_not_null((bar.get_child(0) as Button).icon)
	assert_not_null((bar.get_child(1) as Button).icon)
	assert_string_contains((bar.get_child(0) as Button).tooltip_text, "旧水壶")
	assert_string_contains((bar.get_child(1) as Button).tooltip_text, "救生饼干")
	assert_string_contains((bar.get_child(2) as Button).tooltip_text, "空槽")
	var amount := bar.get_child(1).get_node_or_null("Amount") as Label
	assert_not_null(amount, "堆叠数量可在格内直接看见")
	if amount != null:
		assert_eq(amount.text, "2")
		assert_eq(amount.mouse_filter, Control.MOUSE_FILTER_IGNORE)


func test_ui_and_text_preferences_keep_badges_inside_clickable_slots() -> void:
	var session := _start()
	var bar: Quickbar = session.get_node("%Quickbar")
	assert_true(bar.has_method("apply_preferences"))
	if not bar.has_method("apply_preferences"):
		return
	for ui_scale: float in [1.0, 1.25, 1.5]:
		for text_scale: float in [1.0, 1.4]:
			bar.call("apply_preferences", {"ui_scale": ui_scale, "text_scale": text_scale})
			await wait_process_frames(2)
			for slot: Button in bar.get_children():
				var binding := slot.get_node("Binding") as Label
				var amount := slot.get_node("Amount") as Label
				assert_eq(
					binding.get_theme_font_size("font_size"), roundi(14 * ui_scale * text_scale)
				)
				assert_gte(slot.size.x, 48.0 * ui_scale)
				assert_gte(slot.size.y, 48.0 * ui_scale)
				assert_true(Rect2(Vector2.ZERO, slot.size).encloses(binding.get_rect()))
				if amount.visible:
					assert_true(Rect2(Vector2.ZERO, slot.size).encloses(amount.get_rect()))
					assert_false(binding.get_rect().intersects(amount.get_rect()))


func test_remapped_binding_and_two_digit_quantity_are_not_clipped() -> void:
	var session := _start()
	var bar: Quickbar = session.get_node("%Quickbar")
	var arrows := ItemStack.new()
	arrows.instance_id = &"hud_arrows"
	arrows.definition_id = &"arrow"
	arrows.quantity = 30
	assert_true(session.supplies.inventory.add(&"pack", arrows).ok)
	assert_true(bar.bind_item(1, arrows.instance_id))
	var events := InputMap.action_get_events(&"quick_slot_2")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_BACKSPACE
	InputMap.action_erase_events(&"quick_slot_2")
	InputMap.action_add_event(&"quick_slot_2", key)
	bar.refresh()
	await wait_process_frames(2)
	var slot := bar.get_child(1) as Button
	var binding := slot.get_node_or_null("Binding") as Label
	assert_not_null(binding)
	if binding != null:
		assert_eq(binding.text, InputHints.label(&"quick_slot_2"))
		assert_true(Rect2(Vector2.ZERO, slot.size).encloses(binding.get_rect()))
		var amount := slot.get_node("Amount") as Label
		assert_eq(amount.text, "30")
		assert_true(Rect2(Vector2.ZERO, slot.size).encloses(amount.get_rect()))
		assert_false(binding.get_rect().intersects(amount.get_rect()))
	InputMap.action_erase_events(&"quick_slot_2")
	for event: InputEvent in events:
		InputMap.action_add_event(&"quick_slot_2", event)


func test_empty_canteen_shows_unavailability_without_refresh_mutating_inventory() -> void:
	var session := _start()
	var bar: Quickbar = session.get_node("%Quickbar")
	for drink: int in 2:
		assert_true(session.held_items.use_quick_item().ok)
		session.advance_simulation(1.5)
	var before := session.supplies.inventory.to_snapshot()
	bar.refresh()
	var amount := bar.get_child(0).get_node_or_null("Amount") as Label
	assert_not_null(amount)
	if amount != null:
		assert_true(amount.visible)
		assert_eq(amount.text, "空")
	assert_eq(session.supplies.inventory.to_snapshot(), before)


func test_slot_clicks_and_refresh_do_not_consume_or_start_an_action() -> void:
	var session := _start()
	var bar: Quickbar = session.get_node("%Quickbar")
	var inventory := session.supplies.inventory
	var before := inventory.to_snapshot()
	var slot := bar.get_child(1) as Button
	for click: int in 2:
		slot.pressed.emit()
		bar.refresh()
	assert_eq(bar.selected, 1)
	assert_null(session.supplies.active)
	assert_eq(inventory.to_snapshot(), before)
	assert_ne(
		slot.get_theme_stylebox("normal"), (bar.get_child(0) as Button).get_theme_stylebox("normal")
	)

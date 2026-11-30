extends "res://addons/gut/test.gd"

const APP := preload("res://tests/fixtures/isolated_app.gd")


func _start() -> GameSession:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var session: GameSession = app.active_session
	session.set_process(false)
	return session


func _key(session: GameSession, action: StringName, pressed := true) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	session._input(event)


func test_defaults_match_player_requested_layout() -> void:
	for pair: Array in [[&"interact", KEY_F], [&"inventory", KEY_E], [&"toggle_light", KEY_L]]:
		var events := InputMap.action_get_events(pair[0])
		assert_eq(events[0].physical_keycode, pair[1])
	assert_true(InputMap.has_action(&"use_item"))


func test_world_double_click_does_not_eat_selected_food() -> void:
	var s := _start()
	s.get_node("%Quickbar").select_slot(1)
	var before := s.supplies.inventory.to_snapshot()
	for double: bool in [false, true]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = Vector2(640, 360)
		event.pressed = true
		event.double_click = double
		s._unhandled_input(event)
	assert_null(s.supplies.active, "点击场景不能开始吃喝")
	assert_eq(s.supplies.inventory.to_snapshot(), before)


func test_explicit_use_requires_release_and_does_not_queue_while_busy() -> void:
	var s := _start()
	s.get_node("%Quickbar").select_slot(1)
	_key(s, &"use_item")
	assert_not_null(s.supplies.active, "R启动显式进食")
	if s.supplies.active == null:
		return
	_key(s, &"use_item")
	s.advance_simulation(1.5)
	assert_null(s.supplies.active)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_biscuit").quantity, 1)
	_key(s, &"use_item")
	s.advance_simulation(1.5)
	assert_eq(s.supplies.inventory.get_item(&"pack", &"start_biscuit").quantity, 1)
	_key(s, &"use_item", false)
	_key(s, &"use_item")
	assert_not_null(s.supplies.active)
	s.advance_simulation(1.5)
	assert_null(s.supplies.inventory.get_item(&"pack", &"start_biscuit"))


func test_inventory_key_closes_panel_without_world_interaction() -> void:
	var s := _start()
	var before := s.interaction.completed_requests
	_key(s, &"inventory")
	assert_true(s.get_node("%InventoryPanel").visible)
	_key(s, &"inventory")
	assert_false(s.get_node("%InventoryPanel").visible)
	assert_eq(s.interaction.completed_requests, before)


func test_releasing_use_during_pause_does_not_swallow_next_explicit_press() -> void:
	var s := _start()
	s.get_node("%Quickbar").select_slot(1)
	_key(s, &"use_item")
	s.set_paused(true)
	_key(s, &"use_item", false)
	s.set_paused(false)
	s.advance_simulation(1.5)
	_key(s, &"use_item")
	assert_not_null(s.supplies.active, "暂停期间释放按键后，下一次新按下应立即有效")


func test_save_menu_return_clears_use_latch_while_session_input_was_disabled() -> void:
	var app: Node = autofree(APP.instantiate())
	add_child(app)
	assert_true(app.start_game().ok)
	var s: GameSession = app.active_session
	s.set_process(false)
	s.get_node("%Quickbar").select_slot(1)
	_key(s, &"use_item")
	app._files.open()
	assert_false(s.is_processing_input())
	var release := InputEventAction.new()
	release.action = &"use_item"
	get_tree().root.push_input(release, true)
	app._files.close()
	s.advance_simulation(1.5)
	_key(s, &"use_item")
	assert_not_null(s.supplies.active, "存读档页关闭后，新按下应有效")
	await wait_process_frames(2)


func test_text_entry_keeps_letters_and_quantity_digits_out_of_game_shortcuts() -> void:
	var s := _start()
	s.open_crafting()
	s.get_node("%CraftingPanel/%Search").grab_focus()
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = KEY_C
	event.physical_keycode = KEY_C
	event.unicode = 99
	s._input(event)
	assert_true(s.get_node("%CraftingPanel").visible, "输入配方名称c不能关闭制作页")
	event.keycode = KEY_ESCAPE
	event.physical_keycode = KEY_ESCAPE
	event.unicode = 0
	s._input(event)
	assert_false(s.get_node("%CraftingPanel").visible, "编辑文本时Esc仍能退出工作区")
	s.open_inventory()
	s.get_node("%InventoryPanel/%Quantity").get_line_edit().grab_focus()
	var bar: Quickbar = s.get_node("%Quickbar")
	var before := bar.slots.duplicate()
	event.keycode = KEY_3
	event.physical_keycode = KEY_3
	event.unicode = 51
	s._input(event)
	assert_eq(bar.slots, before, "输入数量3不能把物品重新绑定到快捷栏")

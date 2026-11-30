extends "res://addons/gut/test.gd"


func test_pickaxe_is_visible_and_aims_without_changing_existing_tool_frames() -> void:
	var player: PlayerController = autofree(
		preload("res://scenes/player/player.tscn").instantiate()
	)
	add_child(player)
	player.set_physics_process(false)
	var hand: Sprite2D = player.get_node("Visual/Hand")
	player.show_held_tool(&"pickaxe")
	assert_true(hand.visible, "选中矿镐时玩家应实际持镐")
	assert_eq(hand.get_rect().size, Vector2(12, 12), "追加图集后每帧仍为 12 像素")
	player.aim_tool(player.position + Vector2(-16, 0))
	assert_lt(hand.position.x, 0.0, "镐随目标转向左侧")
	assert_true(player.get_node("Visual").flip_h)
	player.aim_tool(player.position + Vector2(16, 0))
	assert_gt(hand.position.x, 0.0, "镐随目标转向右侧")
	assert_false(player.get_node("Visual").flip_h)
	for index: int in 3:
		player.show_held_tool([&"stone_knife", &"salvage_knife", &"stone_axe"][index])
		assert_true(hand.visible)
		assert_eq(hand.frame, index, "已有刀斧仍使用原图集帧")
	player.show_held_tool(&"canteen")
	assert_false(hand.visible, "切换到非武器后不残留镐")
	player.show_held_tool(&"bow")
	assert_true(hand.visible)
	assert_eq(hand.hframes, 1)
	assert_eq(hand.get_rect().size, Vector2(16, 16))
	player.show_held_tool(&"pickaxe")
	assert_true(hand.visible)
	assert_eq(hand.hframes, 4)
	assert_eq(hand.frame, 3)
	assert_eq(hand.get_rect().size, Vector2(12, 12))

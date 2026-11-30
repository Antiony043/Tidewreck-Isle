extends "res://addons/gut/test.gd"

const PLAYER: PackedScene = preload("res://scenes/player/player.tscn")


func after_each() -> void:
	for action: StringName in [
		&"move_left", &"move_right", &"move_up", &"move_down", &"sprint", &"sneak"
	]:
		Input.action_release(action)


func _player() -> PlayerController:
	var player: PlayerController = autofree(PLAYER.instantiate())
	add_child(player)
	player.position = Vector2(200, 200)
	return player


func test_four_directions_have_distinct_rows_and_retain_facing_when_stopped() -> void:
	var player := _player()
	var visual: Sprite2D = player.get_node("Visual")
	assert_eq(visual.hframes, 6, "角色需要实际动作图集")
	assert_eq(visual.vframes, 36, "四向九种姿态独立绘制")
	var atlas := visual.texture.get_image()
	var pictures: Array[PackedByteArray] = []
	for index: int in 4:
		var pixels := atlas.get_region(Rect2i(0, index * 32, 24, 32)).get_data()
		assert_false(pixels in pictures, "每个朝向必须拥有不同的实际像素")
		pictures.append(pixels)
		Input.action_press([&"move_down", &"move_left", &"move_right", &"move_up"][index])
		await wait_physics_frames(3)
		assert_eq(visual.frame_coords.y, 4 + index, "步行四向不能只靠左右翻转")
		after_each()
		await wait_physics_frames(2)
		assert_eq(visual.frame_coords.y, index, "停下保持最后朝向")


func test_gaits_use_distinct_rows_and_preserve_confirmed_speeds() -> void:
	var player := _player()
	var visual: Sprite2D = player.get_node("Visual")
	Input.action_press(&"move_right")
	Input.action_press(&"move_down")
	for gait: StringName in [&"walk", &"sprint", &"sneak"]:
		if gait != &"walk":
			Input.action_press(gait)
		await wait_physics_frames(3)
		assert_eq(player.activity, gait)
		assert_almost_eq(
			player.velocity.length(), {&"walk": 48.0, &"sprint": 81.6, &"sneak": 26.4}[gait], 0.001
		)
		assert_eq(visual.frame_coords.y / 4, {&"walk": 1, &"sprint": 2, &"sneak": 3}[gait])
		if gait != &"walk":
			Input.action_release(gait)


func test_formal_consumption_state_drives_visual_without_advancing_or_settling_action() -> void:
	var player := _player()
	var visual: Sprite2D = player.get_node("Visual")
	var has_action := false
	for property: Dictionary in player.get_property_list():
		has_action = has_action or property.name == "personal_action"
	assert_true(has_action, "动作视觉必须读取正式 PersonalActionState")
	if not has_action:
		return
	player.show_held_tool(&"pickaxe")
	var hand: Sprite2D = player.get_node("Visual/Hand")
	for kind: StringName in [&"eat", &"drink", &"treatment", &"medicate"]:
		var action := PersonalActionState.new(kind, &"player_1", &"item_1", 1.0)
		player.set("personal_action", action)
		var before := action.to_snapshot()
		await wait_process_frames(3)
		assert_eq(
			visual.frame_coords.y / 4, 4 if kind == &"eat" else (5 if kind == &"drink" else 6)
		)
		assert_false(hand.visible, "进食用药时收起工具，结束后恢复")
		assert_eq(action.to_snapshot(), before, "视觉不修改计时、预留或结算")
		var frame := visual.frame
		await wait_process_frames(3)
		assert_eq(visual.frame, frame, "正式剩余时长冻结时动画也冻结")
		action.remaining_duration = 0.45
		await wait_process_frames(2)
		assert_ne(visual.frame, frame, "动作推进后姿态实际变化")
	player.set("personal_action", null)
	await wait_process_frames(2)
	assert_true(hand.visible)
	assert_eq(visual.frame_coords.y / 4, 0)


func test_search_and_craft_have_six_distinct_four_direction_poses_with_fixed_cell_size() -> void:
	var player := _player()
	var visual: Sprite2D = player.get_node("Visual")
	var atlas := visual.texture.get_image()
	assert_eq(atlas.get_size(), Vector2i(144, 1152), "扩展图集不能放大角色格子")
	for kind: StringName in [&"search", &"craft"]:
		var group := 7 if kind == &"search" else 8
		player.personal_action = PersonalActionState.new(kind, &"player_1", &"target", 12.0)
		for facing: int in 4:
			player._face([Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT, Vector2.UP][facing])
			var pictures: Array[PackedByteArray] = []
			for phase: int in 6:
				player.personal_action.remaining_duration = 12.0 - (float(phase) + 0.1) / 6.0
				player._refresh_animation()
				assert_eq(visual.frame_coords, Vector2i(phase, group * 4 + facing))
				var pixels := (
					atlas
					. get_region(Rect2i(phase * 24, (group * 4 + facing) * 32, 24, 32))
					. get_data()
				)
				assert_false(pixels in pictures, "翻找与加工的六帧须有实际像素变化")
				pictures.append(pixels)


func test_search_and_craft_loop_from_formal_elapsed_time_and_restore_without_a_visual_clock(
) -> void:
	var player := _player()
	var visual: Sprite2D = player.get_node("Visual")
	player.show_held_tool(&"pickaxe")
	var hand: Sprite2D = player.get_node("Visual/Hand")
	for kind: StringName in [&"search", &"craft"]:
		var action := PersonalActionState.new(kind, &"player_1", &"target", 12.0)
		action.remaining_duration = 11.6
		player.personal_action = action
		var before := action.to_snapshot()
		await wait_process_frames(2)
		var frame := visual.frame_coords
		assert_eq(frame.x, 2)
		assert_false(hand.visible, "翻找与制作时收起另持工具")
		player.input_blocked = true
		player._process(10.0)
		assert_eq(visual.frame_coords, frame, "暂停及视图帧推进不能改写正式动作进度")
		assert_eq(action.to_snapshot(), before)
		action.remaining_duration -= 1.0
		player._refresh_animation()
		assert_eq(visual.frame_coords, frame, "长动作按正式已过时长循环，不在早期停住")
		action.remaining_duration -= 0.2
		player._refresh_animation()
		assert_ne(visual.frame_coords, frame)
		var restored := PersonalActionState.new()
		assert_true(restored.restore(action.to_snapshot()).ok)
		player.personal_action = restored
		frame = visual.frame_coords
		player._process(10.0)
		assert_eq(visual.frame_coords, frame, "读档姿态直接读取恢复后的正式时长")
		player.personal_action.settled = true
		player._refresh_animation()
		assert_eq(visual.frame_coords.y / 4, 0, "结算后立即退出动作姿态")
	player.personal_action = null
	player._refresh_animation()
	assert_true(hand.visible, "取消后恢复工具")
	assert_eq(visual.frame_coords.y / 4, 0)


func test_blocked_player_still_synchronizes_camera_and_visual_after_relocation() -> void:
	var player := _player()
	player.input_blocked = true
	player.position = Vector2(211.35, 198.65)
	await wait_physics_frames(2)
	var visual: Sprite2D = player.get_node("Visual")
	var camera: Camera2D = player.get_node("Camera2D")
	var sampled := (player.global_position * 2.0).round() * 0.5
	assert_eq(visual.global_position, sampled + Vector2(0, -12))
	assert_eq(camera.global_position, sampled)
	assert_almost_eq(player.position.x, 211.35, 0.001, "渲染取整不能写回物理坐标")
	assert_false(camera.position_smoothing_enabled)


func test_movement_toggles_are_mutually_exclusive_and_pause_clears_them() -> void:
	var player := _player()
	assert_true(player.has_method("toggle_movement"), "切换模式需有受会话输入屏蔽的明确入口")
	if not player.has_method("toggle_movement"):
		return
	player.set("sprint_toggle", true)
	player.set("sneak_toggle", true)
	Input.action_press(&"move_right")
	player.call("toggle_movement", &"sprint")
	await wait_physics_frames(3)
	assert_eq(player.activity, &"sprint")
	assert_almost_eq(player.velocity.length(), 81.6, 0.001)
	player.call("toggle_movement", &"sneak")
	await wait_physics_frames(3)
	assert_eq(player.activity, &"sneak")
	assert_almost_eq(player.velocity.length(), 26.4, 0.001)
	player.call("toggle_movement", &"sneak")
	await wait_physics_frames(3)
	assert_eq(player.activity, &"walk", "关闭潜行不能让之前的疾跑重新生效")
	player.call("toggle_movement", &"sprint")
	player.input_blocked = true
	player.call("toggle_movement", &"sneak")
	await wait_physics_frames(3)
	assert_eq(player.velocity, Vector2.ZERO)
	player.input_blocked = false
	await wait_physics_frames(3)
	assert_eq(player.activity, &"walk", "暂停/面板关闭后不会残留切换状态")
	assert_almost_eq(player.velocity.length(), 48.0, 0.001)

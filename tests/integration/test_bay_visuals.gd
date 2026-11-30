extends "res://addons/gut/test.gd"

const HIDDEN := Vector2(1500, 1500)
const START := Vector2(600, 600)


func _actor(dog: bool) -> BayRaider:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(96, 96)
	grid._terrain.resize(96 * 96)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var actor: BayRaider = autofree(BayRaider.new())
	add_child(actor)
	actor.setup(dog, START, NavigationService.new(grid))
	return actor


func _assert_snapshot_shape(snapshot: Dictionary) -> void:
	var keys := snapshot.keys()
	keys.sort()
	assert_eq(
		keys,
		[
			"at",
			"attention",
			"barricade",
			"cooldown",
			"dog",
			"hp",
			"interest",
			"player",
			"spawn",
			"strike",
			"visible",
			"windup"
		],
		"守湾表现不能扩充正式快照"
	)


func _assert_restored_pose(actor: BayRaider) -> void:
	var snapshot := actor.to_snapshot().duplicate(true)
	_assert_snapshot_shape(snapshot)
	var restored := _actor(actor.dog)
	assert_true(restored.restore(snapshot, actor.dog, actor._nav))
	assert_eq(restored.to_snapshot(), snapshot)
	if actor.visible:
		assert_eq(restored.frame_coords, actor.frame_coords, "读档按正式前摇/冷却余时恢复姿态")


func test_real_step_uses_existing_four_direction_atlases_and_preserves_travel_speeds() -> void:
	var directions := [Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT, Vector2.UP]
	for dog: bool in [false, true]:
		for direction: int in directions.size():
			var actor := _actor(dog)
			assert_eq(
				actor.texture.resource_path,
				(
					"res://assets/sprites/animals/wild_dog.svg"
					if dog
					else "res://assets/sprites/characters/human_scavenger.svg"
				)
			)
			assert_eq(actor.hframes, 6)
			assert_eq(actor.vframes, 36)
			assert_eq(actor.offset, Vector2(0, -9 if dog else -12))
			assert_eq(actor.health, 45.0 if dog else 65.0)
			var goal: Vector2 = START + directions[direction] * 128.0
			var columns: Array[int] = []
			for tick: int in 8:
				assert_eq(actor.step(0.1, HIDDEN, goal), &"")
				assert_eq(actor.frame_coords.y, 4 + direction, "移动须从实际路径方向选帧")
				assert_false(actor.flip_h, "独立四向图不能叠旧左右翻转")
				if not columns.has(actor.frame_coords.x):
					columns.append(actor.frame_coords.x)
			assert_gt(columns.size(), 1, "真实步程必须交替步态")
			assert_almost_eq(
				START.distance_to(actor.position), (2.8 if dog else 2.2) * 16.0 * 0.8, 0.001
			)


func test_blocked_path_stops_legs_and_zero_step_does_not_advance_a_hurt_pose() -> void:
	for dog: bool in [false, true]:
		var actor := _actor(dog)
		var goal := START + Vector2.RIGHT * 128.0
		actor.step(0.1, HIDDEN, goal)
		actor._nav.set_footprint(Rect2i(36, 36, 3, 3), true)
		var blocked_at := actor.position
		actor.step(0.1, HIDDEN, goal)
		var stopped_frame := actor.frame_coords
		assert_eq(stopped_frame.y / 4, 0)
		for tick: int in 4:
			actor.step(0.1, HIDDEN, goal)
			assert_eq(actor.position, blocked_at)
			assert_eq(actor.frame_coords, stopped_frame, "封路不能原地空踩")
		actor.receive_hit(1.0, START + Vector2.LEFT * 16.0)
		assert_eq(actor.health, 44.0 if dog else 64.0)
		assert_eq(actor.frame_coords.y / 4, 6, "受击须有正式图集的后仰轮廓")
		var hurt_frame := actor.frame_coords
		var snapshot := actor.to_snapshot().duplicate(true)
		for tick: int in 4:
			actor.step(0.0, HIDDEN, goal)
			assert_eq(actor.frame_coords, hurt_frame)
			assert_eq(actor.to_snapshot(), snapshot)
		actor.step(0.1, HIDDEN, goal)
		assert_ne(actor.frame_coords, hurt_frame, "受击短姿态随真实step推进")
		actor.step(0.1, HIDDEN, goal)
		assert_eq(actor.frame_coords.y / 4, 0)


func test_windup_and_release_face_locked_strike_and_restore_from_formal_remaining() -> void:
	for dog: bool in [false, true]:
		var actor := _actor(dog)
		var target := START + Vector2.UP * 16.0
		var dodged := START + Vector2.RIGHT * 16.0
		var duration := 0.6 if dog else 0.9
		assert_eq(actor.step(0.0, target, HIDDEN), &"", "保留原0秒可开始前摇语义")
		assert_eq(actor.windup, duration)
		assert_eq(actor.frame_coords, Vector2i(0, 15))
		var snapshot := actor.to_snapshot().duplicate(true)
		actor.step(0.0, dodged, HIDDEN)
		assert_eq(actor.to_snapshot(), snapshot)
		assert_eq(actor.frame_coords, Vector2i(0, 15))
		assert_eq(actor.step(duration * 0.5, dodged, HIDDEN), &"")
		assert_almost_eq(actor.windup, duration * 0.5, 0.000001)
		assert_eq(actor.frame_coords.y, 15, "前摇只向原strike_at，不跟随闪避玩家转头")
		assert_gt(actor.frame_coords.x, 0)
		assert_eq(actor.strike_at, target)
		_assert_restored_pose(actor)
		assert_eq(actor.step(actor.windup, dodged, HIDDEN), &"", "移出锁点仍按原规则闪避")
		assert_eq(actor.cooldown, 2.0 if dog else 3.0)
		assert_eq(actor.frame_coords, Vector2i(0, 19), "挥空也应展示朝原锁点的出手")
		_assert_restored_pose(actor)
		assert_eq(actor.step(0.2, target, HIDDEN), &"")
		assert_eq(actor.frame_coords.y, 23, "正式冷却推进至收招")
		assert_almost_eq(actor.cooldown, (2.0 if dog else 3.0) - 0.2, 0.000001)
		_assert_restored_pose(actor)
		assert_eq(actor.position, START, "动作表现不能移动演员")


func test_visible_strike_keeps_original_hit_budget_retreat_and_hidden_death() -> void:
	for dog: bool in [false, true]:
		var actor := _actor(dog)
		var target := START + Vector2.RIGHT * 16.0
		actor.step(0.0, target, HIDDEN)
		assert_eq(actor.step(actor.windup, target, HIDDEN), &"player")
		assert_eq(actor.frame_coords.y, 18)
		assert_eq(actor.step(0.1, target, HIDDEN), &"", "冷却不能重复命中")
		var waiting := _actor(dog)
		waiting.attack_allowed = false
		waiting.waiting_at = START + Vector2.LEFT * 64.0
		waiting.step(0.1, target, HIDDEN)
		assert_eq(waiting.windup, 0.0)
		assert_eq(waiting.frame_coords.y, 5, "没有攻击资格时仍按原规则退到等待点")
		actor.position += Vector2.RIGHT * 64.0
		actor.health = 8.0 if dog else 12.0
		var retreat_start := actor.position
		assert_eq(actor.step(0.5, target, HIDDEN), &"")
		assert_eq(actor.windup, 0.0)
		assert_eq(actor.frame_coords.y, 5)
		assert_almost_eq(
			retreat_start.distance_to(actor.position), (2.8 if dog else 2.2) * 16.0 * 0.5, 0.001
		)
		actor.receive_hit(100.0, target)
		assert_eq(actor.health, 0.0)
		assert_false(actor.visible, "守湾演员死亡仍直接隐藏，不新增尸体规则")
		var snapshot := actor.to_snapshot().duplicate(true)
		assert_eq(actor.step(10.0, target, HIDDEN), &"")
		assert_eq(actor.to_snapshot(), snapshot)
		_assert_restored_pose(actor)

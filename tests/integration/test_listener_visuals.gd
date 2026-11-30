extends "res://addons/gut/test.gd"

const HIDDEN := Vector2(1500, 1500)
var dark: Array[Vector2] = []


func _listener() -> MarshListener:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(96, 96)
	grid._terrain.resize(96 * 96)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var entity := WorldEntityState.new()
	entity.instance_id = &"visual_listener"
	entity.kind = &"listener"
	entity.position = Vector2(600, 600)
	var actor: MarshListener = autofree(MarshListener.new())
	add_child(actor)
	actor.setup(
		entity,
		load("res://data/enemies/listener.tres"),
		NavigationService.new(grid),
		entity.position
	)
	return actor


func test_four_direction_steps_match_actual_travel_without_changing_speed() -> void:
	var directions := [Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT, Vector2.UP]
	for direction: int in directions.size():
		var actor := _listener()
		var start := actor.position
		actor.phase = &"return"
		actor.home = start + directions[direction] * 128.0
		var sprite: Sprite2D = actor.get("_sprite")
		var columns: Array[int] = []
		for tick: int in 8:
			actor.advance(0.1, HIDDEN, true, dark)
			assert_eq(sprite.frame_coords.y % 4, direction)
			if not columns.has(sprite.frame_coords.x):
				columns.append(sprite.frame_coords.x)
		assert_gt(columns.size(), 1, "蹑行须有与实际位移一致的交替足步")
		assert_almost_eq(start.distance_to(actor.position), 2.6 * 16.0 * 0.8, 0.001)


func test_warning_pose_restores_from_formal_remaining_and_freezes_without_time() -> void:
	var actor := _listener()
	actor.phase = &"warning"
	actor.remaining = 0.8
	actor.facing = Vector2.LEFT
	actor._strike_at = actor.position + Vector2.LEFT * 12.0
	actor.advance(0.1, HIDDEN, true, dark)
	var sprite: Sprite2D = actor.get("_sprite")
	var early_frame := sprite.frame_coords
	var snapshot := actor.to_snapshot().duplicate(true)
	actor.advance(0.35, HIDDEN, true, dark)
	assert_eq(actor.phase, &"warning")
	assert_almost_eq(actor.remaining, 0.35, 0.000001)
	assert_ne(sprite.frame_coords, early_frame, "挥爪前摇不能只有变色")
	assert_true(actor.restore(snapshot).ok)
	assert_eq(sprite.frame_coords, early_frame)
	for tick: int in 5:
		actor.advance(0.0, HIDDEN, true, dark)
		assert_eq(sprite.frame_coords, early_frame)
		assert_eq(actor.to_snapshot(), snapshot)


func test_hit_is_visible_and_death_remains_take_priority_without_new_save_state() -> void:
	var actor := _listener()
	var sprite: Sprite2D = actor.get("_sprite")
	var idle_frame := sprite.frame_coords
	actor.receive_hit(1.0, HIDDEN)
	assert_eq(actor.health, 69.0)
	assert_ne(sprite.frame_coords, idle_frame, "非致命受击须立即有可辨姿态")
	var hurt_frame := sprite.frame_coords
	var before := actor.to_snapshot().duplicate(true)
	assert_false(before.has("animation_time"))
	assert_false(before.has("hurt_left"))
	actor.advance(0.0, HIDDEN, true, dark)
	assert_eq(actor.to_snapshot(), before)
	assert_eq(sprite.frame_coords, hurt_frame)
	actor.receive_hit(1000.0, actor.position)
	assert_eq(actor.entity.kind, &"container")
	assert_eq(actor.phase, &"dead")
	assert_ne(sprite.frame_coords, hurt_frame, "死亡应覆盖尚未结束的受击")
	var corpse_frame := sprite.frame_coords
	actor.show_remains()
	assert_ne(sprite.frame_coords, corpse_frame, "遗体与骨骸使用独立轮廓")


func test_close_target_attack_pose_faces_the_locked_strike_without_rewriting_facing() -> void:
	var actor := _listener()
	actor.facing = Vector2.DOWN
	var target := actor.position + Vector2.LEFT * 12.0
	watch_signals(actor)
	actor.advance(0.1, target, false, dark)
	assert_eq(actor.phase, &"warning", "两米内真实感知入口允许发现侧后方玩家")
	assert_eq(actor._strike_at, target)
	var sprite: Sprite2D = actor.get("_sprite")
	assert_eq(sprite.frame_coords.y % 4, 1, "前摇图形应朝向左侧真实锁点")
	assert_eq(actor.facing, Vector2.DOWN, "表现不能回写正式感知朝向")
	actor.advance(0.8, target, false, dark)
	assert_signal_emit_count(actor, "struck_player", 1)
	assert_eq(actor.phase, &"recover")
	assert_eq(sprite.frame_coords.y % 4, 1, "挥击/收招仍朝原落点")
	assert_eq(actor.facing, Vector2.DOWN)

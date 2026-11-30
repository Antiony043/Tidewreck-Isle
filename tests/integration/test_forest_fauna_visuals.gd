extends "res://addons/gut/test.gd"

const HIDDEN := Vector2(1500, 1500)


func _actor(kind: StringName) -> Dictionary:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(96, 96)
	grid._terrain.resize(96 * 96)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var world := WorldState.new()
	var entity := WorldEntityState.new()
	entity.instance_id = StringName("visual_" + String(kind))
	entity.kind = kind
	entity.position = Vector2(600, 600)
	assert_true(world.entities.register(entity).ok)
	var actor: Variant = ForestBoar.new() if kind == &"boar" else ForestDeer.new()
	autofree(actor)
	add_child(actor)
	actor.setup(
		entity,
		load("res://data/enemies/" + String(kind) + ".tres"),
		NavigationService.new(grid),
		world
	)
	return {"actor": actor, "world": world}


func test_actual_travel_animates_all_four_directions_without_changing_speed() -> void:
	var directions := [Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT, Vector2.UP]
	for kind: StringName in [&"boar", &"deer"]:
		for direction: int in directions.size():
			var fixture := _actor(kind)
			var actor: Variant = fixture.actor
			var start: Vector2 = actor.position
			if kind == &"boar":
				actor.home = start + directions[direction] * 128.0
				actor.phase = &"return"
			else:
				actor.flee_goal = start + directions[direction] * 128.0
				actor.phase = &"roam"
			var sprite: Sprite2D = actor.get("_sprite")
			var columns: Array[int] = []
			for tick: int in 8:
				actor.advance(0.1, HIDDEN, false, true)
				assert_eq(sprite.frame_coords.y % 4, direction, String(kind))
				if not columns.has(sprite.frame_coords.x):
					columns.append(sprite.frame_coords.x)
			assert_gt(columns.size(), 1, "实际位移必须出现交替步态：" + String(kind))
			var speed := 2.0 if kind == &"boar" else 0.6
			assert_almost_eq(start.distance_to(actor.position), speed * 16.0 * 0.8, 0.001)


func test_blocked_travel_stops_legs_instead_of_walking_in_place() -> void:
	for kind: StringName in [&"boar", &"deer"]:
		var fixture := _actor(kind)
		var actor: Variant = fixture.actor
		var start: Vector2 = actor.position
		actor._nav.set_footprint(Rect2i(38, 35, 1, 6), true)
		actor._nav.set_footprint(Rect2i(35, 35, 1, 6), true)
		actor._nav.set_footprint(Rect2i(35, 35, 4, 1), true)
		actor._nav.set_footprint(Rect2i(35, 40, 4, 1), true)
		if kind == &"boar":
			actor.home = start + Vector2.RIGHT * 128.0
			actor.phase = &"return"
		else:
			actor.flee_goal = start + Vector2.RIGHT * 128.0
			actor.phase = &"roam"
		var sprite: Sprite2D = actor.get("_sprite")
		actor.advance(0.1, HIDDEN, false, true)
		var stationary_column := sprite.frame_coords.x
		for tick: int in 6:
			actor.advance(0.1, HIDDEN, false, true)
			assert_eq(actor.position, start)
			assert_eq(sprite.frame_coords.x, stationary_column, "不可达目标不能空踩步态")


func test_dead_and_remains_have_distinct_silhouettes_and_restore_without_new_fields() -> void:
	for kind: StringName in [&"boar", &"deer"]:
		var fixture := _actor(kind)
		var actor: Variant = fixture.actor
		actor.receive_hit(1000.0, actor.position + Vector2.RIGHT)
		var sprite: Sprite2D = actor.get("_sprite")
		var corpse_frame := sprite.frame_coords
		actor.show_remains()
		assert_ne(sprite.frame_coords, corpse_frame, "残骸必须有独立轮廓：" + String(kind))
		var remains_frame := sprite.frame_coords
		var snapshot: Dictionary = actor.to_snapshot().duplicate(true)
		assert_false(snapshot.has("animation_time"))
		assert_false(snapshot.has("stride"))
		assert_true(actor.restore(snapshot, fixture.world).ok)
		assert_eq(actor.to_snapshot(), snapshot)
		assert_eq(sprite.frame_coords, remains_frame)


func test_repeated_view_queries_and_zero_elapsed_time_do_not_advance_a_pose() -> void:
	for kind: StringName in [&"boar", &"deer"]:
		var fixture := _actor(kind)
		var actor: Variant = fixture.actor
		actor.receive_hit(1.0, actor.position + Vector2.LEFT * 20.0)
		var sprite: Sprite2D = actor.get("_sprite")
		var frame := sprite.frame_coords
		var snapshot: Dictionary = actor.to_snapshot().duplicate(true)
		for tick: int in 8:
			actor.advance(0.0, HIDDEN, false, true)
			assert_eq(sprite.frame_coords, frame)
			assert_eq(actor.to_snapshot(), snapshot)


func test_boar_warning_pose_follows_formal_remaining_and_restores_exactly() -> void:
	var fixture := _actor(&"boar")
	var actor: ForestBoar = fixture.actor
	actor.phase = &"warning"
	actor.remaining = 0.9
	actor.facing = Vector2.RIGHT
	actor._charge_direction = Vector2.RIGHT
	actor.advance(0.15, HIDDEN, false, true)
	var sprite: Sprite2D = actor.get("_sprite")
	var early_frame := sprite.frame_coords
	var snapshot := actor.to_snapshot().duplicate(true)
	actor.advance(0.3, HIDDEN, false, true)
	assert_eq(actor.phase, &"warning")
	assert_almost_eq(actor.remaining, 0.45, 0.000001)
	assert_ne(sprite.frame_coords, early_frame, "前摇须随正式剩余时长推进")
	assert_true(actor.restore(snapshot, fixture.world).ok)
	assert_eq(sprite.frame_coords, early_frame, "读档从正式余时恢复前摇，不能重新从第0帧起手")
	assert_eq(actor.to_snapshot(), snapshot)

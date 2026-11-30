extends "res://addons/gut/test.gd"

const HOME := Vector2i(42, 29)
const ROOM := Rect2i(36, 24, 18, 14)
const HIDDEN := Vector2(2200, 2200)


func _actor() -> CaveWarden:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(96, 96)
	grid._layout = load("res://data/world/island_layout.tres")
	grid._terrain.resize(96 * 96)
	grid._terrain.fill(WorldGrid.Terrain.ROCK)
	for floor_area: Rect2i in grid._layout.caves[0].floors:
		for y: int in range(floor_area.position.y, floor_area.end.y):
			for x: int in range(floor_area.position.x, floor_area.end.x):
				grid._terrain[y * 96 + x] = WorldGrid.Terrain.PATH
	var entity := WorldEntityState.new()
	entity.instance_id = &"warden_unit_01"
	entity.kind = &"warden"
	entity.position = grid.cell_to_world(HOME)
	var definition := EnemyDefinition.new()
	definition.definition_id = &"e_warden"
	definition.max_health = 240.0
	var actor: CaveWarden = autofree(CaveWarden.new())
	add_child(actor)
	actor.setup(entity, definition, NavigationService.new(grid))
	watch_signals(actor)
	return actor


func test_full_chest_warning_then_half_second_pounce_and_one_precommitted_heavy_hit() -> void:
	var actor: CaveWarden = _actor()
	var target: Vector2 = actor.position + Vector2.DOWN * 48.0
	actor.advance(0.39, target, false)
	assert_eq(actor.phase, &"rest")
	actor.advance(0.02, target, false)
	assert_eq(actor.phase, &"warning")
	var origin: Vector2 = actor.position
	actor.advance(1.19, target, false)
	assert_eq(actor.position, origin)
	assert_signal_emit_count(actor, "heavy_strike", 0)
	actor.advance(0.02, target, false)
	assert_eq(actor.phase, &"pounce")
	actor.advance(0.48, target, false)
	assert_signal_emit_count(actor, "heavy_strike", 0)
	var observed: Array = []
	actor.heavy_strike.connect(
		func(who: Variant, _at: Vector2, damage: float) -> void:
			observed.append([who.phase, who.remaining, who.position, who.entity.position, damage])
	)
	actor.advance(0.02, target, false)
	assert_signal_emit_count(actor, "heavy_strike", 1)
	if observed.is_empty():
		return
	assert_eq(observed[0][0], &"recover")
	assert_eq(observed[0][1], 1.8)
	assert_eq(observed[0][2], observed[0][3], "命中回调保存时实体位置已是扑进终点")
	assert_eq(observed[0][4], 28.0)
	assert_almost_eq(actor.position.distance_to(origin), 25.6, 0.0001)
	actor.advance(1.7, target, false)
	assert_eq(actor.phase, &"recover")
	assert_signal_emit_count(actor, "heavy_strike", 1)


func test_locked_pounce_does_not_track_sidestep_and_actual_dodge_avoids_heavy_hit() -> void:
	var actor: CaveWarden = _actor()
	var origin: Vector2 = actor.position
	var locked := origin + Vector2.DOWN * 48.0
	actor.advance(0.41, locked, false)
	actor.advance(1.2, locked + Vector2.RIGHT * 64.0, false)
	actor.advance(0.51, locked + Vector2.RIGHT * 64.0, false)
	assert_almost_eq(actor.position.x, origin.x, 0.00001)
	assert_almost_eq(actor.position.y, origin.y + 25.6, 0.0001)
	assert_signal_emit_count(actor, "heavy_strike", 0)
	assert_eq(actor.phase, &"recover")


func test_only_true_sight_within_three_metres_can_start_and_melee_grant_is_required() -> void:
	var actor: CaveWarden = _actor()
	actor.attack_allowed = false
	var target: Vector2 = actor.position + Vector2.DOWN * 48.0
	actor.advance(0.5, target, false)
	assert_ne(actor.phase, &"warning")
	assert_signal_emit_count(actor, "heavy_strike", 0)
	actor.attack_allowed = true
	actor.advance(0.01, target, false)
	assert_eq(actor.phase, &"warning")
	var far: CaveWarden = _actor()
	far.advance(0.41, far.position + Vector2.DOWN * 64.0, false)
	assert_eq(far.phase, &"chase")
	assert_signal_emit_count(far, "heavy_strike", 0)


func test_noise_has_real_in_room_source_and_hit_does_not_cancel_warning() -> void:
	var actor: CaveWarden = _actor()
	actor.hear_noise(Vector2(800, 640), 24.0)
	assert_eq(actor.phase, &"rest", "室外走廊声源不得改写领地目标")
	assert_eq(actor.last_known, actor.home)
	var source: Vector2 = actor._nav.grid.cell_to_world(Vector2i(49, 30))
	actor.hear_noise(source, 24.0)
	assert_eq(actor.phase, &"search")
	assert_eq(actor.last_known, source)
	actor.advance(2.0, HIDDEN, false)
	assert_signal_emit_count(actor, "heavy_strike", 0)
	var hurt: CaveWarden = _actor()
	var target: Vector2 = hurt.position + Vector2.DOWN * 32.0
	hurt.advance(0.01, target, false)
	hurt.receive_hit(8.0, target)
	assert_eq(hurt.health, 232.0)
	assert_eq(hurt.phase, &"warning")
	hurt.advance(1.71, target, false)
	assert_signal_emit_count(hurt, "heavy_strike", 1)


func test_mid_warning_and_cooling_restore_keep_one_pending_hit_without_replay() -> void:
	var actor: CaveWarden = _actor()
	var target: Vector2 = actor.position + Vector2.DOWN * 48.0
	actor.advance(0.41, target, false)
	actor.advance(0.6, target, false)
	var data: Dictionary = actor.to_snapshot()
	var resumed: CaveWarden = _actor()
	resumed.entity.position = actor.entity.position
	assert_true(resumed.restore(data).ok)
	assert_eq(resumed.to_snapshot(), data)
	resumed.advance(1.2, target, false)
	assert_signal_emit_count(resumed, "heavy_strike", 1)
	var cooling: Dictionary = resumed.to_snapshot()
	var again: CaveWarden = _actor()
	again.entity.position = resumed.entity.position
	assert_true(again.restore(cooling).ok)
	again.advance(0.5, HIDDEN, false)
	assert_signal_emit_count(again, "heavy_strike", 0)
	assert_eq(again.phase, &"recover")


func test_death_cancels_pending_strike_once_without_creating_loot_or_replacing_identity() -> void:
	var actor: CaveWarden = _actor()
	var id: StringName = actor.entity.instance_id
	actor.advance(0.01, actor.position + Vector2.DOWN * 16.0, false)
	actor.receive_hit(300.0, actor.position)
	actor.receive_hit(300.0, actor.position)
	actor.advance(10.0, actor.position, false)
	assert_signal_emit_count(actor, "died", 1)
	assert_signal_emit_count(actor, "heavy_strike", 0)
	assert_eq(actor.entity.instance_id, id)
	assert_eq(actor.entity.kind, &"container")
	actor.show_remains()
	assert_eq(actor.entity.instance_id, id)
	assert_eq(actor.health, 0.0)


func test_real_room_path_uses_door_and_a_new_closed_gap_cannot_be_bypassed_outside_territory(
) -> void:
	var open: CaveWarden = _actor()
	var wall: Array[Vector2i] = []
	for y: int in range(ROOM.position.y, ROOM.end.y):
		if y != 32:
			wall.append(Vector2i(46, y))
	open._nav.set_cells(wall, true)
	var goal := open._nav.grid.cell_to_world(Vector2i(50, 29))
	open.hear_noise(goal, 24.0)
	var greatest_y := open.position.y
	for i: int in 95:
		open.advance(0.1, HIDDEN, false)
		greatest_y = maxf(greatest_y, open.position.y)
		assert_true(ROOM.has_point(open._nav.grid.world_to_cell(open.position)))
	assert_gt(greatest_y, 515.0, "真实路线必须经过第32行门洞")
	assert_almost_eq(open.position.distance_to(goal), 0.0, 0.0001)
	var closed: CaveWarden = _actor()
	closed._nav.set_cells(wall, true)
	closed.hear_noise(goal, 24.0)
	closed.advance(0.2, HIDDEN, false)
	closed._nav.set_cells([Vector2i(46, 32)], true)
	closed.advance(5.0, HIDDEN, false)
	assert_lt(closed.position.x, 46.0 * 16.0)
	assert_true(ROOM.has_point(closed._nav.grid.world_to_cell(closed.position)))
	assert_signal_emit_count(closed, "heavy_strike", 0)


func test_new_solid_tile_during_pounce_blocks_every_motion_sample_and_the_actual_heavy_los(
) -> void:
	var actor: CaveWarden = _actor()
	var target := actor.position + Vector2.DOWN * 48.0
	actor.advance(0.41, target, false)
	actor.advance(1.2, target, false)
	assert_eq(actor.phase, &"pounce")
	actor._nav.set_cells([HOME + Vector2i.DOWN], true)
	actor.advance(0.51, target, false)
	assert_lt(actor.position.y, 30.0 * 16.0, "0.5秒短扑不能越过刚出现的实心格")
	assert_eq(actor.phase, &"recover")
	assert_signal_emit_count(actor, "heavy_strike", 0)
	var impact: CaveWarden = _actor()
	var near := impact.position + Vector2.DOWN * 32.0
	impact.advance(0.01, near, false)
	var pending := impact.to_snapshot()
	pending.phase = "pounce"
	pending.remaining = 0.0
	assert_true(impact.restore(pending).ok)
	impact._nav.set_cells([HOME + Vector2i.DOWN], true)
	impact.advance(0.01, impact.position + Vector2.DOWN * 24.0, false)
	assert_signal_emit_count(impact, "heavy_strike", 0, "实际距离够但被墙隔开，不能命中")


func test_room_exit_cues_cannot_pull_warden_out_and_lost_player_keeps_four_twelve_memory() -> void:
	var actor: CaveWarden = _actor()
	var outside := actor._nav.grid.cell_to_world(Vector2i(49, 39))
	actor.hear_noise(outside, 24.0)
	actor.receive_hit(1.0, outside)
	actor.advance(1.0, outside, false)
	assert_eq(actor.last_known, actor.home)
	assert_eq(actor.phase, &"rest")
	var seen := actor.position + Vector2.DOWN * 64.0
	actor.advance(0.41, seen, false)
	assert_eq(actor.phase, &"chase")
	actor.advance(1.0, outside, false)
	assert_eq(actor.phase, &"chase")
	assert_eq(actor.last_known, seen)
	actor.advance(3.05, HIDDEN, false)
	assert_eq(actor.phase, &"search")
	assert_gt(actor.remaining, 11.8)
	actor.advance(12.1, HIDDEN, false)
	assert_true(actor.phase in [&"return", &"rest"])
	assert_eq(actor.last_known, seen)
	assert_true(ROOM.has_point(actor._nav.grid.world_to_cell(actor.position)))
	assert_signal_emit_count(actor, "heavy_strike", 0)


func test_waiting_moves_only_on_visible_target_and_hidden_central_slots_do_not_leak() -> void:
	var actor: CaveWarden = _actor()
	actor.attack_allowed = false
	actor.waiting_at = actor.home + Vector2.LEFT * 32.0
	var seen := actor.home + Vector2.DOWN * 64.0
	actor.advance(0.45, seen, false)
	var before := actor.position
	actor.waiting_at = actor.home + Vector2.RIGHT * 96.0
	actor.advance(0.2, HIDDEN, false)
	assert_gt(actor.position.y, before.y + 2.0)
	assert_eq(actor.last_known, seen)
	assert_signal_emit_count(actor, "heavy_strike", 0)
	actor.waiting_at = actor._nav.grid.cell_to_world(Vector2i(49, 40))
	actor.advance(0.1, seen, false)
	assert_true(ROOM.has_point(actor._nav.grid.world_to_cell(actor.position)))


func test_cave_sight_is_seven_metres_with_real_cone_close_recognition_and_only_grass_sneak(
) -> void:
	var far: CaveWarden = _actor()
	far.facing = Vector2.RIGHT
	far.advance(0.5, far.home + Vector2.RIGHT * 128.0, false)
	assert_eq(far.phase, &"rest")
	var near: CaveWarden = _actor()
	near.facing = Vector2.RIGHT
	near.advance(0.41, near.home + Vector2.RIGHT * 96.0, false)
	assert_eq(near.phase, &"chase")
	var behind: CaveWarden = _actor()
	behind.advance(0.5, behind.home + Vector2.RIGHT * 64.0, false)
	assert_eq(behind.phase, &"rest")
	behind.advance(0.01, behind.home + Vector2.RIGHT * 24.0, false)
	assert_eq(behind.phase, &"warning", "贴身2米立即识别，可在视锥后")
	var grass: CaveWarden = _actor()
	var target := grass.home + Vector2.RIGHT * 80.0
	var cell := grass._nav.grid.world_to_cell(target)
	grass.facing = Vector2.RIGHT
	grass._nav.grid._terrain[cell.y * 96 + cell.x] = WorldGrid.Terrain.GRASS
	grass.advance(0.5, target, true)
	assert_eq(grass.phase, &"rest")
	grass._nav.grid._terrain[cell.y * 96 + cell.x] = WorldGrid.Terrain.PATH
	grass.advance(0.41, target, true)
	assert_eq(grass.phase, &"chase")


func test_zero_warning_and_zero_pounce_restore_settle_once_and_cooling_save_does_not_repeat(
) -> void:
	var actor: CaveWarden = _actor()
	var target := actor.position + Vector2.DOWN * 16.0
	actor.advance(0.01, target, false)
	var warning := actor.to_snapshot()
	warning.remaining = 0.0
	var pending: CaveWarden = _actor()
	assert_true(pending.restore(warning).ok)
	pending.advance(0.49, target, false)
	assert_signal_emit_count(pending, "heavy_strike", 0)
	var rush := pending.to_snapshot()
	rush.remaining = 0.0
	var zero: CaveWarden = _actor()
	zero.entity.position = pending.entity.position
	assert_true(zero.restore(rush).ok)
	zero.advance(0.01, target, false)
	assert_signal_emit_count(zero, "heavy_strike", 1)
	var cooling := zero.to_snapshot()
	var again: CaveWarden = _actor()
	again.entity.position = zero.entity.position
	assert_true(again.restore(cooling).ok)
	again.advance(2.0, HIDDEN, false)
	assert_signal_emit_count(again, "heavy_strike", 0)
	assert_eq(again.to_snapshot().phase, "chase")


func test_mid_pounce_restore_preserves_actual_position_locked_direction_and_remaining_travel(
) -> void:
	var actor: CaveWarden = _actor()
	var target := actor.position + Vector2.DOWN * 48.0
	actor.advance(0.41, target, false)
	actor.advance(1.4, target, false)
	assert_eq(actor.phase, &"pounce")
	var saved := actor.to_snapshot()
	var resumed: CaveWarden = _actor()
	resumed.entity.position = actor.entity.position
	assert_true(resumed.restore(saved).ok)
	assert_eq(resumed.to_snapshot(), saved)
	actor.advance(0.4, target, false)
	resumed.advance(0.4, target, false)
	assert_eq(resumed.position, actor.position)
	assert_eq(resumed.to_snapshot(), actor.to_snapshot())
	assert_signal_emit_count(resumed, "heavy_strike", 1)


func test_bad_state_is_atomically_rejected_and_source_territory_is_not_saved() -> void:
	var actor: CaveWarden = _actor()
	actor.advance(0.41, actor.position + Vector2.DOWN * 48.0, false)
	var original := actor.to_snapshot()
	for key: String in ["home", "territory", "awake", "anger", "attack_allowed", "waiting_at"]:
		assert_false(original.has(key))
	for defect: Dictionary in [
		{"health": 241.0},
		{"remaining": 1.21},
		{"recognition": true},
		{"lost": 4.1},
		{"facing": [0.0, 2.0]},
		{"pounce_direction": [1.0, 0.0]},
		{"last_known": [800.0, 640.0]},
		{"strike": [680.0, 600.0]},
		{"phase": "recover", "remaining": 1.81},
		{"phase": "dead"},
		{"home": [680.0, 472.0]}
	]:
		var bad := original.merged(defect, true)
		assert_false(actor.restore(bad).ok, str(defect))
		assert_eq(actor.to_snapshot(), original)
	var missing := original.duplicate(true)
	missing.erase("strike")
	assert_false(actor.restore(missing).ok)
	assert_eq(actor.to_snapshot(), original)


func test_room_edge_walk_and_pounce_stay_inside_without_changing_shared_grid_or_home() -> void:
	var actor: CaveWarden = _actor()
	var edge := actor._nav.grid.cell_to_world(Vector2i(53, 37))
	actor.hear_noise(edge, 24.0)
	for i: int in 100:
		actor.advance(0.1, HIDDEN, false)
		assert_true(ROOM.has_point(actor._nav.grid.world_to_cell(actor.position)))
	assert_almost_eq(actor.position.distance_to(edge), 0.0, 0.0001)
	assert_eq(actor.home, actor._nav.grid.cell_to_world(HOME))
	assert_eq(actor._nav.grid.occupied, {}, "房间寻路不向共享网格伪造边界墙")
	var target := edge + Vector2.LEFT * 16.0
	actor.advance(0.01, target, false)
	actor.advance(1.71, target, false)
	assert_true(ROOM.has_point(actor._nav.grid.world_to_cell(actor.position)))
	assert_true(actor._nav.grid.is_walkable(actor._nav.grid.world_to_cell(actor.position)))
	assert_signal_emit_count(actor, "heavy_strike", 1)


func test_original_large_actor_atlas_warning_and_world_depth_are_real_assets() -> void:
	var actor: CaveWarden = _actor()
	assert_eq(actor.TEXTURE.get_size(), Vector2(288, 1728))
	assert_almost_eq(actor.WARNING.get_length(), 1.2, 0.00001)
	assert_almost_eq(actor.POUNCE.get_length(), 0.5, 0.00001)
	assert_false(actor.z_as_relative)
	assert_eq(actor.z_index, 2)
	actor.receive_hit(239.0, actor.position)
	assert_eq(actor.health, 1.0, "巢卫不复制普通犬或拾荒者低血撤退阈值")
	assert_true(actor.visible)

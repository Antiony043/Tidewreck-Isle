extends "res://addons/gut/test.gd"

const SCRIPT := "res://src/enemies/human_scavenger.gd"


func _actor(species := &"e_scavenger") -> Variant:
	assert_true(FileAccess.file_exists(SCRIPT), "常态人类需要可推进、可恢复的真实演员")
	if not FileAccess.file_exists(SCRIPT):
		return null
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(128, 128)
	grid._terrain.resize(128 * 128)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var entity := WorldEntityState.new()
	entity.instance_id = &"human_unit_1_0"
	entity.kind = &"human"
	entity.position = Vector2(400, 400)
	var definition := EnemyDefinition.new()
	definition.definition_id = species
	definition.max_health = {&"e_scavenger": 65.0, &"e_archer": 55.0, &"e_brute": 110.0}[species]
	var actor: Variant = autofree(load(SCRIPT).new())
	add_child(actor)
	actor.setup(entity, definition, NavigationService.new(grid), entity.position)
	actor.facing = Vector2.RIGHT
	return actor


func test_scavenger_recognition_last_sighting_search_and_return_have_real_deadlines() -> void:
	var actor: Variant = _actor()
	if actor == null:
		return
	var sight := Vector2(560, 400)
	actor.advance(0.39, sight, false, false, false)
	assert_eq(actor.phase, &"rest", "识别未到0.4秒，不能即时锁定玩家")
	actor.advance(0.02, sight, false, false, false)
	assert_eq(actor.phase, &"chase")
	assert_eq(actor.last_known, sight)
	for y: int in 128:
		actor._nav.grid._terrain[y * 128 + 30] = WorldGrid.Terrain.ROCK
	actor._nav.invalidate_terrain()
	actor.advance(4.01, Vector2(800, 800), false, false, false)
	assert_eq(actor.phase, &"search")
	assert_eq(actor.last_known, sight, "断视线不追踪墙后持续坐标")
	actor.advance(12.01, Vector2(800, 800), false, false, false)
	assert_true(actor.phase in [&"return", &"rest"])


func test_night_carried_light_grass_sneak_and_hearing_use_distinct_information() -> void:
	var actor: Variant = _actor()
	if actor == null:
		return
	actor.advance(0.5, Vector2(656, 400), true, false, false)
	assert_eq(actor.phase, &"rest", "夜间16米外不可见普通玩家")
	actor.advance(0.41, Vector2(656, 400), true, false, true)
	assert_eq(actor.phase, &"chase", "持灯玩家能在18米内被看见")
	var sneaking: Variant = _actor()
	sneaking.advance(0.5, Vector2(560, 400), false, true, false)
	assert_eq(sneaking.phase, &"rest", "草地潜行把14米识别距离缩到8.4米")
	sneaking._nav.grid._terrain[25 * 128 + 35] = WorldGrid.Terrain.PATH
	sneaking.advance(0.41, Vector2(560, 400), false, true, false)
	assert_eq(sneaking.phase, &"chase", "道路不享受草地潜行视距减免")
	var hearing: Variant = _actor()
	hearing.hear_noise(Vector2(440, 400), 4.0)
	hearing.advance(0.2, Vector2(1100, 1100), false, false, false)
	assert_eq(hearing.phase, &"search")
	assert_eq(hearing.last_known, Vector2(440, 400))


func test_melee_warning_can_be_dodged_and_never_hits_twice() -> void:
	var actor: Variant = _actor()
	if actor == null:
		return
	watch_signals(actor)
	actor.advance(0.01, Vector2(416, 400), false, false, false)
	assert_eq(actor.phase, &"warning")
	assert_signal_emit_count(actor, "melee_strike", 0)
	actor.advance(0.89, Vector2(416, 400), false, false, false)
	assert_signal_emit_count(actor, "melee_strike", 0)
	actor.advance(0.02, Vector2(416, 400), false, false, false)
	assert_signal_emit_count(actor, "melee_strike", 1)
	actor.advance(0.1, Vector2(416, 400), false, false, false)
	assert_signal_emit_count(actor, "melee_strike", 1)
	var dodged: Variant = _actor()
	watch_signals(dodged)
	dodged.advance(0.01, Vector2(416, 400), false, false, false)
	dodged.advance(0.91, Vector2(448, 432), false, false, false)
	assert_signal_emit_count(dodged, "melee_strike", 0)


func test_low_health_retreat_stays_alive_at_home_and_death_emits_once() -> void:
	var actor: Variant = _actor()
	if actor == null:
		return
	actor.position = Vector2(432, 400)
	actor.entity.position = actor.position
	actor.receive_hit(52.0, Vector2(448, 400))
	assert_eq(actor.health, 13.0)
	assert_ne(actor.phase, &"retreat", "恰好20%不触发低于20%的撤退")
	actor.receive_hit(1.0, Vector2(448, 400))
	assert_eq(actor.phase, &"retreat")
	actor.advance(2.0, Vector2(432, 400), false, false, false)
	assert_eq(actor.position, actor.home)
	assert_eq(actor.health, 12.0)
	assert_true(actor.visible, "撤回不能凭空消失或回满血")
	assert_eq(actor.entity.kind, &"human")
	watch_signals(actor)
	actor.receive_hit(100.0, Vector2(416, 400))
	actor.receive_hit(100.0, Vector2(416, 400))
	assert_signal_emit_count(actor, "died", 1)
	assert_eq(actor.phase, &"dead")
	assert_eq(actor.entity.kind, &"container")
	actor.show_remains()
	assert_eq(actor.entity.kind, &"container", "残骸保留搜索身份，不替换物资容器")


func test_partial_melee_restore_preserves_clock_and_rejects_invalid_state_atomically() -> void:
	var actor: Variant = _actor()
	if actor == null:
		return
	actor.advance(0.01, Vector2(416, 400), false, false, false)
	actor.advance(0.3, Vector2(416, 400), false, false, false)
	var snapshot: Dictionary = actor.to_snapshot()
	var resumed: Variant = _actor()
	resumed.entity.position = actor.entity.position
	assert_true(resumed.restore(snapshot).ok)
	assert_eq(resumed.phase, actor.phase)
	assert_eq(resumed.remaining, actor.remaining)
	watch_signals(resumed)
	resumed.advance(0.5, Vector2(416, 400), false, false, false)
	assert_signal_emit_count(resumed, "melee_strike", 0)
	resumed.advance(0.11, Vector2(416, 400), false, false, false)
	assert_signal_emit_count(resumed, "melee_strike", 1)
	var invalid := snapshot.duplicate(true)
	invalid.health = 66.0
	var before: Dictionary = resumed.to_snapshot()
	assert_false(resumed.restore(invalid).ok)
	assert_eq(resumed.to_snapshot(), before)
	var invalid_facing := snapshot.duplicate(true)
	invalid_facing.facing = [2.0, 0.0]
	assert_false(resumed.restore(invalid_facing).ok, "方向向量不能放大视锥点积")
	var invalid_memory := snapshot.duplicate(true)
	invalid_memory.last_known = [90000.0, 400.0]
	assert_false(resumed.restore(invalid_memory).ok, "最后已知位置必须仍在实际地图内")


func test_archer_keeps_three_metre_space_and_releases_only_after_locked_draw() -> void:
	var close: Variant = _actor(&"e_archer")
	if close == null:
		return
	close.advance(0.4, Vector2(432, 400), false, false, false)
	assert_lt(close.position.x, 400.0, "弓手在3米内应后退，不迎面贴近")
	assert_ne(close.phase, &"warning")
	var archer: Variant = _actor(&"e_archer")
	watch_signals(archer)
	var aim := Vector2(528, 400)
	archer.advance(0.41, aim, false, false, false)
	assert_eq(archer.phase, &"warning")
	archer.advance(0.88, Vector2(560, 448), false, false, false)
	assert_signal_emit_count(archer, "arrow_released", 0)
	archer.advance(0.03, Vector2(560, 448), false, false, false)
	assert_signal_emit_count(archer, "arrow_released", 1)
	var request: Variant = get_signal_parameters(archer, "arrow_released", 0)
	if request is Array and request.size() == 3:
		assert_eq(request[2], aim, "离弦指向已经画出的瞄准点，不改追踪墙后坐标")
	archer.advance(0.2, Vector2(560, 448), false, false, false)
	assert_signal_emit_count(archer, "arrow_released", 1)
	assert_signal_emit_count(archer, "melee_strike", 0, "弓手不能在离弦处直接结算玩家伤害")


func test_brute_armor_and_full_windup_recovery_are_actual_rules() -> void:
	var actor: Variant = _actor(&"e_brute")
	if actor == null:
		return
	actor.receive_hit(10.0, Vector2(416, 400))
	assert_eq(actor.health, 102.0, "20%护甲要进入受击结算，不只是改变外观")
	watch_signals(actor)
	actor.advance(0.01, Vector2(416, 400), false, false, false)
	actor.advance(1.0, Vector2(416, 400), false, false, false)
	assert_signal_emit_count(actor, "melee_strike", 0, "1.1秒前摇未到不可结算")
	actor.advance(0.11, Vector2(416, 400), false, false, false)
	assert_signal_emit_count(actor, "melee_strike", 1)
	assert_eq(actor.phase, &"recover")
	actor.advance(0.9, Vector2(416, 400), false, false, false)
	assert_eq(actor.phase, &"recover", "命中后仍有完整1秒收招")
	assert_signal_emit_count(actor, "melee_strike", 1)


func test_only_unavoidable_owned_blocker_can_receive_the_single_warned_strike() -> void:
	var actor: Variant = _actor()
	if actor == null:
		return
	actor.advance(0.41, Vector2(560, 400), false, false, false)
	actor.position = Vector2(464, 400)
	actor.entity.position = actor.position
	var cells: Array[Vector2i] = []
	for y: int in 128:
		cells.append(Vector2i(30, y))
	actor._nav.set_cells(cells, true)
	actor.obstacles[&"facility_unit_wall"] = [Rect2(480, 0, 16, 2048)]
	actor._path_age = 0.0
	watch_signals(actor)
	actor.advance(0.01, Vector2(560, 400), false, false, false)
	assert_eq(actor.phase, &"warning", "追逐被新设施真正切断时才可打阻挡")
	actor.advance(0.91, Vector2(560, 400), false, false, false)
	assert_signal_emit_count(actor, "structure_strike", 1)
	assert_signal_emit_count(actor, "melee_strike", 0)
	var around: Variant = _actor()
	around.advance(0.41, Vector2(560, 400), false, false, false)
	around.position = Vector2(464, 400)
	var short_wall: Array[Vector2i] = [Vector2i(30, 24), Vector2i(30, 25), Vector2i(30, 26)]
	around._nav.set_cells(short_wall, true)
	around.obstacles[&"facility_short_wall"] = [Rect2(480, 384, 16, 48)]
	around._path_age = 0.0
	watch_signals(around)
	around.advance(0.1, Vector2(560, 400), false, false, false)
	assert_ne(around.phase, &"warning", "尚有绕路时不攻击设施")
	assert_signal_emit_count(around, "structure_strike", 0)


func test_actor_cannot_sense_or_restore_another_space_and_avoids_real_tree_trunks() -> void:
	var actor: Variant = _actor()
	if actor == null:
		return
	var layout := IslandLayout.new()
	layout.caves = [{"id": "other_space", "bounds": Rect2i(30, 20, 10, 10)}]
	actor._nav.grid._layout = layout
	actor.advance(0.5, Vector2(560, 400), false, false, true)
	actor.hear_noise(Vector2(560, 400), 24.0)
	assert_eq(actor.phase, &"rest")
	var snapshot: Dictionary = actor.to_snapshot()
	snapshot.last_known = [560, 400]
	assert_false(actor.restore(snapshot).ok)
	var walking: Variant = _actor()
	var tree := WorldEntityState.new()
	tree.kind = &"tree"
	tree.position = Vector2(448, 400)
	walking.trees.append(tree)
	walking.hear_noise(Vector2(560, 400), 24.0)
	var nearest := INF
	for index: int in 90:
		walking.advance(0.1, Vector2(1400, 1400), false, false, false)
		nearest = minf(nearest, walking.position.distance_to(tree.position))
	assert_gte(nearest, 8.99)
	assert_gt(walking.position.x, 500.0, "有空地应绕树继续走，不是停住")


func test_stale_waypoints_do_not_authorize_a_strike_when_a_new_detour_exists() -> void:
	var actor: Variant = _actor()
	if actor == null:
		return
	actor.phase = &"chase"
	actor.last_known = Vector2(560, 400)
	actor.position = Vector2(479, 400)
	actor.entity.position = actor.position
	actor._goal = Vector2i(35, 25)
	actor._path.clear()
	actor._path.append(Vector2i(30, 25))
	actor._path_age = 0.8
	var blocked: Array[Vector2i] = [Vector2i(30, 24), Vector2i(30, 25), Vector2i(30, 26)]
	actor._nav.set_cells(blocked, true)
	actor.obstacles[&"facility_new_wall"] = [Rect2(480, 384, 16, 48)]
	watch_signals(actor)
	actor.advance(0.05, Vector2(560, 400), false, false, false)
	assert_ne(actor.phase, &"warning", "旧waypoints撞墙不能替代当前全局可达性判断")
	assert_signal_emit_count(actor, "structure_strike", 0)


func test_human_atlases_have_distinct_directions_walk_hurt_and_fallen_shapes() -> void:
	var actor: Variant = _actor()
	if actor == null:
		return
	assert_false(actor.z_as_relative, "控制器3层不能抬高人物到树冠/屋顶层")
	assert_eq(actor.z_index, 2)
	var silhouettes: Array[int] = []
	for species: StringName in [&"e_scavenger", &"e_archer", &"e_brute"]:
		var image: Image = HumanScavenger.TEXTURES[species].get_image()
		assert_eq(image.get_size(), Vector2i(144, 1152))
		var directions: Array[int] = []
		for direction: int in 4:
			directions.append(hash(image.get_region(Rect2i(0, direction * 32, 24, 32)).get_data()))
		assert_eq(
			directions.size(),
			(
				directions
				. duplicate()
				. reduce(
					func(acc: Array, value: int) -> Array:
						return acc if value in acc else acc + [value],
					[]
				)
				. size()
			)
		)
		var idle := image.get_region(Rect2i(0, 0, 24, 32)).get_data()
		var walk_a := image.get_region(Rect2i(0, 4 * 32, 24, 32)).get_data()
		var walk_b := image.get_region(Rect2i(48, 4 * 32, 24, 32)).get_data()
		assert_ne(walk_a, walk_b, "步行必须改变腿/摆臂姿态")
		assert_ne(idle, image.get_region(Rect2i(0, 24 * 32, 24, 32)).get_data())
		assert_ne(idle, image.get_region(Rect2i(0, 28 * 32, 24, 32)).get_data())
		var alpha := PackedByteArray()
		for y: int in 32:
			for x: int in 24:
				alpha.append(1 if image.get_pixel(x, y).a > 0.0 else 0)
		silhouettes.append(hash(alpha))
	assert_ne(silhouettes[0], silhouettes[1], "兜帽/箭袋改变轮廓，不只是换色")
	assert_ne(silhouettes[0], silhouettes[2], "肩甲和重锤改变轮廓")

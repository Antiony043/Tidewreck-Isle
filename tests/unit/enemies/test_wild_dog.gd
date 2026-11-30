extends "res://addons/gut/test.gd"


func _dog() -> WildDog:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(32, 32)
	grid._layout = IslandLayout.new()
	grid._layout.map_size = grid.map_size
	grid._terrain.resize(32 * 32)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var world := WorldState.new()
	var entity := WorldEntityState.new()
	entity.instance_id = &"wild_dog_forest_01_s01_1"
	entity.kind = &"dog"
	entity.position = Vector2(200, 328)
	assert_true(world.entities.register(entity).ok)
	var species := EnemyDefinition.new()
	species.definition_id = &"e_dog"
	species.max_health = 45.0
	var actor: WildDog = autofree(WildDog.new())
	add_child(actor)
	actor.setup(entity, species, NavigationService.new(grid), world)
	actor.home = entity.position
	actor.pack_id = &"dog_forest_01"
	actor.attack_allowed = true
	actor.waiting_at = entity.position
	watch_signals(actor)
	return actor


func test_real_warning_precedes_locked_pounce_and_bite_settles_once() -> void:
	var dog: WildDog = _dog()
	var target: Vector2 = dog.position + Vector2.DOWN * 16
	dog.advance(0.05, target, false, false)
	assert_eq(dog.phase, &"warning")
	assert_signal_emit_count(dog, "bite", 0)
	dog.advance(0.5, target, false, false)
	assert_signal_emit_count(dog, "bite", 0, "低吼满0.6秒之前不命中")
	dog.advance(0.36, target, false, false)
	assert_signal_emit_count(dog, "bite", 1)
	assert_eq(dog.phase, &"recover")
	dog.advance(1.0, target, false, false)
	assert_signal_emit_count(dog, "bite", 1, "收招2秒不重复咬")
	assert_eq(dog.phase, &"recover")


func test_sideways_move_after_warning_dodges_fixed_pounce_without_homing() -> void:
	var dog: WildDog = _dog()
	var target: Vector2 = dog.position + Vector2.DOWN * 16
	dog.advance(0.05, target, false, false)
	assert_eq(dog.phase, &"warning")
	dog.advance(0.9, target + Vector2.RIGHT * 64, false, false)
	assert_signal_emit_count(dog, "bite", 0)
	assert_eq(dog.phase, &"recover")
	assert_lt(dog.position.x, target.x + 8.0, "短扑不能追着侧移玩家拐弯")


func test_low_health_retreat_is_living_visible_and_retains_source_identity() -> void:
	var dog: WildDog = _dog()
	var id: StringName = dog.entity.instance_id
	dog.receive_hit(36.0, dog.position)
	assert_eq(dog.health, 9.0)
	assert_ne(dog.phase, &"retreat")
	dog.receive_hit(0.1, dog.position)
	dog.advance(1.0, dog.position + Vector2.RIGHT * 16, false, false)
	assert_eq(dog.phase, &"retreat")
	assert_true(dog.visible)
	assert_almost_eq(dog.health, 8.9, 0.000001)
	assert_eq(dog.entity.instance_id, id)
	assert_eq(dog.entity.kind, &"dog")
	assert_signal_emit_count(dog, "died", 0)


func test_ungranted_attacker_keeps_timers_and_waits_without_starting_bite() -> void:
	var dog: WildDog = _dog()
	dog.attack_allowed = false
	dog.waiting_at = dog.home
	var target: Vector2 = dog.position + Vector2.DOWN * 16
	dog.advance(1.5, target, false, false)
	assert_signal_emit_count(dog, "bite", 0)
	assert_ne(dog.phase, &"warning")
	assert_ne(dog.phase, &"pounce")
	assert_eq(dog.last_known, target, "预算等待不抹掉真实已见位置")


func test_wall_and_restored_tree_stop_short_pounce_before_any_bite() -> void:
	var wall_dog: WildDog = _dog()
	var target: Vector2 = wall_dog.position + Vector2.DOWN * 16.0
	wall_dog.advance(0.05, target, false, false)
	wall_dog._nav.set_cells([Vector2i(12, 21)], true)
	wall_dog.advance(0.81, target, false, false)
	assert_eq(wall_dog.phase, &"recover")
	assert_lt(wall_dog.position.y, 336.0, "扑击不能越过新占用墙格")
	assert_signal_emit_count(wall_dog, "bite", 0)
	var tree_dog: WildDog = _dog()
	var world := WorldState.new()
	assert_true(world.entities.register(tree_dog.entity).ok)
	var tree := WorldEntityState.new()
	tree.instance_id = &"unit_pounce_tree"
	tree.kind = &"tree"
	tree.position = Vector2(200, 342)
	assert_true(world.entities.register(tree).ok)
	tree_dog.advance(0.05, target, false, false)
	assert_true(tree_dog.restore(tree_dog.to_snapshot(), world).ok)
	tree_dog.advance(0.81, target, false, false)
	assert_eq(tree_dog.phase, &"recover")
	assert_gte(tree_dog.position.distance_to(tree.position), 9.0)
	assert_signal_emit_count(tree_dog, "bite", 0, "restore必须绑定新world树干，不沿用旧空列表")


func test_waiting_slot_is_real_movement_without_overwriting_seen_position_or_freezing_search(
) -> void:
	var dog: WildDog = _dog()
	dog.attack_allowed = false
	dog.waiting_at = dog.home + Vector2.LEFT * 32.0
	var target: Vector2 = dog.home + Vector2.DOWN * 16.0
	dog.advance(0.5, target, false, false)
	assert_lt(dog.position.x, dog.home.x - 12.0)
	assert_eq(dog.last_known, target)
	dog.advance(4.05, Vector2(400, 328), true, false)
	assert_eq(dog.phase, &"search")
	assert_gt(dog.remaining, 11.8)
	assert_lt(dog.remaining, 12.0)
	assert_eq(dog.last_known, target, "远处隐蔽玩家不能替换记忆为等待坐标或新玩家坐标")
	dog.advance(12.1, Vector2(400, 328), true, false)
	assert_true(dog.phase in [&"return", &"rest"])
	assert_signal_emit_count(dog, "bite", 0)


func test_visual_and_noise_perception_share_space_and_exact_common_sight_rules() -> void:
	var dog: WildDog = _dog()
	dog.advance(0.39, Vector2(200, 488), false, false)
	assert_eq(dog.phase, &"rest")
	dog.advance(0.02, Vector2(200, 488), false, false)
	assert_eq(dog.phase, &"chase", "远处持续0.4秒才识别")
	var night: WildDog = _dog()
	night.advance(0.5, Vector2(200, 488), true, false)
	assert_eq(night.phase, &"rest", "夜间七米，犬没有人类18米持灯参数")
	var grass: WildDog = _dog()
	grass.advance(0.5, Vector2(200, 488), false, true)
	assert_eq(grass.phase, &"rest", "草地潜行只认8.4米")
	grass._nav.grid._terrain[30 * 32 + 12] = WorldGrid.Terrain.PATH
	grass.advance(0.5, Vector2(200, 488), false, true)
	assert_eq(grass.phase, &"chase", "潜行在PATH仍是14米")
	var isolated: WildDog = _dog()
	isolated._nav.grid._layout.caves = [{"id": "other", "bounds": Rect2i(14, 20, 8, 8)}]
	isolated.advance(0.5, Vector2(240, 328), false, false)
	isolated.hear_noise(Vector2(240, 328), 24.0)
	isolated.receive_hit(1.0, Vector2(240, 328))
	assert_eq(isolated.phase, &"rest")
	assert_eq(isolated.last_known, isolated.home)


func test_short_pounce_keeps_species_speed_and_mid_pounce_restore_settles_once() -> void:
	var dog: WildDog = _dog()
	var start: Vector2 = dog.position
	var target := start + Vector2.DOWN * 16.0
	dog.advance(0.05, target, false, false)
	dog.advance(0.65, target, false, false)
	assert_eq(dog.phase, &"pounce")
	assert_almost_eq(dog.position.distance_to(start), 2.24, 0.00001, "2.8m/s短扑，不引入额外冲刺速度")
	var snapshot: Dictionary = dog.to_snapshot()
	assert_false(snapshot.has("home"))
	assert_false(snapshot.has("pack_id"))
	assert_false(snapshot.has("attack_allowed"))
	assert_false(snapshot.has("waiting_at"))
	var world := WorldState.new()
	assert_true(world.entities.register(dog.entity).ok)
	var resumed: WildDog = _dog()
	assert_true(resumed.restore(snapshot, world).ok)
	assert_eq(resumed.to_snapshot(), snapshot)
	resumed.advance(0.16, target, false, false)
	assert_eq(resumed.phase, &"recover")
	assert_signal_emit_count(resumed, "bite", 1)
	resumed.advance(1.9, target, false, false)
	assert_signal_emit_count(resumed, "bite", 1)
	assert_eq(resumed.phase, &"recover")


func test_restore_rejects_aim_direction_that_cannot_reach_saved_locked_point() -> void:
	var dog: WildDog = _dog()
	dog.advance(0.05, dog.position + Vector2.DOWN * 16.0, false, false)
	var world := WorldState.new()
	assert_true(world.entities.register(dog.entity).ok)
	var bad: Dictionary = dog.to_snapshot()
	bad.pounce_direction = [1.0, 0.0]
	assert_false(dog.restore(bad, world).ok, "有效单位向量也不能与实际锁点方向矛盾")
	bad = dog.to_snapshot()
	bad.remaining = 0.61
	assert_false(dog.restore(bad, world).ok)
	bad = dog.to_snapshot()
	bad.facing = [0.0, 2.0]
	assert_false(dog.restore(bad, world).ok)
	bad = dog.to_snapshot()
	bad.last_known = [10000.0, 10000.0]
	assert_false(dog.restore(bad, world).ok)


func test_only_unavoidable_owned_obstacle_can_receive_one_warned_structure_intent() -> void:
	var dog: WildDog = _dog()
	dog.phase = &"chase"
	dog.last_known = Vector2(264, 328)
	var cells: Array[Vector2i] = []
	for y: int in 32:
		cells.append(Vector2i(14, y))
	dog._nav.set_cells(cells, true)
	dog.obstacles[&"unit_wall"] = [Rect2(224, 0, 16, 512)]
	dog.advance(0.01, Vector2(264, 328), false, false)
	assert_eq(dog.phase, &"warning")
	dog.advance(0.81, Vector2(264, 328), false, false)
	assert_signal_emit_count(dog, "structure_strike", 1)
	assert_signal_emit_count(dog, "bite", 0)
	var around: WildDog = _dog()
	around.phase = &"chase"
	around.last_known = Vector2(264, 328)
	around._nav.set_cells([Vector2i(14, 19), Vector2i(14, 20), Vector2i(14, 21)], true)
	around.obstacles[&"unit_short_wall"] = [Rect2(224, 304, 16, 48)]
	around.advance(0.2, Vector2(264, 328), false, false)
	assert_ne(around.phase, &"warning", "有真实绕行路线就不能攻击阻挡设施")
	assert_signal_emit_count(around, "structure_strike", 0)


func test_death_and_remains_keep_identity_emit_once_and_do_not_grant_loot() -> void:
	var dog: WildDog = _dog()
	assert_false(dog.z_as_relative)
	assert_eq(dog.z_index, 2)
	assert_eq(dog.TEXTURE.get_size(), Vector2(144, 864))
	assert_almost_eq(dog.GROWL.get_length(), 0.6, 0.00001)
	var id: StringName = dog.entity.instance_id
	dog.receive_hit(100.0, dog.position)
	dog.receive_hit(100.0, dog.position)
	assert_signal_emit_count(dog, "died", 1)
	assert_eq(dog.entity.kind, &"carcass")
	dog.show_remains()
	assert_eq(dog.entity.kind, &"carcass", "肉/残骸实体和72h来源由Fauna负责，演员只换视觉")
	assert_eq(dog.entity.instance_id, id)
	assert_eq(dog.phase, &"dead")
	assert_eq(dog.health, 0.0)


func test_low_health_restore_requires_living_retreat_and_interrupt_clears_structure_intent(
) -> void:
	var dog: WildDog = _dog()
	var world := WorldState.new()
	assert_true(world.entities.register(dog.entity).ok)
	var invalid: Dictionary = dog.to_snapshot()
	invalid.health = 8.9
	assert_false(dog.restore(invalid, world).ok, "低血非撤退阶段不可能由实际演员产生")
	var interrupted: WildDog = _dog()
	interrupted._begin_warning(interrupted.position + Vector2.DOWN * 16.0, &"unit_wall")
	interrupted.receive_hit(36.1, interrupted.position)
	assert_eq(interrupted.phase, &"retreat")
	assert_eq(interrupted.to_snapshot().strike_structure, "", "撤退不能保留一个稍后可能已拆除设施的攻击引用")


func test_waiting_dog_watches_visible_target_instead_of_losing_it_by_facing_outward() -> void:
	var dog: WildDog = _dog()
	dog.attack_allowed = false
	dog.waiting_at = dog.home + Vector2.LEFT * 64.0
	var target := dog.home + Vector2.DOWN * 80.0
	dog.advance(5.0, target, false, false)
	assert_eq(dog.phase, &"chase", "等待时朝外走不应让原本可见玩家自动脱战")
	assert_eq(dog.last_known, target)
	assert_gt(dog.facing.dot(dog.position.direction_to(target)), 0.99)
	assert_signal_emit_count(dog, "bite", 0)


func test_lost_waiting_dog_ignores_new_hidden_player_slot_and_walks_only_last_known() -> void:
	var dog: WildDog = _dog()
	dog.attack_allowed = false
	dog.waiting_at = dog.home + Vector2.LEFT * 64.0
	var seen := dog.home + Vector2.DOWN * 80.0
	dog.advance(0.45, seen, false, false)
	assert_eq(dog.last_known, seen)
	var cells: Array[Vector2i] = []
	for y: int in 32:
		cells.append(Vector2i(15, y))
	dog._nav.set_cells(cells, true)
	dog.waiting_at = dog.home + Vector2.RIGHT * 64.0
	var hidden := dog.home + Vector2.RIGHT * 160.0
	var before := dog.position
	dog.advance(0.2, hidden, false, false)
	assert_gt(dog.position.y, before.y + 4.0, "失视后要沿记忆往南，不能读墙后新waiting_at向东或停住")
	assert_eq(dog.last_known, seen)
	dog.advance(3.85, hidden, false, false)
	assert_eq(dog.phase, &"search")
	assert_lt(dog.remaining, 12.0)
	assert_gt(dog.remaining, 11.8)
	dog.advance(12.1, hidden, false, false)
	assert_true(dog.phase in [&"return", &"rest"])
	assert_signal_emit_count(dog, "bite", 0)
	assert_signal_emit_count(dog, "structure_strike", 0)


func test_far_or_portal_target_preserves_four_second_loss_and_twelve_second_search() -> void:
	for across_portal: bool in [false, true]:
		var dog: WildDog = _dog()
		var grid := dog._nav.grid
		grid.map_size = Vector2i(64, 64)
		grid._layout.map_size = grid.map_size
		grid._terrain.resize(64 * 64)
		grid._terrain.fill(WorldGrid.Terrain.GRASS)
		dog._nav.invalidate_terrain()
		var seen := dog.home + Vector2.DOWN * 80.0
		dog.advance(0.45, seen, false, false)
		assert_eq(dog.phase, &"chase")
		if across_portal:
			grid._layout.caves = [{"id": "remote_cave", "bounds": Rect2i(52, 18, 10, 10)}]
		var hidden := Vector2(900, 328)
		assert_true(grid.contains(grid.world_to_cell(hidden)))
		dog.advance(1.0, hidden, false, false)
		assert_eq(dog.phase, &"chase", "目标远去/进洞不应读取其全局位置直接跳过失视")
		assert_eq(dog.last_known, seen)
		dog.advance(3.05, hidden, false, false)
		assert_eq(dog.phase, &"search", "门外追兵累计4秒才进入搜索")
		assert_gt(dog.remaining, 11.8)
		assert_lt(dog.remaining, 12.0)
		dog.advance(12.1, hidden, false, false)
		assert_true(dog.phase in [&"return", &"rest"])
		assert_eq(dog.last_known, seen)
		assert_signal_emit_count(dog, "bite", 0)

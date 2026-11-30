extends "res://addons/gut/test.gd"

const SCRIPT := "res://src/enemies/forest_deer.gd"
var world: WorldState


func _deer() -> Variant:
	assert_true(FileAccess.file_exists(SCRIPT), "林鹿须有独立逃跑行为，不是换皮主动敌人")
	if not FileAccess.file_exists(SCRIPT):
		return null
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(64, 64)
	grid._terrain.resize(4096)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	world = WorldState.new()
	var entity := WorldEntityState.new()
	entity.instance_id = &"deer_fixture"
	entity.kind = &"deer"
	entity.position = Vector2(400, 400)
	assert_true(world.entities.register(entity).ok)
	var species := EnemyDefinition.new()
	species.definition_id = &"e_deer"
	species.max_health = 35.0
	species.drops = {&"raw_meat": 3, &"hide": 1, &"sinew": 1}
	var actor: Variant = autofree(load(SCRIPT).new())
	add_child(actor)
	actor.setup(entity, species, NavigationService.new(grid), world)
	return actor


func test_heard_steps_flee_twenty_metres_and_never_attack_player() -> void:
	var actor: Variant = _deer()
	if actor == null:
		return
	actor.hear_noise(Vector2(440, 400), 4.0)
	assert_eq(actor.phase, &"flee")
	var origin: Vector2 = actor.position
	for tick: int in 80:
		actor.advance(0.1, Vector2(440, 400), false, false)
	assert_gte(actor.position.distance_to(origin), 19.5 * WorldGrid.CELL_SIZE)
	assert_lt(actor.position.x, origin.x)
	assert_eq(actor.health, 35.0)
	assert_false(actor.has_signal("struck_player"), "鹿没有主动攻击动作")


func test_sneaking_outside_its_sound_radius_does_not_reveal_player() -> void:
	var actor: Variant = _deer()
	if actor == null:
		return
	actor.hear_noise(Vector2(440, 400), 1.5)
	assert_ne(actor.phase, &"flee")
	actor.hear_noise(Vector2(420, 400), 1.5)
	assert_eq(actor.phase, &"flee")
	var heard: Vector2 = actor.last_known
	actor.advance(0.2, Vector2(900, 900), false, true)
	assert_eq(actor.last_known, heard, "逃跑只使用已感知线索，不追踪墙后玩家")


func test_damage_flee_and_death_survive_restore_and_do_not_duplicate_death() -> void:
	var actor: Variant = _deer()
	if actor == null:
		return
	actor.receive_hit(10.0, Vector2(440, 400))
	actor.advance(0.2, Vector2(900, 900), false, false)
	var snapshot: Dictionary = actor.to_snapshot()
	var target: Vector2 = actor.flee_goal
	var restored: Variant = _deer()
	# The world entity restores its real current position before the behavior state.
	restored.entity.position = actor.position
	assert_true(restored.restore(snapshot, world).ok)
	assert_eq(restored.health, 25.0)
	assert_eq(restored.flee_goal, target)
	assert_eq(restored.phase, &"flee")
	watch_signals(restored)
	restored.receive_hit(100.0, Vector2(440, 400))
	restored.receive_hit(100.0, Vector2(440, 400))
	assert_signal_emit_count(restored, "died", 1)
	assert_eq(restored.entity.kind, &"carcass")
	restored.show_remains()
	assert_eq(restored.entity.kind, &"animal_remains")


func test_flight_routes_around_a_wall_without_crossing_solid_cells() -> void:
	var actor: Variant = _deer()
	if actor == null:
		return
	var wall := Rect2i(19, 22, 1, 7)
	actor.get("_nav").set_footprint(wall, true)
	actor.hear_noise(Vector2(440, 400), 4.0)
	for tick: int in 120:
		actor.advance(0.1, Vector2(900, 900), false, true)
		assert_false(wall.has_point(actor.get("_nav").grid.world_to_cell(actor.position)))
	assert_lt(actor.position.x, 304.0, "有合法路时应绕过墙而不是卡死")


func test_flight_avoids_an_uncut_tree_trunk() -> void:
	var actor: Variant = _deer()
	if actor == null:
		return
	var tree := WorldEntityState.new()
	tree.instance_id = &"trunk_fixture"
	tree.kind = &"tree"
	tree.position = Vector2(288, 400)
	assert_true(world.entities.register(tree).ok)
	assert_true(actor.restore(actor.to_snapshot(), world).ok)
	actor.hear_noise(Vector2(440, 400), 4.0)
	for tick: int in 100:
		actor.advance(0.1, Vector2(900, 900), false, true)
		assert_gte(actor.position.distance_to(tree.position), 8.99)
	assert_lt(actor.position.x, 250.0, "避开树干后继续逃离，不永久顶在树前")

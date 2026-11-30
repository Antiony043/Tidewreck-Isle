extends "res://addons/gut/test.gd"


func test_searching_boar_cannot_walk_through_an_uncut_tree() -> void:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(64, 64)
	grid._terrain.resize(4096)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var world := WorldState.new()
	var entity := WorldEntityState.new()
	entity.instance_id = &"boar_fixture"
	entity.kind = &"boar"
	entity.position = Vector2(224, 400)
	var tree := WorldEntityState.new()
	tree.instance_id = &"trunk_fixture"
	tree.kind = &"tree"
	tree.position = Vector2(320, 400)
	assert_true(world.entities.register(entity).ok)
	assert_true(world.entities.register(tree).ok)
	var actor: ForestBoar = autofree(ForestBoar.new())
	add_child(actor)
	actor.setup(entity, load("res://data/enemies/boar.tres"), NavigationService.new(grid), world)
	actor.hear_noise(Vector2(416, 400), 24.0)
	var closest := INF
	for tick: int in 80:
		actor.advance(0.1, Vector2(900, 900), false, false)
		closest = minf(closest, actor.position.distance_to(tree.position))
	assert_gte(closest, 8.99, "搜索移动也须避开实体树干，不能只在冲撞时碰树")
	assert_gt(actor.position.x, 340.0, "有空地应绕树继续搜索")

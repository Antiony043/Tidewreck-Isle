extends "res://addons/gut/test.gd"

const FIRE: BuildingDefinition = preload("res://data/buildings/firepit.tres")
const FIXTURE = preload("res://tests/fixtures/world_fixture.gd")


func _rules(layout: IslandLayout, player_cell: Vector2i, goal: Vector2i) -> PlacementRules:
	var grid := WorldGrid.new()
	assert_true(grid.initialize(layout).ok)
	var world := WorldState.new()
	var marker := WorldEntityState.new()
	marker.kind = &"landmark"
	marker.instance_id = &"return_marker"
	marker.position = grid.cell_to_world(goal)
	world.entities.register(marker)
	return PlacementRules.new(grid, world, player_cell)


func test_fire_requires_dry_unoccupied_ground_and_clear_interaction_side() -> void:
	var layout: IslandLayout = FIXTURE.layout()
	layout.paths = [Rect2i(6, 6, 4, 1)]
	var rules := _rules(layout, Vector2i(4, 7), Vector2i(11, 11))
	assert_true(rules.evaluate(FIRE, Vector2i(5, 7), 0, Vector2i(4, 7)).ok)
	for cell: Vector2i in [
		Vector2i.ZERO,
		Vector2i(1, 7),
		Vector2i(2, 7),
		Vector2i(6, 6),
		Vector2i(8, 8),
		Vector2i(4, 7),
		Vector2i(11, 11)
	]:
		assert_false(rules.evaluate(FIRE, cell, 0, Vector2i(4, 7)).ok, str(cell))
	var site := Vector2i(7, 8)
	assert_false(rules.evaluate(FIRE, site, 1, Vector2i(4, 7)).ok, "东侧交互口撞岩墙")
	assert_true(rules.evaluate(FIRE, site, 3, Vector2i(4, 7)).ok, "西侧交互口可走")


func test_preview_rejects_sealing_only_passage_and_restores_query_grid() -> void:
	var layout: IslandLayout = FIXTURE.layout()
	layout.walls = [Rect2i(9, 0, 1, 9), Rect2i(9, 10, 1, 10)]
	var player_cell := Vector2i(8, 9)
	var goal := Vector2i(12, 9)
	var rules := _rules(layout, player_cell, goal)
	var before := rules.navigation.get_path(player_cell, goal)
	assert_false(before.is_empty())
	assert_eq(rules.evaluate(FIRE, Vector2i(9, 9), 3, player_cell).code, &"blocks_route")
	assert_eq(rules.navigation.get_path(player_cell, goal), before)
	assert_true(rules.grid.is_walkable(Vector2i(9, 9)))


func test_placing_and_removing_one_footprint_changes_route_without_changing_terrain() -> void:
	var layout: IslandLayout = FIXTURE.layout()
	layout.walls = []
	var start := Vector2i(5, 8)
	var end := Vector2i(10, 8)
	var site := Vector2i(7, 8)
	var rules := _rules(layout, start, end)
	assert_has(rules.navigation.get_path(start, end), site)
	var terrain := rules.grid.terrain_at(site)
	rules.navigation.set_footprint(Rect2i(site, Vector2i.ONE), true)
	assert_false(rules.grid.is_walkable(site))
	assert_eq(rules.grid.terrain_at(site), terrain)
	assert_does_not_have(rules.navigation.get_path(start, end), site)
	rules.navigation.set_footprint(Rect2i(site, Vector2i.ONE), false)
	assert_true(rules.grid.is_walkable(site))
	assert_has(rules.navigation.get_path(start, end), site)

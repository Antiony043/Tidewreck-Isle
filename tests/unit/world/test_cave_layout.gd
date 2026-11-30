extends "res://addons/gut/test.gd"

const LAYOUT: IslandLayout = preload("res://data/world/island_layout.tres")


func test_both_caves_have_two_walkable_ends_and_blocking_rims() -> void:
	var grid := WorldGrid.new()
	assert_true(grid.initialize(LAYOUT).ok)
	for cell: Vector2i in [
		Vector2i(24, 64), Vector2i(86, 30), Vector2i(424, 445), Vector2i(488, 480)
	]:
		assert_true(grid.is_walkable(cell), "洞内出口必须可走：%s" % cell)
	for cell: Vector2i in [Vector2i(16, 16), Vector2i(95, 79), Vector2i(416, 432)]:
		assert_eq(grid.terrain_at(cell), WorldGrid.Terrain.ROCK, "洞域岩壁不可走")
	assert_eq(grid.terrain_at(Vector2i(15, 16)), WorldGrid.Terrain.DEEP_WATER)


func test_cave_routes_are_bidirectional_and_isolated_from_surface_and_each_other() -> void:
	var grid := WorldGrid.new()
	assert_true(grid.initialize(LAYOUT).ok)
	var nav := NavigationService.new(grid)
	for ends: Array in [
		[Vector2i(24, 64), Vector2i(86, 30)], [Vector2i(424, 445), Vector2i(488, 480)]
	]:
		assert_false(nav.get_path(ends[0], ends[1]).is_empty(), "洞内能走到另一端")
		assert_false(nav.get_path(ends[1], ends[0]).is_empty(), "洞内能原路回头")
		assert_true(nav.get_path(LAYOUT.spawn_cell, ends[0]).is_empty())
	assert_true(nav.get_path(Vector2i(24, 64), Vector2i(424, 445)).is_empty())


func test_invalid_cave_geometry_rejects_candidate_and_keeps_existing_world() -> void:
	var grid := WorldGrid.new()
	assert_true(grid.initialize(LAYOUT).ok)
	var before := grid._terrain.duplicate()
	var wrong_bounds := LAYOUT.duplicate(true) as IslandLayout
	wrong_bounds.caves[1] = {"id": "bad", "name": "坏洞", "bounds": Vector2i.ZERO}
	assert_false(grid.initialize(wrong_bounds).ok)
	assert_eq(grid._terrain, before)
	var disconnected := LAYOUT.duplicate(true) as IslandLayout
	disconnected.caves[0].floors.append(Rect2i(20, 20, 3, 3))
	assert_false(grid.initialize(disconnected).ok)
	assert_eq(grid._terrain, before)
	var overlapping := LAYOUT.duplicate(true) as IslandLayout
	overlapping.caves[1].bounds = overlapping.caves[0].bounds
	assert_false(grid.initialize(overlapping).ok)
	assert_eq(grid._terrain, before)

extends "res://addons/gut/test.gd"


func _grid() -> WorldGrid:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(12, 12)
	grid._terrain.resize(144)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	return grid


func _prepare(nav: NavigationService) -> bool:
	assert_true(nav.has_method("prepare"), "载入完成前必须可以显式准备路径网格")
	if not nav.has_method("prepare"):
		return false
	nav.call("prepare")
	return true


func test_prepare_builds_once_from_final_occupancy_without_mutating_world() -> void:
	var grid := _grid()
	var nav := NavigationService.new(grid)
	nav.set_cells([Vector2i(6, 6)], true)
	var terrain := grid._terrain.duplicate()
	var occupied := grid.occupied.duplicate()
	assert_null(nav._paths)
	if not _prepare(nav):
		return
	var paths := nav._paths
	assert_not_null(paths)
	assert_true(paths.is_point_solid(Vector2i(6, 6)), "准备时包含最终恢复的占位")
	assert_eq(grid._terrain, terrain)
	assert_eq(grid.occupied, occupied)
	nav.call("prepare")
	assert_same(nav._paths, paths, "重复准备不重建AStarGrid")
	assert_false(nav.get_path(Vector2i(2, 6), Vector2i(9, 6)).is_empty())
	assert_same(nav._paths, paths, "首个实际寻路复用已经准备的网格")


func test_prepared_graph_updates_cells_and_footprints_without_rebuilding() -> void:
	var grid := _grid()
	var nav := NavigationService.new(grid)
	if not _prepare(nav):
		return
	var paths := nav._paths
	var west := Vector2i(2, 6)
	var east := Vector2i(9, 6)
	var wall: Array[Vector2i] = []
	for y: int in 12:
		wall.append(Vector2i(6, y))
	nav.set_cells(wall, true)
	assert_true(nav.get_path(west, east).is_empty())
	nav.set_cells(wall, false)
	assert_false(nav.get_path(west, east).is_empty())
	nav.set_footprint(Rect2i(6, 0, 1, 12), true)
	assert_true(nav.get_path(west, east).is_empty())
	nav.set_footprint(Rect2i(6, 0, 1, 12), false)
	assert_false(nav.get_path(west, east).is_empty())
	assert_same(nav._paths, paths)


func test_prepare_after_terrain_invalidation_rebuilds_with_final_door_geometry() -> void:
	var grid := _grid()
	var nav := NavigationService.new(grid)
	if not _prepare(nav):
		return
	var paths := nav._paths
	for y: int in 12:
		grid._terrain[y * 12 + 6] = WorldGrid.Terrain.ROCK
	nav.invalidate_terrain()
	assert_null(nav._paths)
	nav.call("prepare")
	assert_not_same(nav._paths, paths)
	assert_true(nav.get_path(Vector2i(2, 6), Vector2i(9, 6)).is_empty())
	grid._terrain[6 * 12 + 6] = WorldGrid.Terrain.GRASS
	nav.invalidate_terrain()
	nav.call("prepare")
	assert_false(nav.get_path(Vector2i(2, 6), Vector2i(9, 6)).is_empty(), "恢复门道后准备使用最终可走地形")

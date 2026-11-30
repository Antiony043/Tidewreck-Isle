extends "res://addons/gut/test.gd"


func _grid() -> WorldGrid:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(12, 12)
	grid._terrain.resize(144)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	return grid


func _reachable(
	grid: WorldGrid, start: Vector2i, goals: Array[Vector2i], blocked: Array[Vector2i]
) -> bool:
	var walkable: Callable = func(cell: Vector2i) -> bool:
		return grid.is_walkable(cell) and cell not in blocked
	if not walkable.call(start):
		return false
	var queue: Array[Vector2i] = [start]
	var seen: Dictionary[Vector2i,bool] = {start: true}
	var index := 0
	while index < queue.size():
		var at := queue[index]
		index += 1
		for y: int in range(-1, 2):
			for x: int in range(-1, 2):
				var cell := at + Vector2i(x, y)
				if seen.has(cell) or not walkable.call(cell):
					continue
				if (
					x != 0
					and y != 0
					and (
						not walkable.call(at + Vector2i(x, 0))
						or not walkable.call(at + Vector2i(0, y))
					)
				):
					continue
				seen[cell] = true
				queue.append(cell)
	for goal: Vector2i in goals:
		if not seen.has(goal):
			return false
	return true


func test_small_maps_match_reachability_contract_and_preview_does_not_change_world() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 880714
	for map_index: int in 24:
		var grid := _grid()
		for index: int in 144:
			if rng.randf() < 0.2:
				grid._terrain[index] = WorldGrid.Terrain.ROCK
		grid._terrain[13] = WorldGrid.Terrain.GRASS
		var start := Vector2i(1, 1)
		var goals: Array[Vector2i] = [Vector2i(10, 10), Vector2i(2, 9)]
		var nav := NavigationService.new(grid)
		var before := grid._terrain.duplicate()
		for probe: int in 6:
			var center := Vector2i(rng.randi_range(0, 9), rng.randi_range(0, 9))
			var cells: Array[Vector2i] = []
			for offset: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
				if grid.is_walkable(center + offset):
					cells.append(center + offset)
			assert_eq(
				nav.preserves_cells(cells, start, goals),
				_reachable(grid, start, goals, cells),
				"map %d placement %d" % [map_index, probe]
			)
			assert_eq(grid._terrain, before)
			assert_eq(
				not nav.get_path(start, goals[0]).is_empty(),
				_reachable(grid, start, [goals[0]], [])
			)


func test_topology_changes_and_moving_between_components_refresh_reachability() -> void:
	var grid := _grid()
	var nav := NavigationService.new(grid)
	var west := Vector2i(2, 6)
	var east := Vector2i(9, 6)
	assert_true(nav.preserves_cells([], west, [east]))
	var wall: Array[Vector2i] = []
	for y: int in 12:
		wall.append(Vector2i(6, y))
	nav.set_cells(wall, true)
	assert_false(nav.preserves_cells([], west, [east]))
	assert_true(nav.preserves_cells([], east, [Vector2i(10, 6)]))
	nav.set_cells(wall, false)
	assert_true(nav.preserves_cells([], west, [east]))
	nav.set_footprint(Rect2i(6, 0, 1, 12), true)
	assert_false(nav.preserves_cells([], west, [east]))
	nav.set_footprint(Rect2i(6, 0, 1, 12), false)
	assert_true(nav.preserves_cells([], west, [east]))


func test_cutting_an_unused_pocket_is_allowed_but_cutting_a_protected_route_is_not() -> void:
	var grid := _grid()
	for y: int in 12:
		grid._terrain[y * 12 + 5] = WorldGrid.Terrain.ROCK
	grid._terrain[4 * 12 + 5] = WorldGrid.Terrain.GRASS
	var nav := NavigationService.new(grid)
	var gap: Array[Vector2i] = [Vector2i(5, 4)]
	var start := Vector2i(2, 4)
	assert_true(nav.preserves_cells(gap, start, [Vector2i(3, 4)]))
	assert_false(nav.preserves_cells(gap, start, [Vector2i(9, 4)]))
	assert_false(nav.get_path(start, Vector2i(9, 4)).is_empty(), "预览结束后唯一通路仍存在")
	assert_true(nav.preserves_cells(gap, start, [Vector2i(3, 4)]))

extends "res://addons/gut/test.gd"

const FIXTURE = preload("res://tests/fixtures/world_fixture.gd")


func test_grid_uses_northwest_origin_floor_and_cell_centers() -> void:
	var grid := WorldGrid.new()
	assert_eq(grid.world_to_cell(Vector2(16.1, 31.9)), Vector2i(1, 1))
	assert_eq(grid.world_to_cell(Vector2(-0.1, -16.1)), Vector2i(-1, -2))
	assert_eq(grid.cell_to_world(Vector2i(256, 416)), Vector2(4104, 6664))
	for cell: Vector2i in [Vector2i.ZERO, Vector2i(511, 511), Vector2i(256, 416)]:
		assert_eq(grid.world_to_cell(grid.cell_to_world(cell)), cell)
	assert_true(grid.contains(Vector2i.ZERO))
	assert_true(grid.contains(Vector2i(511, 511)))
	assert_false(grid.contains(Vector2i(512, 0)))
	assert_false(grid.contains(Vector2i(0, -1)))


func test_grid_collision_rectangles_cover_exact_same_blocked_cells() -> void:
	var grid := WorldGrid.new()
	var layout: IslandLayout = FIXTURE.layout()
	assert_true(grid.initialize(layout).ok)
	var rectangles := grid.blocked_rectangles()
	assert_lt(rectangles.size(), 40, "海洋按长条合并，而非每格物理体")
	for y: int in range(-1, layout.map_size.y + 1):
		for x: int in range(-1, layout.map_size.x + 1):
			var covered: bool = false
			for rect: Rect2i in rectangles:
				if rect.has_point(Vector2i(x, y)):
					covered = true
					break
			assert_eq(covered, not grid.is_walkable(Vector2i(x, y)), "共同占用格 %d,%d" % [x, y])
	assert_eq(grid.terrain_at(Vector2i(1, 10)), WorldGrid.Terrain.SHALLOW_WATER)
	assert_true(grid.is_walkable(Vector2i(1, 10)))
	assert_false(grid.is_walkable(Vector2i(8, 10)))
	assert_false(grid.has_line_of_sight(Vector2(123, 168), Vector2(146, 168)))
	assert_true(grid.has_line_of_sight(Vector2(104, 168), Vector2(120, 168)))


func test_line_of_sight_rejects_diagonal_corner_cutting() -> void:
	var layout: IslandLayout = FIXTURE.layout()
	layout.walls = [Rect2i(7, 6, 1, 1)]
	var grid := WorldGrid.new()
	assert_true(grid.initialize(layout).ok)
	assert_false(
		grid.has_line_of_sight(
			grid.cell_to_world(Vector2i(6, 6)), grid.cell_to_world(Vector2i(7, 7))
		)
	)


func test_line_of_sight_reaches_exact_tile_edges_without_overshooting_endpoint() -> void:
	var grid := WorldGrid.new()
	grid.map_size = Vector2i(32, 20)
	grid._terrain.resize(640)
	grid._terrain.fill(WorldGrid.Terrain.GRASS)
	var start := Vector2(43.148384, 81.574188)
	for finish: Vector2 in [Vector2(160, 80), Vector2(160, 96), Vector2(32, 48), Vector2(32, 32)]:
		assert_true(grid.has_line_of_sight(start, finish), "空地上的格线端点仍可看见")
		assert_true(grid.has_line_of_sight(finish, start), "反向查询必须一致")
	grid.occupied[Vector2i(6, 5)] = true
	assert_false(grid.has_line_of_sight(start, Vector2(160, 80)), "到端点前的真墙仍会遮挡")


func test_blocked_spawn_reinitialization_preserves_complete_previous_grid() -> void:
	for spawn: Vector2i in [Vector2i(14, 3), Vector2i(6, 10)]:
		var grid := WorldGrid.new()
		assert_true(grid.initialize(FIXTURE.layout()).ok)
		var before := _grid_snapshot(grid)
		var candidate := FIXTURE.layout()
		candidate.map_size = Vector2i(14, 16)
		candidate.land_polygon = PackedVector2Array(
			[Vector2(3, 3), Vector2(12, 3), Vector2(12, 13), Vector2(3, 13)]
		)
		candidate.shallow_polygon = PackedVector2Array(
			[Vector2(2, 2), Vector2(13, 2), Vector2(13, 14), Vector2(2, 14)]
		)
		candidate.walls = [Rect2i(6, 10, 1, 1)]
		candidate.spawn_cell = spawn
		assert_eq(grid.initialize(candidate).code, &"blocked_spawn")
		assert_eq(_grid_snapshot(grid), before, "失败必须保留原地图尺寸、每格类型和全部阻挡")


func test_invalid_layout_reinitialization_preserves_complete_previous_grid() -> void:
	var grid := WorldGrid.new()
	assert_true(grid.initialize(FIXTURE.layout()).ok)
	var before := _grid_snapshot(grid)
	var invalid_size := FIXTURE.layout()
	invalid_size.map_size = Vector2i.ZERO
	var invalid_polygon := FIXTURE.layout()
	invalid_polygon.land_polygon = PackedVector2Array()
	for candidate: IslandLayout in [null, invalid_size, invalid_polygon]:
		assert_eq(grid.initialize(candidate).code, &"invalid_layout")
		assert_eq(_grid_snapshot(grid), before)


func _grid_snapshot(grid: WorldGrid) -> Dictionary:
	var terrain: Array[int] = []
	for y: int in range(grid.map_size.y):
		for x: int in range(grid.map_size.x):
			terrain.append(grid.terrain_at(Vector2i(x, y)))
	return {"map_size": grid.map_size, "terrain": terrain, "blocking": grid.blocked_rectangles()}

class_name NavigationService
extends RefCounted

var grid: WorldGrid
var _paths: AStarGrid2D
var _reachable_from := Vector2i(-1, -1)
var _reachable: Dictionary[Vector2i, bool] = {}


func _init(terrain: WorldGrid) -> void:
	grid = terrain


## Prepare after world geometry is restored, before live play starts.
func prepare() -> void:
	_ensure_paths()


## Build once. Changing a solid cell afterwards never resets the grid.
func _ensure_paths() -> void:
	if _paths != null:
		return
	_reachable.clear()
	_reachable_from = Vector2i(-1, -1)
	_paths = AStarGrid2D.new()
	_paths.region = Rect2i(Vector2i.ZERO, grid.map_size)
	_paths.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_paths.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_paths.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_paths.update()
	for region: Rect2i in grid.blocked_rectangles():
		if _paths.region.encloses(region):
			_paths.fill_solid_region(region, true)


## Fixed world geometry changed; rebuild paths and reachability on the next query.
func invalidate_terrain() -> void:
	_paths = null


func get_path(start: Vector2i, end: Vector2i) -> Array[Vector2i]:
	if (
		not grid.is_walkable(start)
		or not grid.is_walkable(end)
		or grid.space_at(start) != grid.space_at(end)
	):
		return []
	_ensure_paths()
	if _paths.is_point_solid(start) or _paths.is_point_solid(end):
		return []
	return _paths.get_id_path(start, end)


func trunk_at(at: Vector2, trees: Array[WorldEntityState]) -> bool:
	for tree: WorldEntityState in trees:
		if not tree.depleted and tree.position.distance_squared_to(at) < 81.0:
			return true
	return false


func avoid_trunks(
	start: Vector2, proposed: Vector2, goal: Vector2, trees: Array[WorldEntityState]
) -> Vector2:
	if not trunk_at(proposed, trees):
		return proposed
	var distance := start.distance_to(proposed)
	var sideways := start.direction_to(goal).orthogonal()
	for side: float in [-1.0, 1.0]:
		var candidate := start + sideways * side * distance
		if not trunk_at(candidate, trees) and grid.has_line_of_sight(start, candidate):
			return candidate
	return start


func set_footprint(area: Rect2i, solid: bool) -> void:
	_reachable.clear()
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			if solid:
				grid.occupied[cell] = true
			else:
				grid.occupied.erase(cell)
	if _paths != null:
		_paths.fill_solid_region(area, solid)


func set_cells(cells: Array[Vector2i], solid: bool) -> void:
	_reachable.clear()
	for cell: Vector2i in cells:
		if solid:
			grid.occupied[cell] = true
		else:
			grid.occupied.erase(cell)
		if _paths != null:
			_paths.set_point_solid(cell, solid)


func preserves_cells(cells: Array[Vector2i], start: Vector2i, goals: Array[Vector2i]) -> bool:
	_ensure_paths()
	if (
		_reachable_from.x < 0
		or (_reachable_from != start and get_path(start, _reachable_from).is_empty())
	):
		_reachable.clear()
		_reachable_from = start
	for goal: Vector2i in goals:
		if not _reachable.has(goal):
			_reachable[goal] = not get_path(_reachable_from, goal).is_empty()
		if not _reachable[goal]:
			return false
	for cell: Vector2i in cells:
		_paths.set_point_solid(cell, true)
	var allowed := not _paths.is_point_solid(start)
	for goal: Vector2i in goals:
		if _paths.is_point_solid(goal):
			allowed = false
	# Only edges among the removed cells' eight-neighbors can change. If those
	# neighbors stay connected, every previously valid route remains connected.
	var border: Array[Vector2i] = []
	if allowed:
		for cell: Vector2i in cells:
			for y: int in range(-1, 2):
				for x: int in range(-1, 2):
					var neighbor := cell + Vector2i(x, y)
					if (
						grid.contains(neighbor)
						and not _paths.is_point_solid(neighbor)
						and neighbor not in border
					):
						border.append(neighbor)
		var connected := true
		for index: int in range(1, border.size()):
			if _paths.get_id_path(border[0], border[index]).is_empty():
				connected = false
				break
		# A cut may only enclose an unused pocket, so retain the exact goal check.
		if not connected:
			for goal: Vector2i in goals:
				if get_path(start, goal).is_empty():
					allowed = false
					break
	for cell: Vector2i in cells:
		_paths.set_point_solid(cell, not grid.is_walkable(cell))
	return allowed

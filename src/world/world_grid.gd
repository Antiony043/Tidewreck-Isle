class_name WorldGrid
extends RefCounted

enum Terrain { DEEP_WATER, SHALLOW_WATER, SAND, GRASS, PATH, ROCK }
const CELL_SIZE: int = 16
const INTERACTION_RANGE: float = 2.5 * CELL_SIZE
const SNARE_REGION: StringName = &"棕榈林"
var map_size: Vector2i = Vector2i(512, 512)
var occupied: Dictionary[Vector2i, bool] = {}
var floor_owners: Dictionary[Vector2i, StringName] = {}
var shelter_doors: Dictionary[Vector2i, Array] = {}
var ruins: Dictionary[Vector2i, bool] = {}
var fishing_anchors: Dictionary[Vector2i, StringName] = {}
var fixed_floor_cover: Dictionary[Vector2i, StringName] = {}
var _layout: IslandLayout
var _terrain: PackedByteArray = PackedByteArray()


func world_to_cell(position: Vector2) -> Vector2i:
	return Vector2i(floori(position.x / CELL_SIZE), floori(position.y / CELL_SIZE))


func cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2(cell * CELL_SIZE) + Vector2.ONE * (CELL_SIZE / 2.0)


func contains(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < map_size.x and cell.y < map_size.y


func initialize(layout: IslandLayout) -> OperationResult:
	if (
		layout == null
		or layout.map_size.x <= 0
		or layout.map_size.y <= 0
		or layout.land_polygon.size() < 3
	):
		return OperationResult.failure(&"invalid_layout")
	var candidate := WorldGrid.new()
	var result := candidate._build(layout)
	if not result.ok:
		return result
	_layout = layout
	map_size = candidate.map_size
	_terrain = candidate._terrain
	fishing_anchors = candidate.fishing_anchors
	fixed_floor_cover.clear()
	occupied.clear()
	floor_owners.clear()
	shelter_doors.clear()
	ruins.clear()
	return result


func _build(layout: IslandLayout) -> OperationResult:
	_layout = layout
	map_size = layout.map_size
	_terrain.resize(map_size.x * map_size.y)
	_terrain.fill(Terrain.DEEP_WATER)
	for y: int in range(map_size.y):
		for x: int in range(map_size.x):
			var point := Vector2(x + 0.5, y + 0.5)
			var terrain := Terrain.DEEP_WATER
			if Geometry2D.is_point_in_polygon(point, layout.shallow_polygon):
				terrain = Terrain.SHALLOW_WATER
			if Geometry2D.is_point_in_polygon(point, layout.land_polygon):
				terrain = Terrain.GRASS
			_terrain[y * map_size.x + x] = terrain
	for y: int in range(map_size.y):
		for x: int in range(map_size.x):
			var cell := Vector2i(x, y)
			if terrain_at(cell) != Terrain.GRASS:
				continue
			for offset: Vector2i in [
				Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3)
			]:
				if terrain_at(cell + offset) <= Terrain.SHALLOW_WATER:
					_terrain[y * map_size.x + x] = Terrain.SAND
					break
	for patch: Dictionary in layout.terrain_patches:
		if (
			not patch.get("rect") is Rect2i
			or not patch.get("terrain") is int
			or (
				patch.terrain
				not in [Terrain.SHALLOW_WATER, Terrain.SAND, Terrain.GRASS, Terrain.PATH]
			)
			or not Rect2i(Vector2i.ZERO, map_size).encloses(patch.rect)
		):
			return OperationResult.failure(&"invalid_terrain_patch")
		_paint(patch.rect, patch.terrain)
	for rect: Rect2i in layout.paths:
		_paint(rect, Terrain.PATH)
	for trail: PackedVector2Array in [layout.forest_trail, layout.relay_trail]:
		for index: int in range(1, trail.size()):
			var start := trail[index - 1]
			var end := trail[index]
			var steps := ceili(start.distance_to(end))
			for step: int in range(steps + 1):
				var cell := Vector2i(start.lerp(end, float(step) / maxi(1, steps)).round())
				_paint(Rect2i(cell, Vector2i(2, 1)), Terrain.PATH)
	for rect: Rect2i in layout.walls:
		_paint(rect, Terrain.ROCK)
	if not is_walkable(layout.spawn_cell):
		return OperationResult.failure(&"blocked_spawn")
	for entry: Dictionary in layout.entities:
		if entry.get("kind") != "fish_anchor":
			continue
		var cell := world_to_cell(entry.position)
		var region := StringName(layout.region_at(cell))
		if terrain_at(cell) != Terrain.SHALLOW_WATER or region == &"":
			return OperationResult.failure(&"invalid_fishing_anchor")
		fishing_anchors[cell] = region
	var cave_result := _build_caves(layout)
	if not cave_result.ok:
		return cave_result
	var sites_result := _validate_sites(layout)
	return sites_result if not sites_result.ok else _validate_interiors(layout)


func space_at(cell: Vector2i) -> StringName:
	return _layout.space_at(cell) if _layout != null else &"surface"


# The read-only content boundary reports the concrete invalid cave before installation.
# gdlint: disable=max-returns
func _build_caves(layout: IslandLayout) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_cave_layout")
	var covered: Array[Rect2i] = []
	var ids: Array[String] = []
	var anchors: Array[String] = []
	var entries := {}
	for entry: Dictionary in layout.entities:
		entries[entry.get("id")] = entry
	for cave: Dictionary in layout.caves:
		if (
			not ItemStack.valid_id(cave.get("id"))
			or cave.id == "surface"
			or cave.id in ids
			or not cave.get("name") is String
			or not cave.get("bounds") is Rect2i
			or not cave.get("floors") is Array
			or cave.floors.is_empty()
			or not cave.get("portals") is Array
			or cave.portals.size() != 2
		):
			return invalid
		ids.append(cave.id)
	for cave: Dictionary in layout.caves:
		var bounds: Rect2i = cave.bounds
		if (
			bounds.size.x < 4
			or bounds.size.y < 4
			or not Rect2i(Vector2i.ZERO, map_size).encloses(bounds)
		):
			return invalid
		for previous: Rect2i in covered:
			if previous.intersects(bounds):
				return invalid
		for cell: Vector2i in _cells_in_rect(bounds):
			if terrain_at(cell) != Terrain.DEEP_WATER:
				return invalid
		for floor_area: Variant in cave.floors:
			if (
				not floor_area is Rect2i
				or floor_area.size.x <= 0
				or floor_area.size.y <= 0
				or not bounds.grow(-1).encloses(floor_area)
			):
				return invalid
		covered.append(bounds)
		for cell: Vector2i in _cells_in_rect(bounds):
			_terrain[cell.y * map_size.x + cell.x] = Terrain.ROCK
		for floor_area: Rect2i in cave.floors:
			for cell: Vector2i in _cells_in_rect(floor_area):
				_terrain[cell.y * map_size.x + cell.x] = Terrain.PATH
		for portal: Variant in cave.portals:
			if (
				not portal is Dictionary
				or not portal.get("surface_anchor") is String
				or not portal.get("inside_exit") is String
				or not portal.get("inside_cell") is Vector2i
				or portal.surface_anchor in anchors
				or portal.inside_exit in anchors
				or not entries.has(portal.surface_anchor)
				or not entries.has(portal.inside_exit)
			):
				return invalid
			var outside: Dictionary = entries[portal.surface_anchor]
			var inside: Dictionary = entries[portal.inside_exit]
			if (
				outside.get("kind") != "interest"
				or inside.get("kind") != "cave_exit"
				or not bounds.grow(-1).has_point(portal.inside_cell)
				or not is_walkable(portal.inside_cell)
				or inside.get("position") != cell_to_world(portal.inside_cell)
				or not outside.get("position") is Vector2
				or not is_walkable(world_to_cell(outside.position))
				or layout.space_at(world_to_cell(outside.position)) != &"surface"
			):
				return invalid
			anchors.append(portal.surface_anchor)
			anchors.append(portal.inside_exit)
	var navigation := NavigationService.new(self)
	for cave: Dictionary in layout.caves:
		var start: Vector2i = cave.portals[0].inside_cell
		for floor_area: Rect2i in cave.floors:
			if navigation.get_path(start, floor_area.position).is_empty():
				return invalid
		if navigation.get_path(start, cave.portals[1].inside_cell).is_empty():
			return invalid
	return OperationResult.success()


func _validate_sites(layout: IslandLayout) -> OperationResult:
	var entries := {}
	for entry: Dictionary in layout.entities:
		entries[entry.get("id")] = entry
	var seen := {}
	var assigned := {}
	for point: Dictionary in layout.points_of_interest:
		if (
			not point.get("id") is String
			or seen.has(point.id)
			or not entries.has(point.id)
			or entries[point.id].get("kind") != "interest"
			or not point.get("name") is String
			or not point.get("description") is String
			or point.description.is_empty()
			or not point.get("position") is Vector2
			or not point.position.is_finite()
			or not layout.region_centers.has(point.get("region"))
			or not point.get("style") is int
			or point.style < 0
			or point.style >= 32
			or not point.get("containers") is Array
		):
			return OperationResult.failure(&"invalid_interest_point")
		if (
			point.position != entries[point.id].get("position")
			or not is_walkable(world_to_cell(point.position))
			or point.containers.size() < 2
			or point.containers.size() > 6
		):
			return OperationResult.failure(&"invalid_interest_point")
		seen[point.id] = true
		for id: Variant in point.containers:
			if (
				not id is String
				or assigned.has(id)
				or not entries.has(id)
				or entries[id].get("kind") != "container"
			):
				return OperationResult.failure(&"invalid_site_container")
			assigned[id] = true
	return OperationResult.success()


func terrain_at(cell: Vector2i) -> int:
	if not contains(cell) or _terrain.is_empty():
		return Terrain.DEEP_WATER
	return _terrain[cell.y * map_size.x + cell.x]


func snare_region(cell: Vector2i) -> StringName:
	if (
		_layout != null
		and terrain_at(cell) == Terrain.GRASS
		and _layout.region_at(cell) == String(SNARE_REGION)
	):
		return SNARE_REGION
	return &""


func is_walkable(cell: Vector2i) -> bool:
	var terrain := terrain_at(cell)
	return (
		contains(cell)
		and terrain != Terrain.DEEP_WATER
		and terrain != Terrain.ROCK
		and not occupied.has(cell)
	)


## Supercover traversal includes both cells at a corner, so touching walls cannot be bypassed.
func has_line_of_sight(start: Vector2, finish: Vector2) -> bool:
	var cell := world_to_cell(start)
	var end := world_to_cell(finish)
	if not is_walkable(cell) or not is_walkable(end) or space_at(cell) != space_at(end):
		return false
	var direction := finish - start
	var step := Vector2i(signi(int(signf(direction.x))), signi(int(signf(direction.y))))
	var delta := Vector2(
		INF if direction.x == 0 else absf(CELL_SIZE / direction.x),
		INF if direction.y == 0 else absf(CELL_SIZE / direction.y)
	)
	var edge := Vector2(
		(cell.x + (1 if step.x > 0 else 0)) * CELL_SIZE,
		(cell.y + (1 if step.y > 0 else 0)) * CELL_SIZE
	)
	var crossing := Vector2(
		INF if step.x == 0 else (edge.x - start.x) / direction.x,
		INF if step.y == 0 else (edge.y - start.y) / direction.y
	)
	while cell != end:
		# A negative-going ray can reach a tile edge exactly at its endpoint.
		# Do not cross that axis again after entering the target cell's coordinate.
		if cell.x == end.x:
			crossing.x = INF
		if cell.y == end.y:
			crossing.y = INF
		if is_equal_approx(crossing.x, crossing.y):
			if (
				not is_walkable(cell + Vector2i(step.x, 0))
				or not is_walkable(cell + Vector2i(0, step.y))
			):
				return false
			cell += step
			crossing += delta
		elif crossing.x < crossing.y:
			cell.x += step.x
			crossing.x += delta.x
		else:
			cell.y += step.y
			crossing.y += delta.y
		if not is_walkable(cell):
			return false
	return true


## Merge equal horizontal blocked runs vertically; a sea never creates one body per tile.
func blocked_rectangles() -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	var previous: Dictionary[Vector2i, int] = {}
	for y: int in range(map_size.y):
		var current: Dictionary[Vector2i, int] = {}
		var x: int = 0
		while x < map_size.x:
			if is_walkable(Vector2i(x, y)):
				x += 1
				continue
			var start: int = x
			while x < map_size.x and not is_walkable(Vector2i(x, y)):
				x += 1
			var key := Vector2i(start, x - start)
			if previous.has(key):
				var index: int = previous[key]
				result[index].size.y += 1
				current[key] = index
			else:
				current[key] = result.size()
				result.append(Rect2i(start, y, x - start, 1))
		previous = current
	# Outside the finite map is blocked too.
	result.append_array(
		[
			Rect2i(-1, -1, map_size.x + 2, 1),
			Rect2i(-1, map_size.y, map_size.x + 2, 1),
			Rect2i(-1, 0, 1, map_size.y),
			Rect2i(map_size.x, 0, 1, map_size.y)
		]
	)
	return result


func _paint(rect: Rect2i, terrain: int) -> void:
	for cell: Vector2i in _cells_in_rect(rect):
		if is_walkable(cell):
			_terrain[cell.y * map_size.x + cell.x] = terrain


func _cells_in_rect(rect: Rect2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y: int in range(maxi(0, rect.position.y), mini(map_size.y, rect.end.y)):
		for x: int in range(maxi(0, rect.position.x), mini(map_size.x, rect.end.x)):
			cells.append(Vector2i(x, y))
	return cells


func _validate_interiors(layout: IslandLayout) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_fixed_interior")
	var entries := {}
	for entry: Dictionary in layout.entities:
		entries[entry.get("id")] = entry
	var seen := {}
	var covered := {}
	for room: Dictionary in layout.interiors:
		if (
			not room.get("id") is String
			or room.id.is_empty()
			or seen.has(room.id)
			or not room.get("poi") is String
			or layout.point_of_interest(StringName(room.poi)).is_empty()
			or not room.get("name") is String
			or not room.get("bounds") is Rect2i
			or not room.get("style") is int
			or room.style < 0
			or room.style >= 12
			or not room.get("doors") is Array
			or room.doors.is_empty()
			or not room.get("anchor") is String
			or not entries.has(room.anchor)
		):
			return invalid
		var bounds: Rect2i = room.bounds
		if (
			bounds.size.x < 4
			or bounds.size.y < 4
			or not Rect2i(Vector2i.ZERO, map_size).encloses(bounds)
		):
			return invalid
		seen[room.id] = true
		for door: Variant in room.doors:
			if (
				not door is Vector2i
				or not bounds.has_point(door)
				or bounds.grow(-1).has_point(door)
				or room.doors.count(door) != 1
			):
				return invalid
		for y: int in range(bounds.position.y, bounds.end.y):
			for x: int in range(bounds.position.x, bounds.end.x):
				var cell := Vector2i(x, y)
				if (
					covered.has(cell)
					or not is_walkable(cell)
					or terrain_at(cell) == Terrain.SHALLOW_WATER
				):
					return invalid
				covered[cell] = true
		var anchor: Dictionary = entries[room.anchor]
		if (
			not anchor.get("position") is Vector2
			or not bounds.grow(-1).has_point(world_to_cell(anchor.position))
		):
			return invalid
	return OperationResult.success()

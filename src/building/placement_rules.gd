class_name PlacementRules
extends RefCounted

const SIDES: Array[Vector2i] = [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.UP, Vector2i.LEFT]
const INDOOR: Array[StringName] = [
	&"b_chest", &"b_workbench", &"b_repair_bench", &"b_medical_cot", &"b_radio_desk"
]
var grid: WorldGrid
var navigation: NavigationService
var world: WorldState
var definitions: DefinitionRegistry
var facilities: Dictionary[StringName, BuildingState] = {}
var spawn: Vector2i


func _init(terrain: WorldGrid, state: WorldState, spawn_cell: Vector2i) -> void:
	grid = terrain
	navigation = NavigationService.new(grid)
	world = state
	spawn = spawn_cell


static func footprint(definition: BuildingDefinition, origin: Vector2i, facing: int) -> Rect2i:
	var size := definition.footprint
	if facing % 2 == 1:
		size = Vector2i(size.y, size.x)
	return Rect2i(origin, size)


static func entrance(area: Rect2i, facing: int, definition: BuildingDefinition = null) -> Vector2i:
	if definition != null and definition.door_offset.x >= 0:
		return area.position + rotate_cell(definition.door_offset, definition.footprint, facing)
	match facing:
		0:
			return Vector2i(area.position.x, area.end.y)
		1:
			return Vector2i(area.end.x, area.position.y)
		2:
			return area.position + Vector2i.UP
		_:
			return area.position + Vector2i.LEFT


static func rotate_cell(cell: Vector2i, size: Vector2i, facing: int) -> Vector2i:
	match facing:
		1:
			return Vector2i(cell.y, size.x - 1 - cell.x)
		2:
			return size - Vector2i.ONE - cell
		3:
			return Vector2i(size.y - 1 - cell.y, cell.x)
	return cell


static func floor_cells(
	definition: BuildingDefinition, origin: Vector2i, facing: int
) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var floor_area := definition.walkable_floor
	for y: int in range(floor_area.position.y, floor_area.end.y):
		for x: int in range(floor_area.position.x, floor_area.end.x):
			cells.append(origin + rotate_cell(Vector2i(x, y), definition.footprint, facing))
	return cells


static func solid_cells(
	definition: BuildingDefinition, origin: Vector2i, facing: int
) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y: int in definition.footprint.y:
		for x: int in definition.footprint.x:
			var local := Vector2i(x, y)
			if not definition.walkable_floor.has_point(local) and local not in definition.doorway:
				cells.append(origin + rotate_cell(local, definition.footprint, facing))
	return cells


static func bed_cell(definition: BuildingDefinition, origin: Vector2i, facing: int) -> Vector2i:
	return origin + rotate_cell(Vector2i(1, 1), definition.footprint, facing)


static func bed_cells(
	definition: BuildingDefinition, origin: Vector2i, facing: int
) -> Array[Vector2i]:
	return [
		bed_cell(definition, origin, facing),
		origin + rotate_cell(Vector2i(1, 2), definition.footprint, facing)
	]


static func door_cells(
	definition: BuildingDefinition, origin: Vector2i, facing: int
) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for local: Vector2i in definition.doorway:
		cells.append(origin + rotate_cell(local, definition.footprint, facing))
	var area := footprint(definition, origin, facing)
	cells.append(entrance(area, facing, definition))
	if definition.definition_id == &"b_hut":
		cells.append(origin + rotate_cell(Vector2i(3, 6), definition.footprint, facing))
	return cells


func evaluate(
	definition: BuildingDefinition, origin: Vector2i, facing: int, player_cell: Vector2i
) -> OperationResult:
	if facing < 0 or facing >= SIDES.size():
		return OperationResult.failure(&"invalid_rotation")
	var area := footprint(definition, origin, facing)
	var floor_area := floor_cells(definition, origin, facing)
	var room_error := _room_error(definition, area, floor_area, facing)
	if room_error != &"":
		return OperationResult.failure(room_error)
	if area.has_point(player_cell) or area.has_point(spawn):
		return OperationResult.failure(&"player_space")
	var door := entrance(area, facing, definition)
	var blocked_door := false
	for cell: Vector2i in door_cells(definition, origin, facing):
		blocked_door = blocked_door or not grid.is_walkable(cell)
	if blocked_door:
		return OperationResult.failure(&"blocked_entrance")
	var goals: Array[Vector2i] = [door, spawn]
	if definition.definition_id == &"b_hut":
		goals.append(bed_cell(definition, origin, facing))
	for room: BuildingState in facilities.values():
		if room.definition_id == &"b_hut" and room.health > 0:
			goals.append(
				bed_cell(definitions.get_definition(room.definition_id), room.origin, room.facing)
			)
	for entity: WorldEntityState in world.entities.get_all():
		var point := grid.world_to_cell(entity.position)
		if grid.space_at(point) != grid.space_at(origin):
			continue
		var indoor := (
			entity.kind == &"facility"
			and point in floor_area
			and facilities.has(entity.instance_id)
			and facilities[entity.instance_id].definition_id in INDOOR
		)
		if (
			area.has_point(point)
			and not indoor
			and not (entity.kind == &"tree" and entity.depleted)
			and not (definition.definition_id == &"b_fish_trap" and entity.kind == &"fish_anchor")
		):
			return OperationResult.failure(&"protected_site")
		if (
			(
				entity.kind
				in [
					&"landmark",
					&"quest_site",
					&"facility",
					&"container",
					&"ground_bag",
					&"carcass",
					&"animal_remains",
					&"creek",
					&"sea"
				]
			)
			and point not in goals
		):
			goals.append(point)
	return (
		OperationResult.success()
		if navigation.preserves_cells(solid_cells(definition, origin, facing), player_cell, goals)
		else OperationResult.failure(&"blocks_route")
	)


func _room_error(
	definition: BuildingDefinition, area: Rect2i, floor_area: Array[Vector2i], facing: int
) -> StringName:
	var room: StringName = &""
	var fixed_room: StringName = &""
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			var bed_blocked := (
				definition.definition_id == &"b_hut"
				and cell in bed_cells(definition, area.position, facing)
				and grid.occupied.has(cell)
			)
			var terrain_error := _terrain_error(
				cell,
				definition.definition_id,
				cell in floor_area and _covered_furniture(cell, floor_area)
			)
			var fixed_host: StringName = grid.fixed_floor_cover.get(cell, &"")
			if fixed_host != &"":
				fixed_room = fixed_host
				if definition.definition_id not in INDOOR:
					terrain_error = &"indoor_only_furniture"
			if terrain_error != &"" or bed_blocked:
				return &"bed_space" if bed_blocked else terrain_error
			if grid.shelter_doors.has(cell):
				return &"blocked_entrance"
			if grid.floor_owners.has(cell):
				var owner: BuildingState = facilities[grid.floor_owners[cell]]
				if (
					owner.definition_id == &"b_hut"
					and (
						cell
						in bed_cells(
							definitions.get_definition(owner.definition_id),
							owner.origin,
							owner.facing
						)
					)
				):
					return &"bed_space"
				if definition.definition_id not in INDOOR or not floor_area.is_empty():
					return &"indoor_only_furniture"
				room = grid.floor_owners[cell]
	if room != &"" or fixed_room != &"":
		for y: int in range(area.position.y, area.end.y):
			for x: int in range(area.position.x, area.end.x):
				if (
					(room != &"" and grid.floor_owners.get(Vector2i(x, y), &"") != room)
					or (
						fixed_room != &""
						and grid.fixed_floor_cover.get(Vector2i(x, y), &"") != fixed_room
					)
				):
					return &"outside_floor"
	return (
		&"needs_shelter"
		if (
			definition.definition_id == &"b_medical_cot"
			and (
				(room == &"" and fixed_room == &"")
				or (room != &"" and facilities[room].health <= 0.0)
			)
		)
		else &""
	)


func _covered_furniture(cell: Vector2i, floor_area: Array[Vector2i]) -> bool:
	if not grid.occupied.has(cell):
		return true
	for facility: BuildingState in facilities.values():
		var definition: BuildingDefinition = definitions.get_definition(facility.definition_id)
		if cell not in solid_cells(definition, facility.origin, facility.facing):
			continue
		if facility.definition_id not in INDOOR:
			return false
		for point: Vector2i in solid_cells(definition, facility.origin, facility.facing):
			if point not in floor_area:
				return false
		return true
	return false


func can_restore(definition: BuildingDefinition, origin: Vector2i, facing: int) -> bool:
	var area := footprint(definition, origin, facing)
	var room_id: StringName = &""
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			if (
				grid.space_at(cell) != &"surface"
				or not grid.is_walkable(cell)
				or grid.shelter_doors.has(cell)
			):
				return false
			if grid.floor_owners.has(cell):
				room_id = grid.floor_owners[cell]
				var owner: BuildingState = facilities[grid.floor_owners[cell]]
				if (
					owner.definition_id == &"b_hut"
					and (
						cell
						in bed_cells(
							definitions.get_definition(owner.definition_id),
							owner.origin,
							owner.facing
						)
					)
				):
					return false
				if definition.definition_id not in INDOOR or grid.shelter_doors.has(cell):
					return false
			elif grid.ruins.has(cell):
				return false
	if room_id != &"":
		for y: int in range(area.position.y, area.end.y):
			for x: int in range(area.position.x, area.end.x):
				if grid.floor_owners.get(Vector2i(x, y), &"") != room_id:
					return false
	return true


func _terrain_error(cell: Vector2i, building: StringName, roof_floor := false) -> StringName:
	if grid.ruins.has(cell):
		return &"uncleared_ruins"
	var terrain := grid.terrain_at(cell)
	if building == &"b_fish_trap":
		return (
			&""
			if grid.is_walkable(cell) and grid.fishing_anchors.has(cell)
			else &"needs_fishing_anchor"
		)
	if (
		terrain == WorldGrid.Terrain.PATH
		and not (grid.fixed_floor_cover.has(cell) and building in INDOOR)
	):
		return &"protected_path"
	if (
		(not grid.is_walkable(cell) and not (roof_floor and grid.occupied.has(cell)))
		or terrain == WorldGrid.Terrain.SHALLOW_WATER
	):
		return &"blocked_ground"
	if (
		(building == &"b_snare" and grid.snare_region(cell) == &"")
		or (building == &"b_garden" and terrain != WorldGrid.Terrain.GRASS)
	):
		return &"needs_forest" if building == &"b_snare" else &"needs_soil"
	var coast_error: StringName = &""
	if terrain == WorldGrid.Terrain.SAND:
		for side: Vector2i in SIDES:
			if grid.terrain_at(cell + side) <= WorldGrid.Terrain.SHALLOW_WATER:
				coast_error = &"high_tide"
				break
	return coast_error

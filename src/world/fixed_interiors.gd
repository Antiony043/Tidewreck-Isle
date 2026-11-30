class_name FixedInteriors
extends Node2D

const ANCHOR_TEXTURE: Texture2D = preload("res://assets/sprites/buildings/interior_anchors.svg")
const ANCHOR_FRAMES := {
	&"archive_z02_a": 0,
	&"fishing_manual": 1,
	&"clinic_cabinet": 2,
	&"village_dispatch": 3,
	&"archive_z04_b": 4,
	&"marsh_monitor": 5,
	&"ridge_toolrack": 6,
	&"relay_console": 7,
	&"maintenance_quarters_cabinet": 8,
	&"quarry_toolroom": 9,
	&"sealed_medicine_shelf": 10,
	&"observation_table": 11
}
const ROOM_ART := [
	[
		preload("res://assets/sprites/buildings/forestry_floor.svg"),
		preload("res://assets/sprites/buildings/forestry_structure.svg"),
		preload("res://assets/sprites/buildings/forestry_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/fishing_floor.svg"),
		preload("res://assets/sprites/buildings/fishing_structure.svg"),
		preload("res://assets/sprites/buildings/fishing_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/clinic_floor.svg"),
		preload("res://assets/sprites/buildings/clinic_structure.svg"),
		preload("res://assets/sprites/buildings/clinic_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/dispatch_floor.svg"),
		preload("res://assets/sprites/buildings/dispatch_structure.svg"),
		preload("res://assets/sprites/buildings/dispatch_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/pump_floor.svg"),
		preload("res://assets/sprites/buildings/pump_structure.svg"),
		preload("res://assets/sprites/buildings/pump_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/monitor_floor.svg"),
		preload("res://assets/sprites/buildings/monitor_structure.svg"),
		preload("res://assets/sprites/buildings/monitor_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/warehouse_floor.svg"),
		preload("res://assets/sprites/buildings/warehouse_structure.svg"),
		preload("res://assets/sprites/buildings/warehouse_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/relay_floor.svg"),
		preload("res://assets/sprites/buildings/relay_structure.svg"),
		preload("res://assets/sprites/buildings/relay_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/quarters_floor.svg"),
		preload("res://assets/sprites/buildings/quarters_structure.svg"),
		preload("res://assets/sprites/buildings/quarters_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/toolroom_floor.svg"),
		preload("res://assets/sprites/buildings/toolroom_structure.svg"),
		preload("res://assets/sprites/buildings/toolroom_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/sealed_floor.svg"),
		preload("res://assets/sprites/buildings/sealed_structure.svg"),
		preload("res://assets/sprites/buildings/sealed_roof.svg")
	],
	[
		preload("res://assets/sprites/buildings/observation_floor.svg"),
		preload("res://assets/sprites/buildings/observation_structure.svg"),
		preload("res://assets/sprites/buildings/observation_roof.svg")
	]
]
var viewer: Node2D
var passages: Array[Vector2i] = []
var _grid: WorldGrid
var _rooms: Array[Dictionary] = []
var _original: Dictionary[Vector2i, int] = {}
var _walls: Dictionary[Vector2i, bool] = {}
var _body: StaticBody2D
var _inside_roofs: Dictionary[StringName, bool] = {}
var _roof_fades: Dictionary[StringName, Tween] = {}


func initialize(grid: WorldGrid, layout: IslandLayout) -> void:
	_grid = grid
	_rooms = layout.interiors
	for room: Dictionary in _rooms:
		var bounds: Rect2i = room.bounds
		for y: int in range(bounds.position.y, bounds.end.y):
			for x: int in range(bounds.position.x, bounds.end.x):
				var cell := Vector2i(x, y)
				_original[cell] = grid.terrain_at(cell)
				if not bounds.grow(-1).has_point(cell) and cell not in room.doors:
					_walls[cell] = true
		_build_presentation(room)
	install([])


func _build_presentation(room: Dictionary) -> void:
	var building := Node2D.new()
	building.name = room.id
	building.position = Vector2(room.bounds.position * 16)
	add_child(building)
	var size := Vector2(room.bounds.size * 16)
	var shadow := Polygon2D.new()
	shadow.name = "Shadow"
	shadow.polygon = PackedVector2Array(
		[Vector2(4, 8), Vector2(size.x + 7, 8), size + Vector2(7, 7), Vector2(4, size.y + 7)]
	)
	shadow.color = Color(0.08, 0.14, 0.12, 0.32)
	building.add_child(shadow)
	var art: Array = ROOM_ART[int(room.style)]
	var floor_art := Sprite2D.new()
	floor_art.name = "Floor"
	floor_art.centered = false
	floor_art.texture = art[0]
	building.add_child(floor_art)
	var structure := Polygon2D.new()
	structure.name = "Structure"
	structure.texture = art[1]
	structure.z_index = 1
	building.add_child(structure)
	var roof := Node2D.new()
	roof.name = "Roof"
	roof.z_index = 5
	building.add_child(roof)
	var roof_art := Polygon2D.new()
	roof_art.name = "Art"
	roof_art.texture = art[2]
	roof.add_child(roof_art)


func _update_passage_art(room: Dictionary) -> void:
	var size := Vector2(room.bounds.size * 16)
	var polygon := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
	for cell: Vector2i in passages:
		if not room.bounds.has_point(cell):
			continue
		var at := Vector2((cell - room.bounds.position) * 16)
		var opening := PackedVector2Array(
			[at, at + Vector2(16, 0), at + Vector2(16, 16), at + Vector2(0, 16)]
		)
		# Saved passages only remove boundary cells; the interior polygon stays connected.
		polygon = Geometry2D.exclude_polygons(polygon, opening)[0]
	for path: String in ["Structure", "Roof/Art"]:
		var art := get_node(String(room.id) + "/" + path) as Polygon2D
		art.polygon = polygon
		art.uv = polygon


func clear_geometry() -> void:
	for cell: Vector2i in _original:
		_grid._terrain[cell.y * _grid.map_size.x + cell.x] = _original[cell]
	_grid.fixed_floor_cover.clear()
	if _body != null:
		remove_child(_body)
		_body.free()
		_body = null


func install(open_cells: Array[Vector2i]) -> void:
	clear_geometry()
	passages = open_cells.duplicate()
	_body = StaticBody2D.new()
	_body.name = "Walls"
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	for cell: Vector2i in _original:
		var wall := _walls.has(cell) and cell not in passages
		_grid._terrain[cell.y * _grid.map_size.x + cell.x] = (
			WorldGrid.Terrain.ROCK if wall else WorldGrid.Terrain.PATH
		)
		if wall:
			var collider := CollisionShape2D.new()
			var shape := RectangleShape2D.new()
			shape.size = Vector2(16, 16)
			collider.shape = shape
			collider.position = _grid.cell_to_world(cell)
			_body.add_child(collider)
	for room: Dictionary in _rooms:
		_update_passage_art(room)
		var floor_area: Rect2i = room.bounds.grow(-1)
		for y: int in range(floor_area.position.y, floor_area.end.y):
			for x: int in range(floor_area.position.x, floor_area.end.x):
				_grid.fixed_floor_cover[Vector2i(x, y)] = StringName(room.id)


func _process(_delta: float) -> void:
	if viewer != null:
		update_roofs(viewer.position)


func update_roofs(at: Vector2) -> void:
	var cell := _grid.world_to_cell(at)
	for room: Dictionary in _rooms:
		var id := StringName(room.id)
		var inside: bool = room.bounds.has_point(cell)
		if inside == _inside_roofs.get(id, false):
			continue
		_inside_roofs[id] = inside
		var roof := get_node(String(room.id) + "/Roof") as Node2D
		if _roof_fades.has(id):
			_roof_fades[id].kill()
		if inside:
			roof.modulate.a = 0.45
			var fade := roof.create_tween()
			fade.tween_property(roof, "modulate:a", 0.05, 0.14)
			_roof_fades[id] = fade
		else:
			roof.modulate.a = 1.0


func to_snapshot() -> Dictionary:
	var cells: Array = []
	for cell: Vector2i in passages:
		cells.append([cell.x, cell.y])
	return {"passages": cells}


func restore(data: Variant, legacy: bool, preserved_cells: Array[Vector2i]) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_fixed_interiors")
	var cells: Array[Vector2i] = []
	if legacy:
		for cell: Vector2i in preserved_cells:
			if _walls.has(cell) and cell not in cells:
				cells.append(cell)
	else:
		if not data is Dictionary or not data.get("passages") is Array:
			return invalid
		for row: Variant in data.passages:
			var point := SnapshotCodec.decode_position(row)
			if not point.ok or point.position != point.position.floor():
				return invalid
			var cell := Vector2i(point.position)
			if not _walls.has(cell) or cell in cells:
				return invalid
			cells.append(cell)
		for cell: Vector2i in preserved_cells:
			if _walls.has(cell) and cell not in cells:
				return invalid
	install(cells)
	return OperationResult.success()

class_name WorldView
extends Node2D

const ENTITY_TEXTURE: Texture2D = preload("res://assets/sprites/tiles/world_objects.svg")
const PALM_TEXTURE: Texture2D = preload("res://assets/sprites/environment/palm_canopy.svg")
const PALM_CROWN: Texture2D = preload("res://assets/sprites/environment/palm_crown.svg")
const TREE_CHUNK_SIZE := 256.0
const FLOOR_CLIP = preload("res://assets/sprites/environment/clip_indoor_floor.gdshader")
const SITE_TEXTURE: Texture2D = preload("res://assets/sprites/tiles/expedition_sites.svg")
const SITE_FRAMES := {
	&"relay_console": 0, &"village_dispatch": 1, &"quarry_toolroom": 2, &"marsh_monitor": 3
}
const WORKSHOP_TEXTURE: Texture2D = preload("res://assets/sprites/tiles/survey_workshops.svg")
const WORKSHOP_FRAMES := {
	&"fishing_manual": 0, &"fishing_bow_chart": 0, &"ridge_toolrack": 1, &"observation_table": 2
}
var fixed_interiors: FixedInteriors
var cave_view: CaveView
var selected: WorldEntityState
var _grid: WorldGrid
var _anchor_sprites: Dictionary[Vector2i, Sprite2D] = {}
var _viewer: Node2D
var _viewer_camera: Camera2D
var _tree_chunks: Dictionary[Vector2i, Array] = {}
var _tree_candidates: Array[Sprite2D] = []
var _tree_window := Rect2i()
var _last_tree_position := Vector2(INF, INF)
var _last_tree_span := Vector2.ZERO
var _open_chest: Sprite2D


func initialize(grid: WorldGrid, state: WorldState, viewer: Node2D = null) -> void:
	_grid = grid
	_viewer = viewer
	if viewer != null:
		_viewer_camera = viewer.get_node_or_null("Camera2D") as Camera2D
	state.gather_changed.connect(_show_gather_state)
	WorldScenery.new().paint(grid, $Terrain, $Cover, $Blocking)
	var body := StaticBody2D.new()
	body.name = "TerrainCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	for rect: Rect2i in grid.blocked_rectangles():
		var shape := RectangleShape2D.new()
		shape.size = Vector2(rect.size * WorldGrid.CELL_SIZE)
		var collider := CollisionShape2D.new()
		collider.shape = shape
		collider.position = Vector2(rect.position * WorldGrid.CELL_SIZE) + shape.size / 2.0
		body.add_child(collider)
	for entity: WorldEntityState in state.entities.get_all():
		if entity.kind in [&"boar", &"cave_exit", &"ground_bag"]:
			continue
		var sprite := Sprite2D.new()
		sprite.name = String(entity.instance_id)
		sprite.texture = ENTITY_TEXTURE
		sprite.region_enabled = true
		var frame: int = (
			0 if entity.kind == &"container" else (1 if entity.kind == &"gather" else 3)
		)
		match entity.instance_id:
			&"coast_fiber_01":
				frame = 2
			&"coast_stone_01", &"ridge_loose_stone":
				frame = 4
			&"coast_clay_01":
				frame = 5
			&"coast_shellfish_01", &"estuary_shellfish":
				frame = 6
		if entity.kind == &"creek":
			frame = 7
		elif entity.kind == &"sea":
			frame = 8
		sprite.region_rect = Rect2(frame * 16, 0, 16, 16)
		sprite.position = entity.position + Vector2(0, -5)
		if entity.kind == &"interest":
			sprite.texture = preload("res://assets/sprites/tiles/interest_sites.svg")
			var point := grid._layout.point_of_interest(entity.instance_id)
			sprite.region_rect = Rect2(int(point.style) * 64, 0, 64, 64)
			sprite.position = entity.position + Vector2(0, -24)
			for room: Dictionary in grid._layout.interiors:
				if room.poi == String(entity.instance_id):
					# The room renderer supplies the building; keep only its gameplay anchor.
					sprite.hide()

		elif String(entity.instance_id).begins_with("supply_"):
			sprite.texture = preload("res://assets/sprites/tiles/supply_containers.svg")
			var index := String(entity.instance_id).right(2).to_int() - 1
			sprite.region_rect = Rect2(index * 16, 0, 16, 24)
			sprite.position = entity.position + Vector2(0, -8)
		elif entity.kind == &"fish_anchor":
			sprite.texture = preload("res://assets/sprites/tiles/fishing_anchor.svg")
			sprite.region_enabled = false
			_anchor_sprites[grid.world_to_cell(entity.position)] = sprite
		elif String(entity.instance_id).begins_with("drift_"):
			sprite.texture = preload("res://assets/sprites/tiles/drift_pack.svg")
			sprite.region_enabled = false
			sprite.hframes = 2
		elif String(entity.instance_id).begins_with("forest_berry_"):
			sprite.texture = preload("res://assets/sprites/tiles/berry_patch.svg")
			sprite.region_enabled = false
			sprite.hframes = 2
		elif (
			String(entity.instance_id).begins_with("ridge_ore_")
			or String(entity.instance_id).begins_with("quarry_ore_")
		):
			sprite.texture = preload("res://assets/sprites/tiles/ore_vein.svg")
			if (
				NewGameFactory.LOADOUT.gather_points[String(entity.instance_id)].item
				== "sulfur_ore"
			):
				sprite.texture = preload("res://assets/sprites/tiles/sulfur_vein.svg")
			sprite.region_enabled = false
			sprite.hframes = 2
		elif (
			String(entity.instance_id).begins_with("forest_grass_")
			or String(entity.instance_id).begins_with("forest_herb_")
		):
			sprite.texture = preload("res://assets/sprites/tiles/forest_plants.svg")
			sprite.region_rect = Rect2(
				16 if String(entity.instance_id).begins_with("forest_herb_") else 0, 0, 16, 16
			)
		elif WORKSHOP_FRAMES.has(entity.instance_id):
			sprite.texture = WORKSHOP_TEXTURE
			sprite.region_rect = Rect2(WORKSHOP_FRAMES[entity.instance_id] * 32, 0, 32, 32)
			sprite.position = entity.position + Vector2(0, -10)
		elif entity.instance_id == &"rescue_buoy":
			sprite.texture = preload("res://assets/sprites/tiles/rescue_buoy.svg")
			sprite.region_enabled = false
			sprite.position = entity.position + Vector2(0, -10)
		elif (
			String(entity.instance_id).begins_with("archive_z")
			or (
				entity.instance_id
				in [
					&"water_treatment_rack",
					&"charcoal_toolboard",
					&"east_dock_box",
					&"line_camp_ledger",
					&"maintenance_quarters_cabinet"
				]
			)
		):
			sprite.texture = preload("res://assets/sprites/tiles/island_archives.svg")
			sprite.region_rect = Rect2(
				24 if entity.instance_id == &"archive_z07_b" else 0, 0, 24, 24
			)
		elif entity.kind == &"quest_site":
			sprite.texture = SITE_TEXTURE
			sprite.region_rect = Rect2(SITE_FRAMES[entity.instance_id] * 40, 0, 40, 40)
			sprite.position = entity.position + Vector2(0, -14)
		if entity.instance_id in [&"poi_z01_01", &"poi_z01_02"]:
			sprite.texture = preload("res://assets/sprites/environment/coast_wrecks.svg")
			sprite.region_rect = Rect2(
				0 if entity.instance_id == &"poi_z01_01" else 128, 0, 128, 96
			)
			sprite.position = entity.position + Vector2(0, -24)
		elif entity.instance_id == &"coast_marker_01":
			sprite.texture = preload("res://assets/sprites/environment/coast_marker.svg")
			sprite.region_enabled = false
			sprite.position = entity.position + Vector2(0, -20)
		elif (
			String(entity.instance_id).begins_with("forest_grass_")
			or String(entity.instance_id).begins_with("forest_herb_")
		):
			for room: Dictionary in grid._layout.interiors:
				if room.bounds.has_point(grid.world_to_cell(entity.position)):
					sprite.texture = preload("res://assets/sprites/environment/stored_forage.svg")
					sprite.region_rect = Rect2(
						32 if String(entity.instance_id).begins_with("forest_herb_") else 0,
						0,
						32,
						32
					)
					sprite.position = entity.position + Vector2(0, -10)
		if FixedInteriors.ANCHOR_FRAMES.has(entity.instance_id):
			sprite.texture = FixedInteriors.ANCHOR_TEXTURE
			sprite.region_enabled = true
			sprite.hframes = 1
			sprite.region_rect = Rect2(
				FixedInteriors.ANCHOR_FRAMES[entity.instance_id] * 32, 0, 32, 32
			)
			sprite.position = entity.position + Vector2(0, -10)
		if not grid._layout.portal_for(entity.instance_id).is_empty():
			sprite.hide()
		if entity.instance_id == &"relay_console":
			var lamp := Polygon2D.new()
			lamp.name = "PowerLamp"
			lamp.polygon = PackedVector2Array(
				[Vector2(-4, -17), Vector2(3, -17), Vector2(3, -13), Vector2(-4, -13)]
			)
			lamp.color = Color("#aeffd4")
			lamp.hide()
			sprite.add_child(lamp)
		$Objects.add_child(sprite)
		if entity.kind == &"tree":
			sprite.texture = PALM_TEXTURE
			sprite.region_enabled = false
			sprite.hframes = 2
			sprite.offset = Vector2(0, -20)
			sprite.position = entity.position + Vector2(0, -12)
			sprite.z_index = 1
			var crown := Sprite2D.new()
			crown.name = "Crown"
			crown.texture = PALM_CROWN
			crown.offset = sprite.offset
			crown.z_as_relative = false
			crown.z_index = 1
			sprite.add_child(crown)
			var chunk := Vector2i((entity.position / TREE_CHUNK_SIZE).floor())
			if not _tree_chunks.has(chunk):
				_tree_chunks[chunk] = []
			_tree_chunks[chunk].append(sprite)
			var trunk := StaticBody2D.new()
			trunk.name = "Trunk"
			trunk.position.y = 12
			var shape := CollisionShape2D.new()
			var circle := CircleShape2D.new()
			circle.radius = 4
			shape.shape = circle
			trunk.add_child(shape)
			sprite.add_child(trunk)
		if entity.kind in [&"gather", &"tree"]:
			_clip_outdoor_art(sprite, entity.position, grid._layout)
			if entity.kind == &"tree":
				_clip_outdoor_art(sprite.get_node("Crown"), entity.position, grid._layout)
			_show_gather_state(entity)
	fixed_interiors = FixedInteriors.new()
	fixed_interiors.name = "FixedInteriors"
	fixed_interiors.viewer = viewer
	add_child(fixed_interiors)
	move_child(fixed_interiors, $Objects.get_index())
	fixed_interiors.initialize(grid, grid._layout)
	cave_view = CaveView.new()
	cave_view.name = "CaveView"
	add_child(cave_view)
	cave_view.initialize(grid, viewer)
	queue_redraw()


func restore_relay_power() -> void:
	$Objects/relay_console/PowerLamp.show()


func _show_gather_state(entity: WorldEntityState) -> void:
	var sprite := $Objects.get_node(String(entity.instance_id)) as Sprite2D
	if (
		String(entity.instance_id).begins_with("forest_berry_")
		or String(entity.instance_id).begins_with("drift_")
		or String(entity.instance_id).begins_with("ridge_ore_")
		or String(entity.instance_id).begins_with("quarry_ore_")
	):
		sprite.frame = 1 if entity.depleted else 0
		return
	if entity.kind == &"tree":
		sprite.frame = 1 if entity.depleted else 0
		sprite.get_node("Crown").visible = not entity.depleted
		_last_tree_position = Vector2(INF, INF)
		sprite.get_node("Trunk").set_deferred("collision_layer", 0 if entity.depleted else 1)
		return
	sprite.modulate = Color(0.65, 0.68, 0.65, 0.52) if entity.depleted else Color.WHITE


func set_fire_lit(id: StringName, lit: bool) -> void:
	var body := $Objects.get_node(String(id))
	body.get_node("Visual").frame = 1 if lit else 0
	body.get_node("Firelight").enabled = lit


func set_open_container(id: StringName) -> void:
	if _open_chest != null:
		_open_chest.frame = 0
		_open_chest = null
	if id == &"":
		return
	var body := $Objects.get_node_or_null(String(id))
	if body != null and body.get_meta("opens_lid", false):
		_open_chest = body.get_node("Visual")
		_open_chest.frame = 1


func place_facility(facility: BuildingState, definition: BuildingDefinition) -> void:
	if facility.fish_trap != null:
		_anchor_sprites[facility.origin].hide()
	var body := StaticBody2D.new()
	body.name = String(facility.instance_id)
	var area := PlacementRules.footprint(definition, facility.origin, facility.facing)
	body.set_meta("footprint", area.size)
	body.set_meta("opens_lid", facility.definition_id == &"b_chest" and facility.health > 0.0)
	body.position = (Vector2(area.position) + Vector2(area.size) * 0.5) * WorldGrid.CELL_SIZE
	var sprite := Sprite2D.new()
	sprite.name = "Visual"
	orient_building(sprite, definition, facility.facing)
	if definition.definition_id in PlacementRules.INDOOR:
		sprite.z_index = 1
	body.add_child(sprite)
	if facility.garden != null:
		for plot: int in 4:
			var plant := Sprite2D.new()
			plant.texture = preload("res://assets/sprites/camp/garden_growth.svg")
			plant.hframes = 6
			plant.frame = facility.garden.stage(plot)
			plant.position = Vector2(-6 + (plot % 2) * 13, -7 + floori(plot / 2.0) * 13)
			sprite.add_child(plant)
		facility.garden.stage_changed.connect(
			func(plot: int, stage: int) -> void: sprite.get_child(plot).frame = stage
		)
	if facility.definition_id in [&"b_firepit", &"b_signal_brazier", &"b_lamp_post"]:
		var glow := PointLight2D.new()
		glow.name = "Firelight"
		glow.texture = preload("res://assets/sprites/tiles/fire_glow.tres")
		glow.energy = 0.8
		glow.enabled = facility.lit
		if facility.definition_id == &"b_lamp_post":
			glow.texture_scale = 4.0
			sprite.frame = int(facility.lit)
		body.add_child(glow)
	if definition.walkable_floor.has_area():
		for cell: Vector2i in PlacementRules.solid_cells(
			definition, facility.origin, facility.facing
		):
			var collider := CollisionShape2D.new()
			var shape := RectangleShape2D.new()
			shape.size = Vector2.ONE * WorldGrid.CELL_SIZE
			collider.shape = shape
			collider.position = (
				Vector2(cell * WorldGrid.CELL_SIZE) + Vector2.ONE * 8 - body.position
			)
			body.add_child(collider)
	else:
		var collider := CollisionShape2D.new()
		var shape := RectangleShape2D.new()
		shape.size = Vector2(area.size) * WorldGrid.CELL_SIZE
		collider.shape = shape
		body.add_child(collider)
	if definition.roof_texture != null:
		var roof := Sprite2D.new()
		roof.name = "Roof"
		roof.texture = definition.roof_texture
		roof.rotation = -facility.facing * PI / 2.0
		roof.z_index = 5
		body.add_child(roof)
		var sensor := Area2D.new()
		sensor.collision_layer = 0
		sensor.collision_mask = 2
		var shape := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = Vector2(definition.walkable_floor.size) * WorldGrid.CELL_SIZE
		var floor_center := (
			Vector2(definition.walkable_floor.position)
			+ Vector2(definition.walkable_floor.size) * 0.5
			- Vector2(definition.footprint) * 0.5
		)
		sensor.rotation = -facility.facing * PI / 2.0
		sensor.position = (floor_center * WorldGrid.CELL_SIZE).rotated(sensor.rotation)
		shape.shape = box
		sensor.add_child(shape)
		body.add_child(sensor)
		sensor.body_entered.connect(
			func(_actor: Node2D) -> void:
				roof.create_tween().tween_property(roof, "modulate:a", 0.18, 0.15)
		)
		sensor.body_exited.connect(
			func(_actor: Node2D) -> void:
				roof.create_tween().tween_property(roof, "modulate:a", 1.0, 0.15)
		)
	$Objects.add_child(body)
	if (
		facility.health <= 0
		or facility.barrel != null
		or facility.fish_trap != null
		or facility.kiln != null
		or facility.distiller != null
		or facility.smoker != null
		or facility.snare != null
	):
		refresh_facility(facility)


func refresh_facility(facility: BuildingState) -> void:
	var body: StaticBody2D = $Objects.get_node(String(facility.instance_id))
	var sprite: Sprite2D = body.get_node("Visual")
	if facility.health <= 0:
		body.collision_layer = 0
		if _open_chest == sprite:
			_open_chest = null
		body.set_meta("opens_lid", false)
		sprite.frame = 0
		sprite.texture = preload("res://assets/sprites/tiles/facility_ruins.svg")
		sprite.hframes = 1
		sprite.rotation = 0
		sprite.flip_h = false
		sprite.scale = Vector2(body.get_meta("footprint")) * 0.5
		if body.has_node("Roof"):
			body.get_node("Roof").hide()
		for child: CanvasItem in sprite.get_children():
			child.hide()
		if body.has_node("Firelight"):
			body.get_node("Firelight").enabled = false
	elif body.has_node("Firelight"):
		set_fire_lit(facility.instance_id, facility.lit)
	elif (
		facility.barrel != null
		or facility.fish_trap != null
		or facility.kiln != null
		or facility.distiller != null
		or facility.smoker != null
		or facility.snare != null
	):
		sprite.frame = facility_frame(facility)


static func facility_frame(facility: BuildingState) -> int:
	if facility.snare != null:
		return 2 if facility.snare.output_quantity() > 0 else (1 if facility.snare.running else 0)
	if facility.barrel != null:
		var barrel := facility.barrel
		if barrel.salt_ready:
			return 4
		if barrel.salt_mode:
			return 3 if barrel.water_l > 0.0 else 2
		return int(barrel.water_l > 0.0)
	if facility.fish_trap != null:
		var trap := facility.fish_trap
		return 2 if trap.catch_count() > 0 else int(trap.running and trap.bait > 0)
	var working := false
	var ready := false
	if facility.kiln != null:
		working = facility.kiln.is_working()
		ready = facility.kiln.has_output()
	elif facility.distiller != null:
		working = facility.distiller.remaining > 0.0
		ready = facility.distiller.output_l > 0.0
	elif facility.smoker != null:
		working = facility.smoker.is_working()
		ready = facility.smoker.has_output()
	else:
		return int(facility.lit)
	if ready:
		return 2 if working else 3
	return int(working)


func remove_facility(facility: BuildingState) -> void:
	var body: StaticBody2D = $Objects.get_node(String(facility.instance_id))
	if _open_chest == body.get_node("Visual"):
		_open_chest = null
	body.collision_layer = 0
	body.queue_free()
	if selected != null and selected.instance_id == facility.instance_id:
		selected = null
	if facility.fish_trap != null:
		_anchor_sprites[facility.origin].show()


static func orient_building(sprite: Sprite2D, definition: BuildingDefinition, facing: int) -> void:
	sprite.texture = definition.texture
	sprite.hframes = definition.visual_frames
	sprite.flip_h = facing in [1, 2] and not definition.walkable_floor.has_area()
	sprite.rotation = -facing * PI / 2.0


func _draw() -> void:
	if _grid == null:
		return
	draw_rect(Rect2(Vector2.ZERO, Vector2(_grid.map_size * 16)), Color("183e50"))


func _process(_delta: float) -> void:
	$Target.visible = selected != null
	if selected != null:
		$Target.position = selected.position + Vector2(0, -19)
	_update_tree_occlusion()


func _update_tree_occlusion() -> void:
	if _viewer == null:
		return
	var feet := _viewer.global_position
	var span := (
		Vector2(get_viewport_rect().size) / _viewer_camera.zoom
		if _viewer_camera != null
		else Vector2(640, 360)
	)
	if feet == _last_tree_position and span == _last_tree_span:
		return
	_last_tree_position = feet
	_last_tree_span = span
	var visible_area := Rect2(feet - span * 0.5, span).grow(80.0)
	var first := Vector2i((visible_area.position / TREE_CHUNK_SIZE).floor())
	var last := Vector2i((visible_area.end / TREE_CHUNK_SIZE).floor())
	var window := Rect2i(first, last - first + Vector2i.ONE)
	if window != _tree_window:
		for sprite: Sprite2D in _tree_candidates:
			var crown: Sprite2D = sprite.get_node("Crown")
			crown.z_index = 1
			crown.modulate.a = 1.0
		_tree_candidates.clear()
		for y: int in range(window.position.y, window.end.y):
			for x: int in range(window.position.x, window.end.x):
				_tree_candidates.append_array(_tree_chunks.get(Vector2i(x, y), []))
		_tree_window = window
	var player_area := Rect2(feet + Vector2(-10, -30), Vector2(20, 30))
	for sprite: Sprite2D in _tree_candidates:
		var crown: Sprite2D = sprite.get_node("Crown")
		if not crown.visible:
			continue
		var root := sprite.global_position + Vector2(0, 12)
		var behind := feet.y < root.y
		crown.z_index = 3 if behind else 1
		var crown_area := Rect2(root + Vector2(-32, -72), Vector2(64, 55))
		crown.modulate.a = 0.52 if behind and crown_area.intersects(player_area) else 1.0


func _clip_outdoor_art(sprite: Sprite2D, root: Vector2, layout: IslandLayout) -> void:
	var art_area := sprite.global_transform * sprite.get_rect()
	var floors: Array[Vector4] = []
	for room: Dictionary in layout.interiors:
		if room.bounds.has_point(_grid.world_to_cell(root)):
			continue
		var floor_area := Rect2(
			Vector2(room.bounds.position + Vector2i.ONE) * 16,
			Vector2(room.bounds.size - Vector2i(2, 2)) * 16
		)
		if art_area.intersects(floor_area):
			floors.append(
				Vector4(
					floor_area.position.x, floor_area.position.y, floor_area.end.x, floor_area.end.y
				)
			)
	if floors.is_empty():
		return
	var mask := ShaderMaterial.new()
	mask.shader = FLOOR_CLIP
	mask.set_shader_parameter("floor_count", floors.size())
	mask.set_shader_parameter("floor_a", floors[0])
	if floors.size() > 1:
		mask.set_shader_parameter("floor_b", floors[1])
	sprite.material = mask

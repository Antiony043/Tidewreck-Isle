class_name ForestDeer
extends Node2D

signal died(deer: ForestDeer)

const METRE := WorldGrid.CELL_SIZE
const TEXTURE := preload("res://assets/sprites/animals/forest_deer.svg")
var entity: WorldEntityState
var definition: EnemyDefinition
var health := 35.0
var phase: StringName = &"graze"
var home: Vector2
var facing := Vector2.DOWN
var last_known := Vector2.ZERO
var flee_goal := Vector2.ZERO
var remaining := 8.0
var _low_frequency := false
var _moving := false
var _stride_distance := 0.0
var _hurt_left := 0.0
var _nav: NavigationService
var _trees: Array[WorldEntityState] = []
var _path: Array[Vector2i] = []
var _goal := Vector2i.MAX
var _path_age := 0.0
var _roam_step := 0
var _sprite := Sprite2D.new()
var _caption := Label.new()


func setup(
	source: WorldEntityState, species: EnemyDefinition, nav: NavigationService, world: WorldState
) -> void:
	entity = source
	definition = species
	health = species.max_health
	position = source.position
	home = position
	last_known = position
	flee_goal = position
	_nav = nav
	for tree: WorldEntityState in world.entities.get_all():
		if tree.kind == &"tree":
			_trees.append(tree)
	z_index = 2
	_sprite.texture = TEXTURE
	_sprite.hframes = 6
	_sprite.vframes = 36
	_sprite.position.y = -7
	add_child(_sprite)
	_caption.position = Vector2(-48, -38)
	_caption.size = Vector2(96, 18)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_constant_override("outline_size", 3)
	_caption.add_theme_color_override("font_outline_color", Color("#202827"))
	add_child(_caption)
	_refresh_visual()


func hear_noise(at: Vector2, radius_m: float) -> void:
	if health > 0.0 and phase != &"flee" and position.distance_to(at) <= radius_m * METRE:
		_flee(at)


func _flee(at: Vector2) -> void:
	last_known = at
	var away := at.direction_to(position)
	if away == Vector2.ZERO:
		away = facing
	for angle: float in [0.0, 0.35, -0.35, 0.7, -0.7, 1.2, -1.2, 1.57, -1.57]:
		var candidate := position + away.rotated(angle) * 20.0 * METRE
		var route := _nav.get_path(
			_nav.grid.world_to_cell(position), _nav.grid.world_to_cell(candidate)
		)
		if not route.is_empty() and not _nav.trunk_at(candidate, _trees):
			flee_goal = candidate
			phase = &"flee"
			_path_age = 0.0
			return
	phase = &"alert"
	remaining = 3.0


func notice_scent(at: Vector2) -> void:
	if (
		health > 0.0
		and phase in [&"graze", &"alert", &"roam"]
		and home.distance_to(at) <= 32.0 * METRE
	):
		_flee(at)


func receive_hit(amount: float, origin: Vector2) -> void:
	if health <= 0.0:
		return
	health = maxf(0.0, health - amount)
	_hurt_left = 0.18
	if health == 0.0:
		phase = &"dead"
		entity.kind = &"carcass"
		entity.display_name = "林鹿尸体"
		_caption.text = ""
		died.emit(self)
	else:
		_flee(origin)
	_refresh_visual()


func advance(
	seconds: float, target: Vector2, night: bool, sneaking: bool, low_frequency := false
) -> void:
	if seconds <= 0.0 or health <= 0.0:
		return
	_low_frequency = low_frequency
	var left := seconds
	while left > 0.0000001:
		var dt := minf(left, 1.0 if low_frequency else 0.05)
		if low_frequency and phase in [&"graze", &"alert"]:
			dt = minf(dt, maxf(0.0, remaining))
		_moving = false
		if phase == &"flee":
			_walk(flee_goal, dt)
			if position.distance_to(flee_goal) < 3.0:
				phase = &"alert"
				remaining = 3.0
		else:
			var offset := target - position
			var sees := (
				not _low_frequency
				and offset.length() <= (7.0 if night else 14.0) * METRE * (0.6 if sneaking else 1.0)
				and (
					offset.length() <= 2.0 * METRE
					or facing.dot(offset.normalized()) >= cos(deg_to_rad(55.0))
				)
				and _nav.grid.has_line_of_sight(position, target)
			)
			if sees:
				_flee(target)
			elif phase == &"roam":
				_walk(flee_goal, dt, 0.6)
				if position.distance_to(flee_goal) < 3.0:
					phase = &"graze"
					remaining = 8.0
			else:
				remaining = maxf(0.0, remaining - dt)
				if remaining <= 0.0000001:
					phase = &"graze"
					remaining = 8.0
					if not night:
						var direction: Vector2 = [
							Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP
						][_roam_step]
						_roam_step = (_roam_step + 1) % 4
						var candidate := home + direction * 2.0 * METRE
						if (
							_nav.grid.is_walkable(_nav.grid.world_to_cell(candidate))
							and not _nav.trunk_at(candidate, _trees)
						):
							flee_goal = candidate
							phase = &"roam"
		_hurt_left = maxf(0.0, _hurt_left - dt)
		left -= dt
	entity.position = position
	_refresh_visual()

	_low_frequency = false


func _walk(goal: Vector2, dt: float, speed := 3.4) -> void:
	var end := _nav.grid.world_to_cell(goal)
	_path_age -= dt
	if _goal != end or _path_age <= 0.0:
		_goal = end
		_path_age = 0.8
		_path = _nav.get_path(_nav.grid.world_to_cell(position), end)
		if not _path.is_empty():
			_path.pop_front()
	var distance_left := speed * METRE * dt
	while distance_left > 0.0000001:
		if _path.is_empty() and _nav.grid.world_to_cell(position) != end:
			return
		var at := goal if _path.size() <= 1 else _nav.grid.cell_to_world(_path.front())
		var proposed := position.move_toward(
			at, minf(distance_left, 8.0) if _low_frequency else distance_left
		)
		var next := _nav.avoid_trunks(position, proposed, goal, _trees)
		if next != proposed and _path.size() > 1:
			_path.pop_front()
		if not _nav.grid.has_line_of_sight(position, next):
			_path_age = 0.0
			return
		var travelled := position.distance_to(next)
		distance_left -= travelled
		if next != position:
			facing = position.direction_to(next)
			position = next
			_moving = true
			_stride_distance += travelled
		if not _path.is_empty() and position.distance_to(at) < 2.0:
			_path.pop_front()
		if not _low_frequency or travelled <= 0.0000001 or position.distance_to(goal) < 0.001:
			break


func show_remains() -> void:
	entity.kind = &"animal_remains"
	entity.display_name = "林鹿残骸"
	_refresh_visual()


func to_snapshot() -> Dictionary:
	return {
		"id": String(entity.instance_id),
		"health": health,
		"phase": String(phase),
		"facing": SnapshotCodec.encode_position(facing),
		"last_known": SnapshotCodec.encode_position(last_known),
		"flee_goal": SnapshotCodec.encode_position(flee_goal),
		"remaining": remaining,
		"roam_step": _roam_step
	}


func restore(data: Dictionary, world: WorldState) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_deer")
	if (
		data.get("id") != String(entity.instance_id)
		or data.get("phase") not in ["graze", "alert", "roam", "flee", "dead"]
		or not SurvivalState.finite_nonnegative(data.get("health"))
		or data.health > definition.max_health
		or not SurvivalState.finite_nonnegative(data.get("remaining"))
		or data.remaining > 8.0
		or not ItemStack.finite_number(data.get("roam_step"))
		or data.roam_step < 0
		or data.roam_step > 3
		or data.roam_step != int(data.roam_step)
	):
		return invalid
	var dir := SnapshotCodec.decode_position(data.get("facing"))
	var known := SnapshotCodec.decode_position(data.get("last_known"))
	var goal := SnapshotCodec.decode_position(data.get("flee_goal"))
	var source := world.entities.get_entity(entity.instance_id)
	if (
		not dir.ok
		or not known.ok
		or not goal.ok
		or source == null
		or not _nav.grid.is_walkable(_nav.grid.world_to_cell(source.position))
		or (data.health == 0.0) != (data.phase == "dead")
		or (data.health == 0.0) != (source.kind in [&"carcass", &"animal_remains"])
		or (data.health > 0.0 and source.kind != &"deer")
	):
		return invalid
	entity = source
	position = source.position
	health = data.health
	phase = StringName(data.phase)
	facing = dir.position
	last_known = known.position
	flee_goal = goal.position
	remaining = data.remaining
	_roam_step = int(data.roam_step)
	_trees.clear()
	for tree: WorldEntityState in world.entities.get_all():
		if tree.kind == &"tree":
			_trees.append(tree)
	_moving = false
	_stride_distance = 0.0
	_hurt_left = 0.0
	_refresh_visual()
	return OperationResult.success()


func _refresh_visual() -> void:
	var row := 1 if _moving else 0
	var column := int(_stride_distance / 5.0) % 6 if _moving else 0
	if phase == &"dead":
		row = 8 if entity.kind == &"animal_remains" else 7
		column = 0
	elif _hurt_left > 0.0:
		row = 6
		column = mini(5, int((0.18 - _hurt_left) / 0.18 * 6.0))
	elif phase == &"flee" and _moving:
		row = 4
	elif phase == &"alert":
		row = 2
	var direction := (
		(1 if facing.x < 0.0 else 2)
		if absf(facing.x) > absf(facing.y)
		else (3 if facing.y < 0.0 else 0)
	)
	_sprite.frame_coords = Vector2i(column, row * 4 + direction)
	_caption.text = "林鹿 · 惊奔" if phase == &"flee" else ""

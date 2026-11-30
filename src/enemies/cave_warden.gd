class_name CaveWarden
extends Node2D

signal heavy_strike(actor: CaveWarden, target_at: Vector2, damage: float)
signal died(actor: CaveWarden)
signal warned(actor: CaveWarden, text: String)

const HOME_CELL := Vector2i(42, 29)
const TERRITORY := Rect2i(36, 24, 18, 14)
const SPACE: StringName = &"cave_resonance"
const METRE := WorldGrid.CELL_SIZE
const WALK_SPEED := 1.6 * METRE
const POUNCE_SPEED := 3.2 * METRE
const TEXTURE := preload("res://assets/sprites/unknown/cave_warden.svg")
const WARNING := preload("res://assets/audio/warden/warning.wav")
const POUNCE := preload("res://assets/audio/warden/pounce.wav")
const HEAVY := preload("res://assets/audio/warden/heavy.wav")
const HURT := preload("res://assets/audio/warden/hurt.wav")
const DEATH := preload("res://assets/audio/warden/death.wav")
var entity: WorldEntityState
var definition: EnemyDefinition
var health := 240.0
var phase: StringName = &"rest"
var facing := Vector2.DOWN
var last_known: Vector2
var remaining := 0.0
var attack_allowed := true
var waiting_at: Vector2
var home: Vector2:
	get:
		return _nav.grid.cell_to_world(HOME_CELL)
var _recognition := 0.0
var _lost := 0.0
var _strike_at: Vector2
var _pounce_direction := Vector2.DOWN
var _low_frequency := false
var _nav: NavigationService
var _room_paths := AStarGrid2D.new()
var _path: Array[Vector2i] = []
var _goal := Vector2i.MAX
var _path_age := 0.0
var _animation_time := 0.0
var _hurt_left := 0.0
var _moving := false
var _remains := false
var _sprite := Sprite2D.new()
var _voice := AudioStreamPlayer2D.new()
var _hurt_sound := AudioStreamPlayer2D.new()
var _caption := Label.new()


func setup(source: WorldEntityState, species: EnemyDefinition, nav: NavigationService) -> void:
	entity = source
	definition = species
	health = species.max_health
	_nav = nav
	position = source.position
	last_known = home
	waiting_at = position
	_strike_at = position
	phase = &"rest" if position.is_equal_approx(home) else &"return"
	_room_paths.region = TERRITORY
	_room_paths.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_room_paths.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_room_paths.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_room_paths.update()
	z_index = 2
	z_as_relative = false
	var warning_ink := CanvasItemMaterial.new()
	warning_ink.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = warning_ink
	_sprite.name = "Visual"
	_sprite.texture = TEXTURE
	_sprite.hframes = 6
	_sprite.vframes = 36
	_sprite.position.y = -18
	add_child(_sprite)
	for sound: AudioStreamPlayer2D in [_voice, _hurt_sound]:
		sound.bus = &"Effects"
		sound.max_distance = 24.0 * METRE
		sound.volume_db = -6.0
		add_child(sound)
	_hurt_sound.stream = HURT
	_caption.position = Vector2(-76, -64)
	_caption.size = Vector2(152, 20)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_constant_override("outline_size", 3)
	_caption.add_theme_color_override("font_outline_color", Color("202b36"))
	_caption.material = warning_ink
	add_child(_caption)
	_update_visual()


func hear_noise(at: Vector2, radius_m: float) -> void:
	if (
		phase in [&"rest", &"search", &"return"]
		and _inside(at)
		and position.distance_to(at) <= radius_m * METRE
	):
		last_known = at
		phase = &"search"
		remaining = 12.0


func receive_hit(amount: float, origin: Vector2) -> void:
	if health <= 0.0:
		return
	health = maxf(0.0, health - amount)
	_hurt_left = 0.18
	if health == 0.0:
		phase = &"dead"
		remaining = 0.0
		entity.position = position
		entity.kind = &"container"
		entity.display_name = "巢卫遗体"
		_hurt_sound.stop()
		_voice.stream = DEATH
		_voice.play()
		died.emit(self)
	else:
		_hurt_sound.play()
		if _inside(origin):
			last_known = origin
			_lost = 0.0
			if phase in [&"rest", &"search", &"return"]:
				phase = &"chase"
				remaining = 0.0
	_update_visual()


func advance(seconds: float, target: Vector2, sneaking: bool, low_frequency := false) -> void:
	if phase == &"dead":
		return
	_moving = false
	_low_frequency = low_frequency
	var left := seconds
	while left > 0.0000001:
		var step := minf(left, 1.0 if low_frequency else 0.05)
		if low_frequency and phase == &"chase" and _lost < 4.0:
			step = minf(step, 4.0 - _lost)
		if phase in [&"warning", &"pounce", &"recover", &"search"]:
			step = minf(step, remaining)
		_step(step, target, sneaking)
		_hurt_left = maxf(0.0, _hurt_left - step)
		_animation_time += step
		left -= step
	_update_visual()

	_low_frequency = false


func _step(dt: float, target: Vector2, sneaking: bool) -> void:
	match phase:
		&"warning":
			remaining = maxf(0.0, remaining - dt)
			if remaining <= 0.0000001:
				phase = &"pounce"
				remaining = 0.5
				_voice.stream = POUNCE
				_voice.play()
			return
		&"pounce":
			_pounce(dt, target)
			return
		&"recover":
			remaining = maxf(0.0, remaining - dt)
			if remaining <= 0.0000001:
				phase = &"chase"
			return
	var offset := target - position
	var distance := offset.length()
	var sight := 7.0 * METRE
	if (
		sneaking
		and _nav.grid.terrain_at(_nav.grid.world_to_cell(target)) == WorldGrid.Terrain.GRASS
	):
		sight *= 0.6
	var sees := (
		not _low_frequency
		and _inside(target)
		and _nav.grid.has_line_of_sight(position, target)
		and (
			distance <= 2.0 * METRE
			or (distance <= sight and facing.dot(offset.normalized()) >= cos(deg_to_rad(55.0)))
		)
	)
	_recognition = minf(0.4, _recognition + dt) if sees else 0.0
	var confirmed := sees and (distance <= 2.0 * METRE or _recognition >= 0.399999)
	if confirmed:
		last_known = target
		_lost = 0.0
		phase = &"chase"
		remaining = 0.0
	if phase == &"chase":
		if not sees:
			_lost = minf(4.0, _lost + dt)
			if _lost >= 3.999999:
				phase = &"search"
				remaining = 12.0
			else:
				_walk(last_known, dt)
		elif not attack_allowed:
			_walk(waiting_at, dt)
			if position != target:
				facing = position.direction_to(target)
		elif confirmed and distance <= 3.0 * METRE:
			_begin_warning(target)
		else:
			_walk(last_known, dt)
	elif phase == &"search":
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001:
			phase = &"return"
		else:
			_walk(last_known, dt)
	elif phase == &"return":
		if position.distance_to(home) <= 0.001:
			phase = &"rest"
		else:
			_walk(home, dt)


func _begin_warning(at: Vector2) -> void:
	phase = &"warning"
	remaining = 1.2
	_strike_at = at
	_pounce_direction = position.direction_to(at) if position != at else facing
	facing = _pounce_direction
	_voice.stream = WARNING
	_voice.play()
	warned.emit(self, "胸腔闪光 · 重击无法格挡，侧移避开！")


func _pounce(dt: float, target: Vector2) -> void:
	var start := position
	var travel := minf(POUNCE_SPEED * dt, position.distance_to(_strike_at))
	for sample: int in range(1, ceili(travel / 2.0) + 1):
		var at := start + _pounce_direction * minf(sample * 2.0, travel)
		if not _can_move(at) or not _nav.grid.has_line_of_sight(position, at):
			break
		position = at
		entity.position = position
		_moving = true
	remaining = maxf(0.0, remaining - dt)
	if remaining <= 0.0000001:
		phase = &"recover"
		remaining = 1.8
		_voice.stream = HEAVY
		_voice.play()
		if (
			_nav.grid.space_at(_nav.grid.world_to_cell(target)) == SPACE
			and position.distance_to(target) <= 1.6 * METRE
			and _nav.grid.has_line_of_sight(position, target)
		):
			heavy_strike.emit(self, target, 28.0)


func _inside(at: Vector2) -> bool:
	var cell := _nav.grid.world_to_cell(at)
	return TERRITORY.has_point(cell) and _nav.grid.space_at(cell) == SPACE


func _can_move(at: Vector2) -> bool:
	return _inside(at) and _nav.grid.is_walkable(_nav.grid.world_to_cell(at))


func _walk(destination: Vector2, dt: float) -> void:
	if not _can_move(destination) or position.distance_to(destination) < 0.001:
		return
	var end := _nav.grid.world_to_cell(destination)
	_path_age -= dt
	if _goal != end or _path_age <= 0.0:
		_goal = end
		_path_age = 0.8
		for y: int in range(TERRITORY.position.y, TERRITORY.end.y):
			for x: int in range(TERRITORY.position.x, TERRITORY.end.x):
				var cell := Vector2i(x, y)
				_room_paths.set_point_solid(cell, not _nav.grid.is_walkable(cell))
		_path = _room_paths.get_id_path(_nav.grid.world_to_cell(position), end)
		if not _path.is_empty():
			_path.pop_front()
	var distance_left := WALK_SPEED * dt
	while distance_left > 0.0000001:
		if _path.is_empty() and _nav.grid.world_to_cell(position) != end:
			return
		var at := destination if _path.is_empty() else _nav.grid.cell_to_world(_path.front())
		var next := position.move_toward(at, distance_left)
		if not _can_move(next) or not _nav.grid.has_line_of_sight(position, next):
			_path_age = 0.0
			return
		var travelled := position.distance_to(next)
		distance_left -= travelled
		if next != position:
			facing = position.direction_to(next)
			position = next
			entity.position = position
			_moving = true
		if not _path.is_empty() and position.distance_to(at) < 0.001:
			_path.pop_front()
		if (
			not _low_frequency
			or travelled <= 0.0000001
			or position.distance_to(destination) < 0.001
		):
			break


func to_snapshot() -> Dictionary:
	return {
		"id": String(entity.instance_id),
		"health": health,
		"phase": String(phase),
		"remaining": remaining,
		"facing": SnapshotCodec.encode_position(facing),
		"last_known": SnapshotCodec.encode_position(last_known),
		"recognition": _recognition,
		"lost": _lost,
		"strike": SnapshotCodec.encode_position(_strike_at),
		"pounce_direction": SnapshotCodec.encode_position(_pounce_direction)
	}


# gdlint: disable=max-returns
func restore(data: Dictionary) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_warden")
	if (
		data.size() != 10
		or data.get("id") != String(entity.instance_id)
		or (
			data.get("phase")
			not in ["rest", "chase", "search", "return", "warning", "pounce", "recover", "dead"]
		)
	):
		return invalid
	for field: String in ["health", "remaining", "recognition", "lost"]:
		if not SurvivalState.finite_nonnegative(data.get(field)):
			return invalid
	var dir := SnapshotCodec.decode_position(data.get("facing"))
	var known := SnapshotCodec.decode_position(data.get("last_known"))
	var strike := SnapshotCodec.decode_position(data.get("strike"))
	var rush := SnapshotCodec.decode_position(data.get("pounce_direction"))
	var cap: float = {"warning": 1.2, "pounce": 0.5, "recover": 1.8, "search": 12.0}.get(
		data.phase, 0.0
	)
	if (
		not dir.ok
		or not known.ok
		or not strike.ok
		or not rush.ok
		or not is_equal_approx(dir.position.length_squared(), 1.0)
		or not is_equal_approx(rush.position.length_squared(), 1.0)
		or data.health > definition.max_health
		or data.remaining > cap
		or data.recognition > 0.4
		or data.lost > 4.0
		or (data.phase == "dead") != (data.health == 0.0)
		or (data.phase == "dead") != (entity.kind == &"container")
		or (data.phase != "dead" and entity.kind != &"warden")
		or not _can_move(entity.position)
		or not _inside(known.position)
		or not _inside(strike.position)
	):
		return invalid
	if (
		data.phase in ["warning", "pounce"]
		and (
			entity.position.distance_to(strike.position) > 3.000001 * METRE
			or (
				not entity.position.is_equal_approx(strike.position)
				and entity.position.direction_to(strike.position).dot(rush.position) < 0.9999
			)
		)
	):
		return invalid
	health = data.health
	phase = StringName(data.phase)
	remaining = data.remaining
	facing = dir.position
	last_known = known.position
	_recognition = data.recognition
	_lost = data.lost
	_strike_at = strike.position
	_pounce_direction = rush.position
	position = entity.position
	_path.clear()
	_path_age = 0.0
	_voice.stop()
	if phase in [&"warning", &"pounce"] and remaining > 0.0:
		_voice.stream = WARNING if phase == &"warning" else POUNCE
		_voice.play((1.2 if phase == &"warning" else 0.5) - remaining)
	_update_visual()
	return OperationResult.success()


# gdlint: enable=max-returns


func show_remains() -> void:
	_remains = true
	entity.display_name = "巢卫残骸"
	_update_visual()


func _update_visual() -> void:
	var row := 1 if _moving else 0
	var column := int(_animation_time * (6.0 if _moving else 2.0)) % 6
	if phase == &"dead":
		row = 8 if _remains else 7
		column = 0
	elif phase == &"warning":
		row = 3
		column = mini(5, int((1.2 - remaining) / 1.2 * 6.0))
	elif phase == &"pounce":
		row = 4
		column = mini(5, int((0.5 - remaining) / 0.5 * 6.0))
	elif phase == &"recover":
		row = 5
		column = mini(5, int((1.8 - remaining) / 1.8 * 6.0))
	elif _hurt_left > 0.0:
		row = 6
		column = mini(5, int((0.18 - _hurt_left) / 0.18 * 6.0))
	elif _recognition > 0.0 and phase == &"rest":
		row = 2
	var direction := (
		(1 if facing.x < 0.0 else 2)
		if absf(facing.x) > absf(facing.y)
		else (3 if facing.y < 0.0 else 0)
	)
	_sprite.frame_coords = Vector2i(column, row * 4 + direction)
	_caption.text = "胸光 · 侧移" if phase == &"warning" else ("巢卫" if phase == &"chase" else "")
	queue_redraw()


func _draw() -> void:
	if phase == &"warning":
		draw_arc(_strike_at - position, 1.6 * METRE, 0.0, TAU, 24, Color("d2aa69"), 1.0)
		draw_line(Vector2.ZERO, _pounce_direction * 25.6, Color("d2aa69"), 1.0)


func _exit_tree() -> void:
	for sound: AudioStreamPlayer2D in [_voice, _hurt_sound]:
		sound.stop()
		sound.stream = null

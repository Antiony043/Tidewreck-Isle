class_name EchoCaller
extends Node2D

signal called(actor: EchoCaller, origin: Vector2, radius_m: float)
signal melee_strike(actor: EchoCaller, target_at: Vector2, damage: float)
signal structure_strike(actor: EchoCaller, facility_id: StringName, damage: float)
signal died(actor: EchoCaller)
signal warned(actor: EchoCaller, text: String)

const METRE := WorldGrid.CELL_SIZE
const SPEED := 1.8 * METRE
const TERRITORY := 32.0 * METRE
const TEXTURE := preload("res://assets/sprites/unknown/echo_caller.svg")
const CALL_WARNING := preload("res://assets/audio/caller/warning.wav")
const CALL := preload("res://assets/audio/caller/call.wav")
const MELEE := preload("res://assets/audio/caller/melee.wav")
var entity: WorldEntityState
var definition: EnemyDefinition
var health := 60.0
var phase: StringName = &"rest"
var facing := Vector2.DOWN
var home: Vector2
var last_known: Vector2
var remaining := 0.0
var call_cooldown := 0.0
var attack_allowed := true
var waiting_at: Vector2
var trees: Array[WorldEntityState] = []
var obstacles: Dictionary[StringName, Array] = {}
var _recognition := 0.0
var _lost := 0.0
var _strike_at: Vector2
var _strike_structure: StringName = &""
var _low_frequency := false
var _nav: NavigationService
var _path: Array[Vector2i] = []
var _goal := Vector2i.MAX
var _path_age := 0.0
var _animation_time := 0.0
var _hurt_left := 0.0
var _moving := false
var _remains := false
var _sprite := Sprite2D.new()
var _voice := AudioStreamPlayer2D.new()
var _caption := Label.new()


func setup(
	source: WorldEntityState, species: EnemyDefinition, nav: NavigationService, origin: Vector2
) -> void:
	entity = source
	definition = species
	health = species.max_health
	position = source.position
	home = origin
	last_known = origin
	waiting_at = position
	_strike_at = position
	_nav = nav
	z_index = 2
	z_as_relative = false
	var warning_ink := CanvasItemMaterial.new()
	warning_ink.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = warning_ink
	_sprite.name = "Visual"
	_sprite.texture = TEXTURE
	_sprite.hframes = 6
	_sprite.vframes = 40
	_sprite.position.y = -12
	add_child(_sprite)
	_voice.name = "Voice"
	_voice.bus = &"Effects"
	_voice.max_distance = 24.0 * METRE
	_voice.volume_db = -8.0
	add_child(_voice)
	_caption.position = Vector2(-64, -45)
	_caption.size = Vector2(128, 18)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_constant_override("outline_size", 3)
	_caption.add_theme_color_override("font_outline_color", Color("203538"))
	_caption.material = warning_ink
	add_child(_caption)
	_update_visual()


func hear_noise(at: Vector2, radius_m: float) -> void:
	if (
		phase in [&"rest", &"search", &"return"]
		and _same_space(at)
		and position.distance_to(at) <= radius_m * METRE
		and home.distance_to(at) <= TERRITORY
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
		_strike_structure = &""
		entity.kind = &"container"
		entity.display_name = "鸣囊者遗体"
		_voice.stop()
		died.emit(self)
	elif _same_space(origin) and home.distance_to(origin) <= TERRITORY:
		last_known = origin
		_lost = 0.0
		if phase in [&"rest", &"search", &"return"]:
			phase = &"chase"
			remaining = 0.0
	_update_visual()


func advance(
	seconds: float, target: Vector2, night: bool, sneaking: bool, low_frequency := false
) -> void:
	if phase == &"dead":
		return
	_moving = false
	_low_frequency = low_frequency
	var left := seconds
	while left > 0.0000001:
		var step := minf(left, 1.0 if low_frequency else 0.05)
		if low_frequency and phase == &"chase" and _lost < 4.0:
			step = minf(step, 4.0 - _lost)
		if phase in [&"call_warning", &"melee_warning", &"recover", &"search"]:
			step = minf(step, remaining)
		if call_cooldown > 0.0000001:
			step = minf(step, call_cooldown)
		_step(step, target, night, sneaking)
		_hurt_left = maxf(0.0, _hurt_left - step)
		_animation_time += step
		left -= step
	entity.position = position
	_update_visual()

	_low_frequency = false


func _step(dt: float, target: Vector2, night: bool, sneaking: bool) -> void:
	call_cooldown = maxf(0.0, call_cooldown - dt)
	match phase:
		&"call_warning":
			remaining = maxf(0.0, remaining - dt)
			if remaining <= 0.0000001:
				phase = &"chase"
				call_cooldown = 8.0
				_voice.stream = CALL
				_voice.play()
				called.emit(self, position, 24.0)
			return
		&"melee_warning":
			remaining = maxf(0.0, remaining - dt)
			if remaining <= 0.0000001:
				_finish_melee(target)
			return
		&"recover":
			remaining = maxf(0.0, remaining - dt)
			if remaining <= 0.0000001:
				phase = &"chase"
			return
	var in_cave := _nav.grid.space_at(_nav.grid.world_to_cell(position)) != &"surface"
	var sight := (7.0 if night or in_cave else 14.0) * METRE
	if (
		sneaking
		and _nav.grid.terrain_at(_nav.grid.world_to_cell(target)) == WorldGrid.Terrain.GRASS
	):
		sight *= 0.6
	var offset := target - position
	var distance := offset.length()
	var sees := (
		not _low_frequency
		and _same_space(target)
		and home.distance_to(target) <= TERRITORY
		and _nav.grid.has_line_of_sight(position, target)
		and (
			distance <= 2.0 * METRE
			or (distance <= sight and facing.dot(offset.normalized()) >= cos(deg_to_rad(55.0)))
		)
	)
	_recognition = minf(0.4, _recognition + dt) if sees else 0.0
	if sees and (distance <= 2.0 * METRE or _recognition >= 0.399999):
		phase = &"chase"
		remaining = 0.0
		last_known = target
		_lost = 0.0
	if phase == &"chase":
		if home.distance_to(position) > TERRITORY:
			phase = &"return"
		elif not sees:
			_lost = minf(4.0, _lost + dt)
			if _lost >= 3.999999:
				phase = &"search"
				remaining = 12.0
			else:
				_chase_walk(last_known, dt)
		elif distance <= 20.0:
			if attack_allowed:
				_begin_melee(target)
			else:
				_wait(target, dt)
		elif call_cooldown <= 0.0000001 and (_recognition >= 0.399999 or distance <= 2.0 * METRE):
			phase = &"call_warning"
			remaining = 1.5
			_voice.stream = CALL_WARNING
			_voice.play()
			warned.emit(self, "鸣囊鼓胀 · 即将鸣叫")
		elif not attack_allowed:
			_wait(target, dt)
		else:
			_chase_walk(last_known, dt)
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


func _wait(target: Vector2, dt: float) -> void:
	_walk(waiting_at, dt)
	if position != target:
		facing = position.direction_to(target)


func _begin_melee(at: Vector2, facility: StringName = &"") -> void:
	phase = &"melee_warning"
	remaining = 0.8
	_strike_at = at
	_strike_structure = facility
	if position != at:
		facing = position.direction_to(at)
	_voice.stream = MELEE
	_voice.play()
	warned.emit(self, "挥击！")


func _finish_melee(target: Vector2) -> void:
	phase = &"recover"
	remaining = 2.4
	var facility := _strike_structure
	_strike_structure = &""
	if facility != &"":
		if (
			obstacles.has(facility)
			and position.distance_to(_strike_at) <= 24.0
			and _nav.grid.has_line_of_sight(position, _strike_at)
		):
			structure_strike.emit(self, facility, 8.0)
	elif (
		_same_space(target)
		and target.distance_to(_strike_at) <= 11.0
		and position.distance_to(target) <= 24.0
		and _nav.grid.has_line_of_sight(position, target)
	):
		melee_strike.emit(self, _strike_at, 8.0)


func _chase_walk(goal: Vector2, dt: float) -> void:
	if not _walk(goal, dt) and attack_allowed:
		_try_structure(goal)


func _walk(destination: Vector2, dt: float) -> bool:
	if not _same_space(destination) or home.distance_to(destination) > TERRITORY:
		return false
	if position.distance_to(destination) < 0.001:
		return true
	var end := _nav.grid.world_to_cell(destination)
	_path_age -= dt
	if _goal != end or _path_age <= 0.0:
		_goal = end
		_path_age = 0.8
		_path = _nav.get_path(_nav.grid.world_to_cell(position), end)
		if not _path.is_empty():
			_path.pop_front()
	var distance_left := SPEED * dt
	while distance_left > 0.0000001:
		if _path.is_empty() and _nav.grid.world_to_cell(position) != end:
			return false
		var at := destination if _path.is_empty() else _nav.grid.cell_to_world(_path.front())
		var next := position.move_toward(
			at, minf(distance_left, 8.0) if _low_frequency else distance_left
		)
		next = _nav.avoid_trunks(position, next, at, trees)
		if not _nav.grid.has_line_of_sight(position, next) or home.distance_to(next) > TERRITORY:
			_path_age = 0.0
			return false
		var travelled := position.distance_to(next)
		distance_left -= travelled
		if next != position:
			facing = position.direction_to(next)
			position = next
			_moving = true
		if not _path.is_empty() and position.distance_to(at) < 0.001:
			_path.pop_front()
		if (
			not _low_frequency
			or travelled <= 0.0000001
			or position.distance_to(destination) < 0.001
		):
			break
	return true


func _try_structure(goal: Vector2) -> void:
	if not (
		_nav.get_path(_nav.grid.world_to_cell(position), _nav.grid.world_to_cell(goal)).is_empty()
	):
		_path_age = 0.0
		return
	var direction := position.direction_to(goal)
	for distance: int in range(2, mini(40, ceili(position.distance_to(goal))) + 1, 2):
		var at := position + direction * distance
		if _nav.grid.is_walkable(_nav.grid.world_to_cell(at)):
			continue
		for id: StringName in obstacles:
			for area: Rect2 in obstacles[id]:
				if not area.has_point(at):
					continue
				var contact := position.clamp(area.position, area.end)
				contact += contact.direction_to(position) * 0.1
				if (
					position.distance_to(contact) <= 24.0
					and _nav.grid.has_line_of_sight(position, contact)
				):
					_begin_melee(contact, id)
				return
		return


func _same_space(at: Vector2) -> bool:
	return (
		_nav.grid.space_at(_nav.grid.world_to_cell(at))
		== _nav.grid.space_at(_nav.grid.world_to_cell(home))
	)


func to_snapshot() -> Dictionary:
	return {
		"id": String(entity.instance_id),
		"health": health,
		"phase": String(phase),
		"remaining": remaining,
		"call_cooldown": call_cooldown,
		"recognition": _recognition,
		"lost": _lost,
		"facing": SnapshotCodec.encode_position(facing),
		"last_known": SnapshotCodec.encode_position(last_known),
		"strike": SnapshotCodec.encode_position(_strike_at),
		"strike_structure": String(_strike_structure)
	}


func restore(data: Dictionary) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_caller")
	if (
		data.get("id") != String(entity.instance_id)
		or (
			data.get("phase")
			not in [
				"rest",
				"chase",
				"search",
				"return",
				"call_warning",
				"melee_warning",
				"recover",
				"dead"
			]
		)
		or not data.get("strike_structure") is String
	):
		return invalid
	for field: String in ["health", "remaining", "call_cooldown", "recognition", "lost"]:
		if not SurvivalState.finite_nonnegative(data.get(field)):
			return invalid
	var dir := SnapshotCodec.decode_position(data.get("facing"))
	var known := SnapshotCodec.decode_position(data.get("last_known"))
	var strike := SnapshotCodec.decode_position(data.get("strike"))
	var cap: float = (
		{"call_warning": 1.5, "melee_warning": 0.8, "recover": 2.4, "search": 12.0}
		. get(data.phase, 0.0)
	)
	if (
		not dir.ok
		or not known.ok
		or not strike.ok
		or not is_equal_approx(dir.position.length_squared(), 1.0)
		or data.health > definition.max_health
		or data.remaining > cap
		or data.call_cooldown > 8.0
		or data.recognition > 0.4
		or data.lost > 4.0
		or (data.phase == "call_warning" and data.call_cooldown > 0.0)
		or (data.phase == "dead") != (data.health == 0.0)
		or (data.phase == "dead") != (entity.kind == &"container")
		or (data.phase != "dead" and entity.kind != &"caller")
		or not _nav.grid.is_walkable(_nav.grid.world_to_cell(entity.position))
		or home.distance_to(entity.position) > TERRITORY
		or home.distance_to(known.position) > TERRITORY
		# A nearby structure contact can project outside the ring and survive recovery.
		or home.distance_to(strike.position) > TERRITORY + 24.0
		or (
			data.strike_structure != ""
			and (data.phase != "melee_warning" or not ItemStack.valid_id(data.strike_structure))
		)
	):
		return invalid
	for at: Vector2 in [entity.position, known.position, strike.position]:
		if not _nav.grid.contains(_nav.grid.world_to_cell(at)) or not _same_space(at):
			return invalid
	health = data.health
	phase = StringName(data.phase)
	remaining = data.remaining
	call_cooldown = data.call_cooldown
	_recognition = data.recognition
	_lost = data.lost
	facing = dir.position
	last_known = known.position
	_strike_at = strike.position
	_strike_structure = StringName(data.strike_structure)
	position = entity.position
	_path.clear()
	_path_age = 0.0
	_voice.stop()
	if phase in [&"call_warning", &"melee_warning"] and remaining > 0.0:
		_voice.stream = CALL_WARNING if phase == &"call_warning" else MELEE
		_voice.play((1.5 if phase == &"call_warning" else 0.8) - remaining)
	_update_visual()
	return OperationResult.success()


func show_remains() -> void:
	_remains = true
	entity.display_name = "鸣囊者残骸"
	_update_visual()


func _update_visual() -> void:
	var row := 1 if _moving else 0
	var column := int(_animation_time * (7.0 if _moving else 2.0)) % 6
	if phase == &"dead":
		row = 9 if _remains else 8
		column = 0
	elif _hurt_left > 0.0:
		row = 7
		column = mini(5, int((0.18 - _hurt_left) / 0.18 * 6.0))
	elif phase == &"call_warning":
		row = 3
		column = mini(5, int((1.5 - remaining) / 1.5 * 6.0))
	elif phase == &"melee_warning":
		row = 5
		column = mini(5, int((0.8 - remaining) / 0.8 * 6.0))
	elif phase == &"recover":
		row = 6
		column = mini(5, int((2.4 - remaining) / 2.4 * 6.0))
	elif call_cooldown >= 7.7:
		row = 4
		column = mini(5, int((8.0 - call_cooldown) / 0.3 * 6.0))
	elif _recognition > 0.0 and phase == &"rest":
		row = 2
	var direction := (
		(1 if facing.x < 0.0 else 2)
		if absf(facing.x) > absf(facing.y)
		else (3 if facing.y < 0.0 else 0)
	)
	_sprite.frame_coords = Vector2i(column, row * 4 + direction)
	_caption.text = (
		"蓄鸣"
		if phase == &"call_warning"
		else ("挥击" if phase == &"melee_warning" else ("搜索" if phase == &"search" else ""))
	)
	queue_redraw()


func _draw() -> void:
	if phase == &"call_warning":
		draw_arc(
			Vector2.ZERO, 9.0 + 5.0 * (1.0 - remaining / 1.5), 0.0, TAU, 20, Color("d3bd7b"), 1.0
		)
	elif phase == &"melee_warning":
		draw_arc(_strike_at - position, 11.0, 0.0, TAU, 16, Color("d3bd7b"), 1.0)


func _exit_tree() -> void:
	_voice.stop()
	_voice.stream = null

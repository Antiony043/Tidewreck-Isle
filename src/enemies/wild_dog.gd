class_name WildDog
extends Node2D

signal bite(actor: WildDog, target_at: Vector2, damage: float)
signal structure_strike(actor: WildDog, facility_id: StringName, damage: float)
signal died(actor: WildDog)
signal warned(actor: WildDog, text: String)

const METRE := WorldGrid.CELL_SIZE
const SPEED := 2.8 * METRE
const TERRITORY := 32.0 * METRE
const TEXTURE := preload("res://assets/sprites/animals/wild_dog.svg")
const GROWL := preload("res://assets/audio/dog_growl.wav")
var entity: WorldEntityState
var definition: EnemyDefinition
var health := 45.0
var phase: StringName = &"rest"
var facing := Vector2.DOWN
var home: Vector2
var pack_id: StringName
var last_known: Vector2
var remaining := 0.0
var attack_allowed := true
var waiting_at: Vector2
var camp_order: Dictionary = {}
var obstacles: Dictionary[StringName, Array] = {}
var _camp_active := false
var _camp_permit: Callable
var _recognition := 0.0
var _lost := 0.0
var _strike_at: Vector2
var _strike_structure: StringName = &""
var _pounce_direction := Vector2.DOWN
var _low_frequency := false
var _nav: NavigationService
var _trees: Array[WorldEntityState] = []
var _path: Array[Vector2i] = []
var _goal := Vector2i.MAX
var _path_age := 0.0
var _moving := false
var _animation_time := 0.0
var _hurt_left := 0.0
var _remains := false
var _sprite := Sprite2D.new()
var _sound := AudioStreamPlayer2D.new()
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
	waiting_at = position
	_strike_at = position
	_nav = nav
	_bind_trees(world)
	z_index = 2
	z_as_relative = false
	_sprite.name = "Visual"
	_sprite.texture = TEXTURE
	_sprite.hframes = 6
	_sprite.vframes = 36
	_sprite.position.y = -9
	add_child(_sprite)
	_sound.name = "Growl"
	_sound.stream = GROWL
	_sound.bus = &"Effects"
	_sound.max_distance = 24.0 * METRE
	_sound.attenuation = 1.1
	add_child(_sound)
	_caption.position = Vector2(-72, -38)
	_caption.size = Vector2(144, 18)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_constant_override("outline_size", 3)
	_caption.add_theme_color_override("font_outline_color", Color("202827"))
	add_child(_caption)
	_update_visual()


func _bind_trees(world: WorldState) -> void:
	_trees.clear()
	for tree: WorldEntityState in world.entities.get_all():
		if tree.kind == &"tree":
			_trees.append(tree)


func begin_camp_order(goal: Vector2, facility_id: StringName) -> OperationResult:
	if not camp_order.is_empty():
		return OperationResult.failure(&"camp_order_busy")
	var order := {
		"phase": "approach",
		"goal": SnapshotCodec.encode_position(goal),
		"facility_id": String(facility_id)
	}
	if not _valid_camp_order(order, String(phase), health):
		return OperationResult.failure(&"invalid_camp_order")
	camp_order = order
	_camp_active = false
	_camp_permit = Callable()
	_path_age = 0.0
	return OperationResult.success([entity.instance_id])


func set_camp_authority(present: bool, can_damage: Callable) -> void:
	_camp_active = present
	_camp_permit = can_damage


func withdraw_camp_order() -> void:
	if camp_order.is_empty() or _camp_returning():
		return
	camp_order.phase = "return"
	_camp_active = false
	_camp_permit = Callable()
	_strike_structure = &""
	if phase not in [&"recover", &"retreat"]:
		phase = &"return"
		remaining = 0.0
	_sound.stop()
	_path_age = 0.0


func _camp_returning() -> bool:
	return not camp_order.is_empty() and camp_order.phase == "return"


func _camp_return(dt: float) -> void:
	if phase == &"recover":
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001:
			phase = &"return"
	_walk(home, dt)
	if position.distance_to(home) <= 0.001:
		camp_order.clear()
		_camp_active = false
		_camp_permit = Callable()
		last_known = home
		_recognition = 0.0
		_lost = 0.0
		if phase not in [&"recover", &"retreat"]:
			phase = &"rest"


func _camp_step(dt: float) -> void:
	if phase == &"chase":
		_lost = minf(4.0, _lost + dt)
		if _lost >= 3.999999:
			phase = &"search"
			remaining = 12.0
	elif phase == &"search":
		remaining = maxf(0.0, remaining - dt)
		if remaining <= 0.0000001:
			phase = &"return"
	if not _camp_active:
		return
	var goal := Vector2(camp_order.goal[0], camp_order.goal[1])
	var facility_id := StringName(camp_order.facility_id)
	if facility_id == &"" or not obstacles.has(facility_id):
		_walk(goal, dt)
		return
	var contact := Vector2.INF
	var nearest := INF
	for area: Rect2 in obstacles[facility_id]:
		var at := position.clamp(area.position, area.end)
		at += at.direction_to(position) * 0.1
		var distance := position.distance_to(at)
		if (
			distance < nearest
			and _nav.grid.is_walkable(_nav.grid.world_to_cell(at))
			and not (
				_nav
				. get_path(_nav.grid.world_to_cell(position), _nav.grid.world_to_cell(at))
				. is_empty()
			)
		):
			contact = at
			nearest = distance
	if contact == Vector2.INF:
		return
	if nearest <= 24.0 and _nav.grid.has_line_of_sight(position, contact):
		_begin_warning(contact, facility_id)
	else:
		_walk(contact, dt)


func _camp_hit_allowed() -> bool:
	return (
		camp_order.is_empty()
		or (
			not _camp_returning()
			and _camp_active
			and _camp_permit.is_valid()
			and _camp_permit.call()
		)
	)


func _valid_camp_order(order: Variant, actor_phase: String, actor_health: float) -> bool:
	if not order is Dictionary:
		return false
	if order.is_empty():
		return true
	if (
		order.size() != 3
		or order.get("phase") not in ["approach", "return"]
		or not order.get("facility_id") is String
		or (order.facility_id != "" and not ItemStack.valid_id(order.facility_id))
		or actor_health <= 0.0
		or (order.phase == "approach" and (actor_health < 9.0 or actor_phase == "retreat"))
		or (order.phase == "return" and actor_phase not in ["return", "recover", "retreat"])
	):
		return false
	var goal := SnapshotCodec.decode_position(order.get("goal"))
	return (
		goal.ok
		and _nav.grid.contains(_nav.grid.world_to_cell(goal.position))
		and _same_space(goal.position)
		and home.distance_to(goal.position) <= TERRITORY
	)


func hear_noise(at: Vector2, radius_m: float) -> void:
	if (
		phase in [&"rest", &"return", &"search"]
		and not _camp_returning()
		and _same_space(at)
		and position.distance_to(at) <= radius_m * METRE
		and home.distance_to(at) <= TERRITORY
	):
		last_known = at
		phase = &"search"
		remaining = 12.0


func notice_scent(at: Vector2) -> void:
	if (
		health >= 9.0
		and not _camp_returning()
		and phase in [&"rest", &"return", &"search"]
		and _same_space(at)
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
	if health <= 0.0:
		phase = &"dead"
		camp_order.clear()
		_camp_active = false
		_camp_permit = Callable()
		remaining = 0.0
		_strike_structure = &""
		entity.kind = &"carcass"
		entity.display_name = "野犬尸体"
		_sound.stop()
		died.emit(self)
	elif health < 9.0:
		phase = &"retreat"
		remaining = 0.0
		_strike_structure = &""
		_sound.stop()
		withdraw_camp_order()
	elif not _camp_returning() and _same_space(origin) and home.distance_to(origin) <= TERRITORY:
		last_known = origin
		_lost = 0.0
		if phase in [&"rest", &"return", &"search"]:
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
		if phase in [&"warning", &"pounce", &"recover", &"search"]:
			step = minf(step, remaining)
		_step(step, target, night, sneaking)
		_hurt_left = maxf(0.0, _hurt_left - step)
		_animation_time += step
		left -= step
	entity.position = position
	_update_visual()

	_low_frequency = false


func _step(dt: float, target: Vector2, night: bool, sneaking: bool) -> void:
	if _camp_returning():
		_camp_return(dt)
		return
	match phase:
		&"retreat":
			_walk(home, dt)
			return
		&"warning":
			remaining = maxf(0.0, remaining - dt)
			if remaining <= 0.0000001:
				phase = &"pounce"
				remaining = 0.2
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
	var sight := (7.0 if night else 14.0) * METRE
	if (
		sneaking
		and _nav.grid.terrain_at(_nav.grid.world_to_cell(target)) == WorldGrid.Terrain.GRASS
	):
		sight *= 0.6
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
		last_known = target
		_lost = 0.0
		phase = &"chase"
		remaining = 0.0
	if not sees and not camp_order.is_empty():
		_camp_step(dt)
		return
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
		elif not attack_allowed:
			_walk(waiting_at, dt)
			if position != target:
				facing = position.direction_to(target)
		elif distance <= 22.0:
			_begin_warning(target)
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


func _begin_warning(at: Vector2, structure: StringName = &"") -> void:
	phase = &"warning"
	remaining = 0.6
	_strike_at = at
	_strike_structure = structure
	_pounce_direction = position.direction_to(at) if position != at else facing
	facing = _pounce_direction
	_sound.play()
	warned.emit(self, "低吼 · 即将扑咬")


func _pounce(dt: float, target: Vector2) -> void:
	var travel := minf(SPEED * dt, position.distance_to(_strike_at))
	if _strike_structure != &"" and not camp_order.is_empty() and not _camp_active:
		travel = 0.0
	var start := position
	for sample: int in range(1, maxi(1, ceili(travel / 2.0)) + 1):
		var at := start + _pounce_direction * minf(sample * 2.0, travel)
		if (
			not _nav.grid.has_line_of_sight(position, at)
			or _nav.trunk_at(at, _trees)
			or home.distance_to(at) > TERRITORY
		):
			_recover()
			return
		position = at
		_moving = true
	remaining = maxf(0.0, remaining - dt)
	if remaining > 0.0000001:
		return
	if _strike_structure != &"":
		if (
			obstacles.has(_strike_structure)
			and _camp_hit_allowed()
			and position.distance_to(_strike_at) <= 24.0
			and _nav.grid.has_line_of_sight(position, _strike_at)
		):
			structure_strike.emit(self, _strike_structure, 10.0)
	elif (
		_same_space(target)
		and target.distance_to(_strike_at) <= 11.0
		and position.distance_to(target) <= 24.0
		and _nav.grid.has_line_of_sight(position, target)
	):
		bite.emit(self, _strike_at, 10.0)
	_recover()


func _recover() -> void:
	phase = &"recover"
	remaining = 2.0
	_strike_structure = &""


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
		next = _nav.avoid_trunks(position, next, at, _trees)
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
					_begin_warning(contact, id)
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
		"recognition": _recognition,
		"lost": _lost,
		"facing": SnapshotCodec.encode_position(facing),
		"last_known": SnapshotCodec.encode_position(last_known),
		"strike": SnapshotCodec.encode_position(_strike_at),
		"pounce_direction": SnapshotCodec.encode_position(_pounce_direction),
		"strike_structure": String(_strike_structure),
		"camp_order": camp_order.duplicate(true)
	}


func restore(data: Dictionary, world: WorldState) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_dog")
	if (
		data.get("id") != String(entity.instance_id)
		or (
			data.get("phase")
			not in [
				"rest",
				"search",
				"return",
				"chase",
				"warning",
				"pounce",
				"recover",
				"retreat",
				"dead"
			]
		)
		or not data.get("strike_structure") is String
		or (data.strike_structure != "" and not ItemStack.valid_id(data.strike_structure))
	):
		return invalid
	for field: String in ["health", "remaining", "recognition", "lost"]:
		if not SurvivalState.finite_nonnegative(data.get(field)):
			return invalid
	var dir := SnapshotCodec.decode_position(data.get("facing"))
	var known := SnapshotCodec.decode_position(data.get("last_known"))
	var strike := SnapshotCodec.decode_position(data.get("strike"))
	var rush := SnapshotCodec.decode_position(data.get("pounce_direction"))
	var restored_entity := world.entities.get_entity(entity.instance_id)
	var cap: float = {"warning": 0.6, "pounce": 0.2, "recover": 2.0, "search": 12.0}.get(
		data.phase, 0.0
	)
	if (
		not _valid_camp_order(data.get("camp_order"), String(data.phase), data.health)
		or (
			not data.camp_order.is_empty()
			and data.camp_order.phase == "return"
			and data.strike_structure != ""
		)
		or not dir.ok
		or not known.ok
		or not strike.ok
		or not rush.ok
		or restored_entity == null
		or not is_equal_approx(dir.position.length_squared(), 1.0)
		or not is_equal_approx(rush.position.length_squared(), 1.0)
		or data.health > definition.max_health
		or data.remaining > cap
		or data.recognition > 0.4
		or data.lost > 4.0
		or (data.phase == "dead") != (data.health == 0.0)
		or (data.phase == "retreat") != (data.health > 0.0 and data.health < 9.0)
	):
		return invalid
	if (
		(data.phase == "dead") != (restored_entity.kind in [&"carcass", &"animal_remains"])
		or not _nav.grid.is_walkable(_nav.grid.world_to_cell(restored_entity.position))
		or (
			data.phase in ["warning", "pounce"]
			and not restored_entity.position.is_equal_approx(strike.position)
			and restored_entity.position.direction_to(strike.position).dot(rush.position) < 0.9999
		)
	):
		return invalid
	for at: Vector2 in [restored_entity.position, known.position, strike.position]:
		if not _nav.grid.contains(_nav.grid.world_to_cell(at)) or not _same_space(at):
			return invalid
	entity = restored_entity
	health = data.health
	camp_order = data.camp_order.duplicate(true)
	_camp_active = false
	_camp_permit = Callable()
	phase = StringName(data.phase)
	remaining = data.remaining
	_recognition = data.recognition
	_lost = data.lost
	facing = dir.position
	last_known = known.position
	_strike_at = strike.position
	_pounce_direction = rush.position
	_strike_structure = StringName(data.strike_structure)
	position = entity.position
	_path.clear()
	_path_age = 0.0
	_bind_trees(world)
	_remains = entity.kind == &"animal_remains"
	if phase == &"warning" and remaining > 0.0:
		_sound.play(0.6 - remaining)
	_update_visual()
	return OperationResult.success()


func show_remains() -> void:
	_remains = true
	_update_visual()


func _update_visual() -> void:
	var row := 1 if _moving else 0
	var column := int(_animation_time * (9.0 if _moving else 2.0)) % 6
	if phase == &"dead":
		row = 8 if _remains else 7
		column = 0
	elif _hurt_left > 0.0:
		row = 6
		column = mini(5, int((0.18 - _hurt_left) / 0.18 * 6.0))
	elif phase == &"warning":
		row = 3
		column = mini(5, int((0.6 - remaining) / 0.6 * 6.0))
	elif phase == &"pounce":
		row = 4
		column = mini(5, int((0.2 - remaining) / 0.2 * 6.0))
	elif phase == &"recover":
		row = 5
		column = mini(5, int((2.0 - remaining) / 2.0 * 6.0))
	elif _recognition > 0.0 and phase == &"rest":
		row = 2
	var direction := (
		(1 if facing.x < 0.0 else 2)
		if absf(facing.x) > absf(facing.y)
		else (3 if facing.y < 0.0 else 0)
	)
	_sprite.frame_coords = Vector2i(column, row * 4 + direction)
	_caption.text = (
		"低吼"
		if phase == &"warning"
		else (
			"扑咬"
			if phase == &"pounce"
			else ("撤退" if phase == &"retreat" else ("搜索" if phase == &"search" else ""))
		)
	)
	queue_redraw()


func _draw() -> void:
	if phase in [&"warning", &"pounce"]:
		var at := _strike_at - position
		draw_arc(at, 11.0, 0.0, TAU, 16, Color("e7b275"), 1.0)
		draw_line(Vector2.ZERO, at, Color("e7b275"), 1.0)

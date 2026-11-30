class_name BowCombat
extends Node2D

const RANGE := 16.0 * WorldGrid.CELL_SIZE
const SPEED := 18.0 * WorldGrid.CELL_SIZE
var shots: Array[Dictionary] = []
var drops: Dictionary[StringName, WorldEntityState] = {}
var draw_id: StringName = &""
var charge := 0.0
var drawing := false
var _combat: IslandCombat


class Contact:
	extends RefCounted
	var distance := INF
	var hit: Callable


func setup(combat: IslandCombat) -> void:
	_combat = combat
	combat._injuries.damaged.connect(func(_amount: float) -> void: cancel_input())


func press(id: StringName, target: Vector2) -> OperationResult:
	if _combat._inventory.bow_is_blocked():
		return OperationResult.failure(&"offhand_occupied")
	var item := _combat._inventory.get_item(&"pack", id)
	if item == null or item.definition_id != &"bow" or item.durability < 1:
		return OperationResult.failure(&"tool_unusable")
	if _combat._inventory.available_quantity(&"pack", id) != 1:
		return OperationResult.failure(&"tool_reserved")
	if draw_id != id:
		charge = 0.0
	draw_id = id
	drawing = true
	_combat.aim = _combat._player.position.direction_to(target)
	queue_redraw()
	return OperationResult.success()


func release(target: Vector2) -> OperationResult:
	if not drawing:
		return OperationResult.failure(&"not_ready")
	var duration := charge
	var id := draw_id
	cancel_input(false)
	if duration < 0.25:
		return OperationResult.failure(&"short_draw")
	if _combat._injuries.state.stamina < 8.0:
		return OperationResult.failure(&"no_stamina")
	var result := _combat._inventory.shoot_bow(id)
	if not result.ok:
		return result
	_combat._injuries.state.stamina -= 8.0
	_combat._injuries.state.stamina_idle_seconds = 0.0
	var direction := _combat._player.position.direction_to(target)
	if direction == Vector2.ZERO:
		direction = Vector2.RIGHT
	var token := Crypto.new().generate_random_bytes(16)
	(
		shots
		. append(
			{
				"id": StringName("arrow_" + token.hex_encode()),
				"origin": _combat._player.position,
				"direction": direction,
				"travelled": 0.0,
				"damage": lerpf(13.0, 26.0, clampf((duration - 0.25) / 0.35, 0.0, 1.0)),
				"recoverable": token[0] % 2 == 0,
			}
		)
	)
	_combat.hear(_combat._player.position, 8.0)
	_combat.feedback.emit("木箭已射出。落地后可留意完整的箭。")
	queue_redraw()
	return result


func cancel_input(reset_aim := true) -> void:
	draw_id = &""
	charge = 0.0
	drawing = false
	if reset_aim:
		_combat._player.bow_aiming = false
	queue_redraw()


func advance(seconds: float, held: StringName) -> void:
	if _combat._player.bow_aiming:
		var item := _combat._inventory.get_item(&"pack", held)
		if item == null or item.definition_id != &"bow" or item.durability < 1:
			_combat._player.bow_aiming = false
	if draw_id != &"" and held != draw_id:
		cancel_input()
	if drawing:
		charge = minf(0.6, charge + seconds)
	for index: int in range(shots.size() - 1, -1, -1):
		if _fly(shots[index], seconds):
			shots.remove_at(index)
	queue_redraw()


func _consider(
	contact: Contact, start: Vector2, end: Vector2, at: Vector2, health: float, hit: Callable
) -> void:
	if health <= 0.0:
		return
	var direction := start.direction_to(end)
	var along := (at - start).dot(direction)
	var perpendicular := (at - start).length_squared() - along * along
	if perpendicular > 64.0 or along + 8.0 < 0.0:
		return
	var distance := maxf(0.0, along - sqrt(maxf(0.0, 64.0 - perpendicular)))
	if distance <= start.distance_to(end) and distance < contact.distance:
		contact.distance = distance
		contact.hit = hit


func _fly(shot: Dictionary, seconds: float) -> bool:
	var start: Vector2 = shot.origin + shot.direction * shot.travelled
	var maximum := minf(SPEED * seconds, RANGE - shot.travelled)
	while true:
		var distance := maximum
		var end: Vector2 = start + shot.direction * distance
		var contact := Contact.new()
		for animal: ForestBoar in _combat.boars:
			_consider(contact, start, end, animal.position, animal.health, animal.receive_hit)
		for animal: ForestDeer in _combat.deer:
			_consider(contact, start, end, animal.position, animal.health, animal.receive_hit)
		for enemy: MarshListener in _combat.listeners:
			_consider(contact, start, end, enemy.position, enemy.health, enemy.receive_hit)
		for enemy: HumanScavenger in _combat.humans:
			_consider(contact, start, end, enemy.position, enemy.health, enemy.receive_hit)
		for enemy: WildDog in _combat.dogs:
			_consider(contact, start, end, enemy.position, enemy.health, enemy.receive_hit)
		for enemy: EchoCaller in _combat.callers:
			_consider(contact, start, end, enemy.position, enemy.health, enemy.receive_hit)
		for enemy: CaveWarden in _combat.wardens:
			_consider(contact, start, end, enemy.position, enemy.health, enemy.receive_hit)
		for enemy: BayRaider in _combat.raiders:
			if enemy.visible:
				_consider(contact, start, end, enemy.position, enemy.health, enemy.receive_hit)
		distance = minf(distance, contact.distance)
		var previous := start
		for step: int in range(1, maxi(1, ceili(distance / 2.0)) + 1):
			var point: Vector2 = start + shot.direction * minf(step * 2.0, distance)
			var blocked := not _combat._nav.grid.has_line_of_sight(previous, point)
			for entity: WorldEntityState in _combat._world.entities.get_all():
				if (
					entity.kind == &"tree"
					and not entity.depleted
					and entity.position.distance_to(point) <= 4.0
				):
					blocked = true
					break
			if blocked:
				_land(shot, previous)
				return true
			previous = point
		if contact.hit.is_valid() and _combat.ecology.flush(contact.hit.get_object() as Node2D):
			continue
		shot.travelled += distance
		if contact.hit.is_valid():
			contact.hit.call(shot.damage, shot.origin)
			_combat.feedback.emit("木箭命中。")
			_land(shot, previous)
			return true
		if shot.travelled >= RANGE - 0.000001:
			_land(shot, previous, false)
			return true
		return false
	return false


func _land(shot: Dictionary, at: Vector2, impacted := true) -> void:
	if (
		(impacted and not shot.recoverable)
		or not _combat._nav.grid.is_walkable(_combat._nav.grid.world_to_cell(at))
	):
		return
	var entity := WorldEntityState.new()
	entity.instance_id = shot.id
	entity.position = at
	entity.kind = &"arrow_drop"
	entity.display_name = "完整的木箭"
	var result := _combat._world.entities.register(entity)
	assert(result.ok, "落箭身份重复")
	drops[entity.instance_id] = entity


func pickup(id: StringName) -> OperationResult:
	if not drops.has(id):
		return OperationResult.failure(&"unknown_instance")
	var item := ItemStack.new()
	item.instance_id = id
	item.definition_id = &"arrow"
	var result := _combat._inventory.add(&"pack", item)
	if result.ok:
		drops.erase(id)
		_combat._world.entities.unregister(id)
		queue_redraw()
	_combat.feedback.emit("拾回木箭 1。" if result.ok else "背包已满，木箭留在原地。")
	return result


func to_snapshot() -> Dictionary:
	var encoded: Array[Dictionary] = []
	for shot: Dictionary in shots:
		(
			encoded
			. append(
				{
					"id": String(shot.id),
					"origin": SnapshotCodec.encode_position(shot.origin),
					"direction": SnapshotCodec.encode_position(shot.direction),
					"travelled": shot.travelled,
					"damage": shot.damage,
					"recoverable": shot.recoverable,
				}
			)
		)
	return {
		"shots": encoded,
		"drops": SnapshotCodec.json_copy(drops.keys()),
		"draw_id": String(draw_id),
		"charge": charge
	}


# Each constraint is checked once at this snapshot boundary, before installation.
# gdlint: disable=max-returns
func restore(data: Variant) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_ranged")
	if not data is Dictionary or not data.get("shots") is Array or not data.get("drops") is Array:
		return invalid
	if (
		not data.get("draw_id") is String
		or not SurvivalState.finite_nonnegative(data.get("charge"))
		or data.charge > 0.6
	):
		return invalid
	if data.draw_id != "":
		var bow := _combat._inventory.get_item(&"pack", StringName(data.draw_id))
		if bow == null or bow.definition_id != &"bow" or bow.durability < 1:
			return invalid
	elif data.charge != 0.0:
		return invalid
	var seen := {}
	for row: Variant in data.shots:
		if not row is Dictionary or not ItemStack.valid_id(row.get("id")):
			return invalid
		var origin := SnapshotCodec.decode_position(row.get("origin"))
		var direction := SnapshotCodec.decode_position(row.get("direction"))
		if (
			not origin.ok
			or not direction.ok
			or not is_equal_approx(direction.position.length_squared(), 1.0)
		):
			return invalid
		if (
			not SurvivalState.finite_nonnegative(row.get("travelled"))
			or row.travelled >= RANGE
			or not ItemStack.finite_number(row.get("damage"))
			or row.damage < 13.0
			or row.damage > 26.0
			or not row.get("recoverable") is bool
		):
			return invalid
		var at: Vector2 = origin.position + direction.position * row.travelled
		if (
			seen.has(row.id)
			or not String(row.id).begins_with("arrow_")
			or _combat._inventory._has_instance(StringName(row.id))
			or _combat._world.entities.get_entity(StringName(row.id)) != null
			or not _combat._nav.grid.contains(_combat._nav.grid.world_to_cell(at))
			or not _combat._nav.grid.contains(_combat._nav.grid.world_to_cell(origin.position))
		):
			return invalid
		seen[row.id] = true
		shots.append(
			{
				"id": StringName(row.id),
				"origin": origin.position,
				"direction": direction.position,
				"travelled": float(row.travelled),
				"damage": float(row.damage),
				"recoverable": row.recoverable
			}
		)
	for id: Variant in data.drops:
		if (
			not ItemStack.valid_id(id)
			or not String(id).begins_with("arrow_")
			or seen.has(id)
			or _combat._inventory._has_instance(StringName(id))
		):
			return invalid
		var entity := _combat._world.entities.get_entity(StringName(id))
		if (
			entity == null
			or entity.kind != &"arrow_drop"
			or entity.depleted
			or entity.regrow_at != -1.0
			or not _combat._nav.grid.contains(_combat._nav.grid.world_to_cell(entity.position))
		):
			return invalid
		seen[id] = true
		drops[StringName(id)] = entity
	draw_id = StringName(data.draw_id)
	charge = data.charge
	drawing = false  # Hardware button state is never restored; press again to continue drawing.
	queue_redraw()
	return OperationResult.success()


# gdlint: enable=max-returns


func _draw() -> void:
	for shot: Dictionary in shots:
		var point: Vector2 = shot.origin + shot.direction * shot.travelled
		draw_line(point - shot.direction * 5.0, point + shot.direction * 3.0, Color("#edcf8b"), 1.0)
	for entity: WorldEntityState in drops.values():
		draw_line(
			entity.position - Vector2(4, 2), entity.position + Vector2(4, -2), Color("#f4e2b0"), 1.0
		)
	if draw_id != &"":
		var at := _combat._player.position + Vector2(-8, -22)
		draw_rect(Rect2(at, Vector2(16, 3)), Color("#263e3b"))
		draw_rect(Rect2(at, Vector2(16.0 * charge / 0.6, 3)), Color("#e8c783"))

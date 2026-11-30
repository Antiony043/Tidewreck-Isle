class_name CampEvents
extends Node

signal warn(event: Dictionary)
signal start(event: Dictionary)
signal withdraw(event: Dictionary)

const DAY := 1440.0
const WARNING := 240.0
const WAIT := 1440.0
const ACTIVE := 180.0
const COOLDOWN := 4320.0
const TIME_EPSILON := 0.000000001
var phase: StringName = &"idle"
var _now := 0.0
var _cooldown_until := 0.0
var _event: Dictionary = {}
var _present := false
var _session: GameSession
var _next_observation := 0.0


static func upgrade_snapshot(data: Dictionary) -> void:
	data["camp_events"] = {"phase": "idle", "now": data.minutes, "cooldown_until": 0.0, "event": {}}
	if data.get("humans") is Dictionary and data.humans.get("bodies") is Array:
		for row: Variant in data.humans.bodies:
			if row is Dictionary and row.get("actor") is Dictionary:
				row.actor["camp_order"] = {}
	if (
		data.get("wildlife") is Dictionary
		and data.wildlife.get("fauna") is Dictionary
		and data.wildlife.fauna.get("bodies") is Array
	):
		for row: Variant in data.wildlife.fauna.bodies:
			if (
				row is Dictionary
				and row.get("spawn") is String
				and row.spawn.begins_with("dog_")
				and row.get("actor") is Dictionary
			):
				row.actor["camp_order"] = {}


func attach(session: GameSession) -> void:
	_session = session
	advance_to(session.world_clock.game_minutes, false)
	warn.connect(_warn_world)
	start.connect(_start_world)
	withdraw.connect(_withdraw_world)
	session.buildings.destroyed.connect(_anchor_removed)
	session.buildings.removed.connect(_anchor_removed)


func advance_live() -> void:
	var now := _session.world_clock.game_minutes
	# Advance the previously sampled interval, then apply conditions at this boundary.
	advance_to(now, _present)
	advance_to(now, _player_present(), _source_valid(), _any_available(), _bay_active())
	_bind_authority()
	if phase != &"idle" or now < _cooldown_until or now < _next_observation or _bay_active():
		return
	_next_observation = now + 5.0
	_observe_lights(now)
	if phase == &"idle":
		_observe_food(now)


func on_bay_started() -> void:
	advance_to(_session.world_clock.game_minutes, _present)
	finish(&"bay")


func structure_damage_allowed(actor: Node2D) -> bool:
	if actor.camp_order.is_empty():
		return true
	return (
		can_damage()
		and _player_present()
		and not _bay_active()
		and _source_valid()
		and actor.camp_order.phase == "approach"
		and _event.participants.has(String(actor.entity.instance_id))
	)


func hud_line() -> String:
	if phase in [&"idle", &"pending"]:
		return ""
	var who: String = "野犬循食味靠近" if _event.kind == "pack" else "营地被侦察者发现"
	if phase == &"active":
		return "%s\n离开80米后暂停逼近\n最多再%d分钟撤离" % [who, ceili(_event.started_at + ACTIVE - _now)]
	if _now < _event.ready_at:
		return "%s\n至少还有%d分钟准备\n日记可查看地点与详情" % [who, ceili(_event.ready_at - _now)]
	return "%s\n对方仍在等待；离开一天后散去。" % who


func _bay_active() -> bool:
	return _session.expedition.rescue.status == &"signaling"


func _player_present() -> bool:
	if _event.is_empty():
		return false
	var at := Vector2(_event.position[0], _event.position[1])
	return (
		_same_space(at, _session.player.position)
		and at.distance_to(_session.player.position) <= 80.0 * WorldGrid.CELL_SIZE
	)


func _same_space(a: Vector2, b: Vector2) -> bool:
	return (
		_session.grid.space_at(_session.grid.world_to_cell(a))
		== _session.grid.space_at(_session.grid.world_to_cell(b))
	)


func _outdoors(at: Vector2) -> bool:
	var cell := _session.grid.world_to_cell(at)
	return _session.grid.space_at(cell) == &"surface" and not _session.grid.floor_owners.has(cell)


func _center(b: BuildingState) -> Vector2:
	var definition: BuildingDefinition = _session.definitions.get_definition(b.definition_id)
	var area := PlacementRules.footprint(definition, b.origin, b.facing)
	return (Vector2(area.position) + Vector2(area.size) * 0.5) * WorldGrid.CELL_SIZE


func _contact(b: BuildingState, from: Vector2) -> Vector2:
	var definition: BuildingDefinition = _session.definitions.get_definition(b.definition_id)
	var area := PlacementRules.footprint(definition, b.origin, b.facing)
	var rect := Rect2(Vector2(area.position * 16), Vector2(area.size * 16))
	var edge := from.clamp(rect.position, rect.end)
	return edge + edge.direction_to(from) * 0.1


func _available(actor: Node2D) -> bool:
	if actor.health <= 0.0 or actor.phase == &"retreat":
		return false
	if actor is WildDog:
		return actor.health >= 9.0
	return actor.definition.definition_id != &"e_scavenger" or actor.health >= 13.0


func _actor(id: String) -> Node2D:
	for actor: HumanScavenger in _session._wildlife.humans.actors:
		if String(actor.entity.instance_id) == id:
			return actor
	for dog: WildDog in _session._wildlife.fauna.dogs:
		if String(dog.entity.instance_id) == id:
			return dog
	return null


func _any_available() -> bool:
	if _event.is_empty():
		return true
	for id: String in _event.participants:
		var actor := _actor(id)
		if actor != null and _available(actor):
			return true
	return false


func _source_valid() -> bool:
	if _event.is_empty():
		return true
	var id := StringName(_event.anchor_id)
	var b: BuildingState = _session.buildings.facilities.get(id)
	if b != null:
		var correct: bool = (
			b.definition_id == &"b_smoker"
			if _event.kind == "pack"
			else b.definition_id in [&"b_firepit", &"b_signal_brazier", &"b_lamp_post"]
		)
		return b.health > 0.0 and correct and String(id).begins_with("facility_")
	var entity := _session.world_state.entities.get_entity(id)
	return (
		_event.kind == "pack" and entity != null and entity.kind in [&"carcass", &"animal_remains"]
	)


func _observe_lights(now: float) -> void:
	for id: StringName in _session.facilities.lights:
		var b: BuildingState = _session.buildings.facilities.get(id)
		if b == null or not String(id).begins_with("facility_"):
			continue
		var at := _center(b)
		if not _outdoors(at):
			continue
		for observer: HumanScavenger in _session._wildlife.humans.actors:
			if not _available(observer) or not observer.camp_order.is_empty():
				continue
			var contact := _contact(b, observer.position)
			var offset := contact - observer.position
			if (
				not _same_space(observer.position, at)
				or observer.home.distance_to(at) > 48.0 * WorldGrid.CELL_SIZE
				or offset.length() > 18.0 * WorldGrid.CELL_SIZE
				or (
					offset.length() > 2.0 * WorldGrid.CELL_SIZE
					and observer.facing.dot(offset.normalized()) < cos(deg_to_rad(55.0))
				)
				or not _session.grid.has_line_of_sight(observer.position, contact)
			):
				continue
			var group: Array[StringName] = []
			for member: HumanScavenger in _session._wildlife.humans.camp_members(
				observer.entity.instance_id
			):
				if (
					_available(member)
					and member.camp_order.is_empty()
					and member.home.distance_to(at) <= 48.0 * WorldGrid.CELL_SIZE
				):
					group.append(member.entity.instance_id)
					if group.size() == 4:
						break
			offer(&"scout", id, at, group, now)
			return


func _observe_food(now: float) -> void:
	var sources: Dictionary[StringName, Vector2] = {}
	for b: BuildingState in _session.buildings.facilities.values():
		if (
			b.health > 0.0
			and b.smoker != null
			and not b.smoker.queue.is_empty()
			and _session.supplies.locks.remaining(b.smoker.queue[0]) > 0.0
			and _outdoors(_center(b))
		):
			sources[b.instance_id] = _center(b)
	for entity: WorldEntityState in _session.world_state.entities.get_all():
		if entity.kind != &"carcass" or not _outdoors(entity.position):
			continue
		var bag := _session.supplies.inventory.get_inventory(entity.instance_id)
		if bag == null:
			continue
		for item: ItemStack in bag.stacks:
			if item.definition_id == &"raw_meat" and item.freshness_remaining_game_minutes > 0.0:
				sources[entity.instance_id] = entity.position
				break
	for id: StringName in sources:
		var at: Vector2 = sources[id]
		for observer: WildDog in _session._wildlife.fauna.dogs:
			if (
				not _available(observer)
				or not observer.camp_order.is_empty()
				or observer.home.distance_to(at) > WildDog.TERRITORY
				or observer.position.distance_to(at) > 24.0 * WorldGrid.CELL_SIZE
			):
				continue
			var b: BuildingState = _session.buildings.facilities.get(id)
			var contact := _contact(b, observer.position) if b != null else at
			if not _session.combat.scent_reaches(observer.position, contact, 24.0):
				continue
			var group: Array[StringName] = []
			for member: WildDog in _session._wildlife.fauna.dogs:
				if (
					member.pack_id == observer.pack_id
					and _available(member)
					and member.camp_order.is_empty()
					and member.home.distance_to(at) <= WildDog.TERRITORY
				):
					group.append(member.entity.instance_id)
					if group.size() == 3:
						break
			offer(&"pack", id, at, group, now)
			return


func _warn_world(event: Dictionary) -> void:
	var notice := "野犬闻到了食物气味。" if event.kind == "pack" else "侦察者注意到了营地。"
	_session._on_supply_feedback(notice + "右侧与日记可查看准备时间和地点。")


func _start_world(event: Dictionary) -> void:
	var at := Vector2(event.position[0], event.position[1])
	var facility_id := (
		StringName(event.anchor_id)
		if _session.buildings.facilities.has(StringName(event.anchor_id))
		else &""
	)
	var assigned := 0
	for id: String in event.participants:
		var actor := _actor(id)
		if actor != null and _available(actor):
			_session.combat.ecology.flush(actor)
			var result: OperationResult = actor.begin_camp_order(at, facility_id)
			assigned += int(result.ok)
	if assigned == 0:
		finish(&"all_unavailable")
	else:
		var notice := "野犬正循食味靠近。" if event.kind == "pack" else "侦察者正在接近营地。"
		_session._on_supply_feedback(notice + "离开80米后暂停逼近，最多持续3小时。")


func _withdraw_world(event: Dictionary) -> void:
	for id: String in event.participants:
		var actor := _actor(id)
		if actor != null and actor.health > 0.0:
			_session.combat.ecology.flush(actor)
			actor.withdraw_camp_order()
	_session._on_supply_feedback("食味附近的野犬开始散去。" if event.kind == "pack" else "营地附近的侦察者开始撤回。")


## Rebuild motion presence from restored geometry; damage still awaits the first live sample.
func _restore_presence() -> void:
	if _event.is_empty():
		return
	var present := (
		phase == &"active" and _player_present() and _source_valid() and not _bay_active()
	)
	for id: String in _event.participants:
		var actor := _actor(id)
		if actor != null:
			actor.set_camp_authority(present, can_damage)


func _bind_authority() -> void:
	if _event.is_empty():
		return
	for id: String in _event.participants:
		var actor := _actor(id)
		if actor != null:
			if actor.get("_camp_active") != can_damage():
				_session.combat.ecology.flush(actor)
			actor.set_camp_authority(can_damage(), can_damage)


func _anchor_removed(b: BuildingState) -> void:
	if not _event.is_empty() and _event.anchor_id == String(b.instance_id):
		advance_to(_session.world_clock.game_minutes, _present)
		finish(&"source_invalid")


# Keep reference rejection at this single save boundary.
# gdlint: disable=max-returns
func validate_world() -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_camp_references")
	if not _event.is_empty():
		if not _source_valid() or _bay_active():
			return invalid
		var id := StringName(_event.anchor_id)
		var b: BuildingState = _session.buildings.facilities.get(id)
		var at := _center(b) if b != null else _session.world_state.entities.get_entity(id).position
		if not _outdoors(at) or SnapshotCodec.encode_position(at) != _event.position:
			return invalid
		var first: Node2D
		for actor_id: String in _event.participants:
			var actor := _actor(actor_id)
			if actor == null or not _same_space(actor.home, at):
				return invalid
			if first == null:
				first = actor
			if _event.kind == "pack":
				if (
					not actor is WildDog
					or not first is WildDog
					or actor.pack_id != first.pack_id
					or actor.home.distance_to(at) > WildDog.TERRITORY
				):
					return invalid
			elif (
				not actor is HumanScavenger
				or not _session._wildlife.humans.camp_members(first.entity.instance_id).has(actor)
				or actor.home.distance_to(at) > 48.0 * WorldGrid.CELL_SIZE
			):
				return invalid
	for actor: Node2D in _all_ordered_actors():
		if actor.camp_order.phase == "return":
			continue
		if phase != &"active" or not _event.participants.has(String(actor.entity.instance_id)):
			return invalid
		var expected := (
			String(_event.anchor_id)
			if _session.buildings.facilities.has(StringName(_event.anchor_id))
			else ""
		)
		if actor.camp_order.facility_id != expected or actor.camp_order.goal != _event.position:
			return invalid
	if phase == &"active":
		for id: String in _event.participants:
			var actor := _actor(id)
			if _available(actor) and actor.camp_order.is_empty():
				return invalid
	return OperationResult.success()


func _all_ordered_actors() -> Array[Node2D]:
	var ordered: Array[Node2D] = []
	for actor: HumanScavenger in _session._wildlife.humans.actors:
		if not actor.camp_order.is_empty():
			ordered.append(actor)
	for dog: WildDog in _session._wildlife.fauna.dogs:
		if not dog.camp_order.is_empty():
			ordered.append(dog)
	return ordered


## The caller has already confirmed a real sight/scent observation and owns world references.
func offer(
	kind: StringName,
	anchor_id: StringName,
	position: Vector2,
	participant_ids: Array[StringName],
	now: float
) -> OperationResult:
	if not is_finite(now) or now < _now or not position.is_finite():
		return OperationResult.failure(&"invalid_camp_event")
	var ids: Array[String] = []
	for id: StringName in participant_ids:
		ids.append(String(id))
	if not _valid_group(String(kind), String(anchor_id), ids):
		return OperationResult.failure(&"invalid_camp_event")
	if phase != &"idle":
		return OperationResult.failure(&"camp_event_busy")
	if now < _cooldown_until:
		return OperationResult.failure(&"camp_event_cooldown")
	_now = now
	_present = false
	var warning_at := _warning_at(now)
	_event = {
		"kind": String(kind),
		"anchor_id": String(anchor_id),
		"position": SnapshotCodec.encode_position(position),
		"participants": ids,
		"found_at": now,
		"warn_at": warning_at,
		"ready_at": warning_at + WARNING,
		"started_at": -1.0,
		"absent_since": -1.0
	}
	phase = &"warned" if warning_at == now else &"pending"
	if phase == &"warned":
		warn.emit(_payload())
	return OperationResult.success()


## Presence describes the entire supplied interval; split at known condition changes.
func advance_to(
	now: float, present: bool, source_valid := true, any_alive := true, bay_active := false
) -> OperationResult:
	if not is_finite(now) or now < _now:
		return OperationResult.failure(&"invalid_camp_time")
	_present = present
	if phase != &"idle" and (bay_active or not source_valid or not any_alive):
		_now = now
		finish(&"bay" if bay_active else (&"source_invalid" if not source_valid else &"all_dead"))
		return OperationResult.success()
	while phase != &"idle":
		if phase == &"pending":
			if now < _event.warn_at:
				break
			_now = _event.warn_at
			phase = &"warned"
			warn.emit(_payload())
		elif phase == &"warned":
			if now < _event.ready_at:
				break
			var boundary := maxf(_now, _event.ready_at)
			if present:
				_now = boundary
				_event.started_at = boundary
				_event.absent_since = -1.0
				phase = &"active"
				start.emit(_payload())
			else:
				if _event.absent_since < 0.0:
					_event.absent_since = boundary
				var deadline: float = _event.absent_since + WAIT
				if now < deadline:
					break
				_now = deadline
				finish(&"absent")
		else:
			var deadline: float = _event.started_at + ACTIVE
			if now < deadline:
				break
			_now = deadline
			finish(&"deadline")
	_now = maxf(_now, now)
	return OperationResult.success()


func can_damage() -> bool:
	return phase == &"active" and _present


## Call after advancing to the current world minute. Actor return orders remain actor-owned.
func finish(reason: StringName = &"finished") -> void:
	if phase == &"idle":
		return
	var event := _payload()
	event.reason = String(reason)
	event.phase = "idle"
	phase = &"idle"
	_cooldown_until = _now + COOLDOWN
	_event = {}
	_present = false
	withdraw.emit(event)


func to_snapshot() -> Dictionary:
	return {
		"phase": String(phase),
		"now": _now,
		"cooldown_until": _cooldown_until,
		"event": _event.duplicate(true)
	}


## Structural/time validation only. The session validates anchor/actor references once afterwards.
func restore(data: Variant, world_now: float) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_camp_events")
	if (
		not data is Dictionary
		or data.size() != 4
		or not data.get("phase") is String
		or data.phase not in ["idle", "pending", "warned", "active"]
		or not ItemStack.finite_number(data.get("now"))
		or data.now < 0.0
		or not is_finite(world_now)
		or world_now < 0.0
		or absf(data.now - world_now) > TIME_EPSILON
		or not ItemStack.finite_number(data.get("cooldown_until"))
		or data.cooldown_until < 0.0
		or data.cooldown_until > data.now + COOLDOWN
		or (data.cooldown_until > 0.0 and data.cooldown_until < COOLDOWN)
		or not data.get("event") is Dictionary
	):
		return invalid
	var row: Dictionary = data.event
	if data.phase == "idle":
		if not row.is_empty():
			return invalid
	else:
		if (
			row.size() != 9
			or not row.get("kind") is String
			or not row.get("anchor_id") is String
			or not _valid_group(row.kind, row.anchor_id, row.get("participants"))
			or not SnapshotCodec.decode_position(row.get("position")).ok
		):
			return invalid
		for field: String in ["found_at", "warn_at", "ready_at"]:
			if not ItemStack.finite_number(row.get(field)) or row[field] < 0.0:
				return invalid
		for field: String in ["started_at", "absent_since"]:
			if (
				not ItemStack.finite_number(row.get(field))
				or (row[field] < 0.0 and row[field] != -1.0)
			):
				return invalid
		if (
			row.found_at > data.now
			or data.cooldown_until > row.found_at
			or absf(row.warn_at - _warning_at(row.found_at)) > TIME_EPSILON
			or absf(row.ready_at - row.warn_at - WARNING) > TIME_EPSILON
		):
			return invalid
		if data.phase == "pending":
			if data.now >= row.warn_at or row.started_at != -1.0 or row.absent_since != -1.0:
				return invalid
		elif data.phase == "warned":
			if data.now < row.warn_at or row.started_at != -1.0:
				return invalid
			if data.now < row.ready_at:
				if row.absent_since != -1.0:
					return invalid
			elif row.absent_since != row.ready_at or data.now >= row.ready_at + WAIT:
				return invalid
		elif (
			row.started_at < row.ready_at
			or row.started_at >= row.ready_at + WAIT
			or row.started_at > data.now
			or data.now >= row.started_at + ACTIVE
			or row.absent_since != -1.0
		):
			return invalid
	phase = StringName(data.phase)
	_now = data.now
	_cooldown_until = data.cooldown_until
	_event = row.duplicate(true)
	_present = false
	return OperationResult.success()


# gdlint: enable=max-returns


func journal_line() -> String:
	if phase in [&"idle", &"pending"]:
		return ""
	var pack: bool = _event.kind == "pack"
	var line: String
	if phase == &"active":
		var approach := "野犬正循食物气味接近这片区域" if pack else "侦察者正在接近营地"
		var tail := "" if pack else "离开80米后设施不会受袭。"
		line = "%s，最多再持续%d游戏分钟。%s" % [approach, ceili(_event.started_at + ACTIVE - _now), tail]
	elif _now < _event.ready_at:
		var observation := "野犬闻到了食物气味" if pack else "侦察者注意到了营地"
		var destination := "这片区域" if pack else "营地"
		line = "%s，至少%d游戏分钟后可能接近%s。" % [observation, ceili(_event.ready_at - _now), destination]
	else:
		line = "野犬仍循着食物气味在这片区域等待，连续一天不返回就会离开。" if pack else "侦察者仍在营地附近等待，连续一天不返回就会离开。"
	if _session != null:
		var at := Vector2(_event.position[0], _event.position[1])
		var cell := _session.grid.world_to_cell(at)
		var entity := _session.world_state.entities.get_entity(StringName(_event.anchor_id))
		line = (
			"%s · %s（%d东 / %d南）\n%s"
			% [_session.island_layout.region_at(cell), entity.display_name, cell.x, cell.y, line]
		)
	return line


func _payload() -> Dictionary:
	var event := _event.duplicate(true)
	event.at = _now
	event.phase = String(phase)
	return event


static func _warning_at(now: float) -> float:
	var clock := fmod(now, DAY)
	if clock >= 360.0 and clock < 1140.0:
		return now
	return now + (360.0 - clock if clock < 360.0 else DAY + 360.0 - clock)


static func _valid_group(kind: String, anchor_id: String, ids: Variant) -> bool:
	if kind not in ["scout", "pack"] or not ItemStack.valid_id(anchor_id) or not ids is Array:
		return false
	if ids.is_empty() or ids.size() > (4 if kind == "scout" else 3):
		return false
	var seen: Dictionary[String, bool] = {}
	for id: Variant in ids:
		if not ItemStack.valid_id(id) or seen.has(id):
			return false
		seen[id] = true
	return true

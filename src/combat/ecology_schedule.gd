class_name EcologySchedule
extends RefCounted

var near: Dictionary[StringName, bool] = {}
var pending_seconds: Dictionary[StringName, float] = {}
var night := false
var settling_old_time := false
var _combat: IslandCombat


func _init(combat: IslandCombat) -> void:
	_combat = combat


func actors() -> Dictionary[StringName, Node2D]:
	var actors: Dictionary[StringName, Node2D] = {}
	for population: Array in [
		_combat.boars,
		_combat.deer,
		_combat.listeners,
		_combat.humans,
		_combat.dogs,
		_combat.callers,
		_combat.wardens,
		_combat.raiders
	]:
		for actor: Node2D in population:
			if actor.get("health") <= 0.0 or (actor is BayRaider and not actor.visible):
				continue
			var id := (
				StringName("bay_%d" % _combat.raiders.find(actor))
				if actor is BayRaider
				else (actor.get("entity") as WorldEntityState).instance_id
			)
			actors[id] = actor
	return actors


func refresh() -> void:
	var actors := actors()
	var rows: Array[Dictionary] = []
	for id: StringName in actors:
		var actor := actors[id]
		var distance := actor.position.distance_squared_to(_combat._player.position)
		if (
			distance <= pow(48.0 * WorldGrid.CELL_SIZE, 2)
			and _combat._same_space(actor.position, _combat._player.position)
		):
			rows.append({"id": id, "distance": distance})
	rows.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return (
				a.distance < b.distance if a.distance != b.distance else String(a.id) < String(b.id)
			)
	)
	near.clear()
	for index: int in mini(32, rows.size()):
		near[rows[index].id] = true
	for id: StringName in pending_seconds.keys():
		if not actors.has(id):
			pending_seconds.erase(id)


## Old low-frequency time, then this interval's precise, present-player time.
func elapsed(id: StringName, seconds: float) -> PackedFloat64Array:
	var pending: float = pending_seconds.get(id, 0.0)
	if near.has(id):
		pending_seconds.erase(id)
		return PackedFloat64Array([pending, seconds])
	pending += seconds
	var whole := floorf(pending + 0.000000001)
	pending_seconds[id] = maxf(0.0, pending - whole)
	return PackedFloat64Array([whole, 0.0])


func flush(actor: Node2D) -> bool:
	var id := (
		StringName("bay_%d" % _combat.raiders.find(actor))
		if actor is BayRaider
		else (actor.get("entity") as WorldEntityState).instance_id
	)
	var pending: float = pending_seconds.get(id, 0.0)
	pending_seconds.erase(id)
	if pending <= 0.000000001:
		return false
	if actor is BayRaider:
		if _combat.bay.fire != null:
			var source := _combat._world.entities.get_entity(_combat.bay.fire.instance_id)
			_combat.bay._advance_raider(
				actor, pending, _combat._player.position, source.position, true
			)
	else:
		advance_actor(actor, pending, true)
	return true


func sample_player_cues(actor: Node2D, scent_radius: float, footsteps := true) -> void:
	if not _combat._same_space(actor.position, _combat._player.position):
		return
	if footsteps and _combat._player.activity != &"idle":
		var radius := (
			10.0
			if _combat._player.activity == &"sprint"
			else (1.5 if _combat._player.activity == &"sneak" else 4.0)
		)
		actor.call("hear" if actor is BayRaider else "hear_noise", _combat._player.position, radius)
	if (
		actor.has_method("notice_scent")
		and _combat.scent_reaches(actor.position, _combat._player.position, scent_radius)
	):
		actor.call("notice_scent", _combat._player.position)


func advance_actor(actor: Node2D, seconds: float, coarse: bool) -> void:
	if seconds <= 0.000000001:
		return
	var previous := settling_old_time
	settling_old_time = coarse
	var sneak := _combat._player.activity == &"sneak"
	if actor is HumanScavenger:
		actor.advance(
			seconds,
			_combat._player.position,
			night,
			sneak,
			_combat.lights.has(&"carried_light"),
			coarse
		)
	elif actor is MarshListener:
		var bright: Array[Vector2] = []
		for light: Vector2 in _combat.lights.values():
			if _combat._same_space(light, actor.position):
				bright.append(light)
		actor.advance(seconds, _combat._player.position, sneak, bright, coarse)
	elif actor is CaveWarden:
		actor.advance(seconds, _combat._player.position, sneak, coarse)
	else:
		actor.call("advance", seconds, _combat._player.position, night, sneak, coarse)
	settling_old_time = previous


func capture() -> Dictionary:
	var data: Dictionary = {}
	for id: StringName in actors():
		if pending_seconds.has(id):
			data[String(id)] = pending_seconds[id]
	return data


func restore(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var living := actors()
	pending_seconds.clear()
	for id: Variant in data:
		var seconds: Variant = data[id]
		if (
			not id is String
			or not living.has(StringName(id))
			or not SurvivalState.finite_nonnegative(seconds)
			or seconds >= 1.0
		):
			return false
		pending_seconds[StringName(id)] = seconds
	return true

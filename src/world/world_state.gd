class_name WorldState
extends RefCounted

signal gather_changed(entity: WorldEntityState)

const COAST_RENEWAL_MINUTES := 1440.0
const TREE_RENEWAL_MINUTES := 4320.0
var grass_since_seed := 0
var drift_cursor := 0
var fish_catches: Dictionary[String, int] = {}
var snare_catches: Dictionary[String, int] = {}
var entities: EntityRegistry = EntityRegistry.new()
var _next_regrowth := INF


func mark_harvested(
	entity: WorldEntityState, game_minute: float, recovery_minutes := COAST_RENEWAL_MINUTES
) -> void:
	entity.depleted = true
	entity.regrow_at = game_minute + recovery_minutes
	_next_regrowth = minf(_next_regrowth, entity.regrow_at)
	gather_changed.emit(entity)


func regrow_due(game_minute: float, grid: WorldGrid = null) -> void:
	if game_minute < _next_regrowth:
		return
	_next_regrowth = INF
	for entity: WorldEntityState in entities.get_all():
		if not entity.depleted or entity.regrow_at < 0.0:
			continue
		if entity.regrow_at > game_minute:
			_next_regrowth = minf(_next_regrowth, entity.regrow_at)
		elif (
			entity.kind == &"tree"
			and grid != null
			and (
				grid.occupied.has(grid.world_to_cell(entity.position))
				or grid.floor_owners.has(grid.world_to_cell(entity.position))
				or grid.shelter_doors.has(grid.world_to_cell(entity.position))
			)
		):
			_next_regrowth = minf(_next_regrowth, game_minute + 1.0)
		else:
			entity.depleted = false
			gather_changed.emit(entity)


func fish_available(region: StringName, minute: float) -> int:
	var key := "%d|%s" % [int(floor(minute / 1440.0)), region]
	return 8 - fish_catches.get(key, 0)


func record_fish(region: StringName, minute: float) -> void:
	var key := "%d|%s" % [int(floor(minute / 1440.0)), region]
	fish_catches[key] = fish_catches.get(key, 0) + 1


func snare_available(region: StringName, minute: float) -> int:
	var key := "%d|%s" % [int(floor(minute / 1440.0)), region]
	return 4 - snare_catches.get(key, 0)


func record_snare(region: StringName, minute: float) -> void:
	var key := "%d|%s" % [int(floor(minute / 1440.0)), region]
	snare_catches[key] = snare_catches.get(key, 0) + 1


func to_snapshot() -> Dictionary:
	var encoded: Array[Dictionary] = []
	for entity: WorldEntityState in entities.get_all():
		encoded.append(
			{
				"id": String(entity.instance_id),
				"position": SnapshotCodec.encode_position(entity.position),
				"kind": String(entity.kind),
				"name": entity.display_name,
				"opened": entity.opened,
				"depleted": entity.depleted,
				"regrow_at": entity.regrow_at
			}
		)
	return {
		"version": 1,
		"entities": encoded,
		"grass_since_seed": grass_since_seed,
		"drift_cursor": drift_cursor,
		"fish_catches": fish_catches.duplicate(),
		"snare_catches": snare_catches.duplicate()
	}


func restore_snapshot(snapshot: Dictionary, game_minute: float = 480.0) -> OperationResult:
	var version: Variant = snapshot.get("version")
	var grass: Variant = snapshot.get("grass_since_seed", 0)
	var drift: Variant = snapshot.get("drift_cursor", 0)
	var catches: Variant = snapshot.get("fish_catches", {})
	var restored_catches: Dictionary[String, int] = {}
	var budget_valid: bool = catches is Dictionary
	if budget_valid:
		for key: Variant in catches:
			if not key is String:
				budget_valid = false
				break
			var parts: PackedStringArray = key.split("|")
			var amount: Variant = catches[key]
			if (
				parts.size() != 2
				or not parts[0].is_valid_int()
				or parts[0].to_int() < 0
				or parts[0] != str(parts[0].to_int())
				or parts[1].is_empty()
				or not ItemStack.finite_number(amount)
				or amount < 0
				or amount > 8
				or amount != int(amount)
			):
				budget_valid = false
				break
			restored_catches[key] = int(amount)
	var snare_counts: Variant = snapshot.get("snare_catches", {})
	var restored_snares: Dictionary[String, int] = {}
	var snare_valid: bool = snare_counts is Dictionary
	if snare_valid:
		for key: Variant in snare_counts:
			if not key is String:
				snare_valid = false
				break
			var parts := String(key).split("|")
			var amount: Variant = snare_counts[key]
			if (
				parts.size() != 2
				or not parts[0].is_valid_int()
				or parts[0].to_int() < 0
				or parts[0] != str(parts[0].to_int())
				or parts[1].is_empty()
				or not ItemStack.finite_number(amount)
				or amount < 0
				or amount > 4
				or amount != int(amount)
			):
				snare_valid = false
				break
			restored_snares[key] = int(amount)
	if (
		not (version is int or version is float)
		or not is_finite(float(version))
		or version != 1
		or not ItemStack.finite_number(grass)
		or grass < 0
		or grass > 11
		or grass != floor(grass)
		or not ItemStack.finite_number(drift)
		or drift < 0
		or drift > 3
		or drift != floor(drift)
		or not snapshot.get("entities") is Array
		or not budget_valid
		or not snare_valid
	):
		return OperationResult.failure(
			(
				&"invalid_snare_budget"
				if not snare_valid
				else (&"invalid_fishing_budget" if not budget_valid else &"invalid_world_snapshot")
			)
		)
	var candidate := EntityRegistry.new()
	var next_regrowth := INF
	for value: Variant in snapshot.entities:
		if (
			not value is Dictionary
			or not value.get("id") is String
			or not value.get("kind") is String
			or not value.get("name") is String
			or not value.get("opened") is bool
			or not value.get("depleted") is bool
		):
			return OperationResult.failure(&"invalid_world_snapshot")
		var decoded := SnapshotCodec.decode_position(value.get("position"))
		if not decoded.ok:
			return decoded
		var entity := WorldEntityState.new()
		entity.instance_id = StringName(value.id)
		entity.position = decoded.position
		entity.kind = StringName(value.kind)
		entity.display_name = value.name
		entity.opened = value.opened
		entity.depleted = value.depleted
		var due: Variant = value.get(
			"regrow_at",
			(
				game_minute + COAST_RENEWAL_MINUTES
				if entity.kind == &"gather" and entity.depleted
				else -1.0
			)
		)
		if (
			not (due is int or due is float)
			or not is_finite(float(due))
			or (due != -1.0 and (due < 0.0 or entity.kind not in [&"gather", &"tree"]))
		):
			return OperationResult.failure(&"invalid_world_snapshot")
		entity.regrow_at = due
		if entity.regrow_at >= 0 and entity.depleted:
			next_regrowth = minf(next_regrowth, entity.regrow_at)
		var registered := candidate.register(entity)
		if not registered.ok:
			return registered
	grass_since_seed = int(grass)
	drift_cursor = int(drift)
	fish_catches = restored_catches
	snare_catches = restored_snares
	entities = candidate
	_next_regrowth = next_regrowth
	return OperationResult.success()

class_name FaunaControls
extends Node2D

const RENEWAL := 4320.0
const REMAINS := 2880.0
const KINDS := {&"e_boar": &"boar", &"e_deer": &"deer", &"e_dog": &"dog"}
const NAMES := {&"e_boar": "野猪", &"e_deer": "林鹿", &"e_dog": "野犬"}
var deer: Array[ForestDeer] = []
var dogs: Array[WildDog] = []
var _session: GameSession
var _owner: WildlifeControls
var _spawns: Dictionary[String, Spawn] = {}
var _bodies: Dictionary[StringName, Body] = {}
var _fixed_boars: Dictionary[StringName, ForestBoar] = {}
var _packs: Dictionary[String, Array] = {}
var _next_poll := 0.0


class Spawn:
	extends RefCounted
	var cell: Vector2i
	var species: StringName
	var region: String
	var generation := 0
	var due := 0.0
	var pack := ""


class Body:
	extends RefCounted
	var entity: WorldEntityState
	var spawn: String
	var generation: int
	var died_at := -1.0
	var boar: ForestBoar
	var deer: ForestDeer
	var dog: WildDog


static func upgrade_snapshot(s: GameSession, data: Dictionary, version: int) -> bool:
	if version < 31 and not HumanControls.upgrade_snapshot(s, data, version):
		return false
	if version >= 23:
		if not data.get("wildlife") is Dictionary or not data.wildlife.get("fauna") is Dictionary:
			return false
		var saved: Variant = data.wildlife.fauna.get("spawns")
		if not saved is Dictionary:
			return false
		for point: Dictionary in s.island_layout.dog_packs:
			for slot: Dictionary in point.slots:
				saved[point.id + "_" + slot.id] = {"generation": 0, "due": 0.0}
	return true


# gdlint: disable=max-returns
func attach(session: GameSession, owner: WildlifeControls) -> OperationResult:
	_session = session
	_owner = owner
	var maps := {
		&"e_boar": session.island_layout.boar_spawns, &"e_deer": session.island_layout.deer_spawns
	}
	for species: StringName in maps:
		var points: Dictionary = maps[species]
		if (
			not points.is_empty()
			and not session.definitions.get_definition(species) is EnemyDefinition
		):
			return OperationResult.failure(&"unknown_definition")
		for key: String in points:
			var cell: Vector2i = points[key]
			var result := _add_spawn(key, cell, species)
			if not result.ok:
				return result
	for point: Dictionary in session.island_layout.dog_packs:
		if (
			not ItemStack.valid_id(point.get("id"))
			or _packs.has(point.id)
			or not point.get("slots") is Array
			or point.slots.is_empty()
		):
			return OperationResult.failure(&"invalid_dog_pack")
		_packs[point.id] = []
		for slot: Variant in point.slots:
			if (
				not slot is Dictionary
				or not ItemStack.valid_id(slot.get("id"))
				or not slot.get("cell") is Vector2i
			):
				return OperationResult.failure(&"invalid_dog_pack")
			var key: String = point.id + "_" + slot.id
			var result := _add_spawn(key, slot.cell, &"e_dog", point.id)
			if not result.ok:
				return result
			_packs[point.id].append(key)
	for boar: ForestBoar in session.combat.boars:
		var key := String(boar.entity.instance_id)
		if not _spawns.has(key):
			continue
		var spawn: Spawn = _spawns[key]
		if spawn.species != &"e_boar" or session.grid.cell_to_world(spawn.cell) != boar.home:
			return OperationResult.failure(&"invalid_animal_spawn")
		_fixed_boars[boar.entity.instance_id] = boar
		boar.died.connect(_fixed_died)
		spawn.generation = 1
		var body := Body.new()
		body.entity = boar.entity
		body.boar = boar
		body.spawn = key
		body.generation = 1
		_bodies[body.entity.instance_id] = body
	session.combat.deer = deer
	session.combat.dogs = dogs
	return OperationResult.success()


func _add_spawn(key: String, cell: Vector2i, species: StringName, pack := "") -> OperationResult:
	if not _session.definitions.get_definition(species) is EnemyDefinition:
		return OperationResult.failure(&"unknown_definition")
	if (
		key.is_empty()
		or key.validate_node_name() != key
		or _spawns.has(key)
		or not _session.grid.is_walkable(cell)
		or _session.grid.space_at(cell) != &"surface"
	):
		return OperationResult.failure(&"invalid_animal_spawn")
	var spawn := Spawn.new()
	spawn.cell = cell
	spawn.species = species
	spawn.region = _session.island_layout.region_at(cell)
	spawn.pack = pack
	_spawns[key] = spawn
	return OperationResult.success()


func advance() -> void:
	var now := _session.world_clock.game_minutes
	for body: Body in _bodies.values():
		if body.died_at >= 0.0 and now >= body.died_at + REMAINS:
			_age(body)
	if now < _next_poll:
		return
	_next_poll = now + 5.0
	var daylight := _session.weather.is_daylight(now)
	for key: String in _spawns:
		var spawn: Spawn = _spawns[key]
		if now < spawn.due or _has_live(key) or (spawn.species == &"e_deer" and not daylight):
			continue
		if spawn.species == &"e_dog" and spawn.generation == 0:
			var group: Array = _packs[spawn.pack]
			if (
				_region_population(&"e_dog", spawn.region) + group.size() > 6
				or _owner._population() + group.size() > 56
			):
				continue
			var safe := true
			for member: String in group:
				safe = safe and _can_spawn_dog(_spawns[member].cell)
			if safe:
				for member: String in group:
					_spawn_one(member)
			continue
		var budget := 4 if spawn.species == &"e_deer" else (6 if spawn.species == &"e_dog" else 3)
		if _region_population(spawn.species, spawn.region) >= budget or _owner._population() >= 56:
			continue
		var at := _session.grid.cell_to_world(spawn.cell)
		if (
			not _owner._can_spawn(at)
			or (spawn.species == &"e_dog" and not _can_spawn_dog(spawn.cell))
		):
			continue
		_spawn_one(key)


func _can_spawn_dog(cell: Vector2i) -> bool:
	var at := _session.grid.cell_to_world(cell)
	if not _owner._can_spawn(at):
		return false
	for entity: WorldEntityState in _session.world_state.entities.get_all():
		if entity.kind == &"tree" and not entity.depleted and entity.position.distance_to(at) < 9.0:
			return false
	return true


func _spawn_one(key: String) -> void:
	var spawn: Spawn = _spawns[key]
	spawn.generation += 1
	var entity := WorldEntityState.new()
	entity.instance_id = _id(key, spawn.generation)
	entity.position = _session.grid.cell_to_world(spawn.cell)
	entity.kind = KINDS[spawn.species]
	entity.display_name = _session.definitions.get_definition(spawn.species).resource_name
	var result := _session.world_state.entities.register(entity)
	assert(result.ok, "动物新实例身份冲突")
	_create(entity, key, spawn.generation)


func _has_live(key: String) -> bool:
	for body: Body in _bodies.values():
		if body.spawn == key and body.died_at == -1.0:
			return true
	return false


func _region_population(species: StringName, region: String) -> int:
	var count := 0
	for body: Body in _bodies.values():
		var spawn: Spawn = _spawns[body.spawn]
		if body.died_at == -1.0 and spawn.species == species and spawn.region == region:
			count += 1
	return count


func _id(key: String, generation: int) -> StringName:
	return (
		StringName(key)
		if generation == 1 and _fixed_boars.has(StringName(key))
		else StringName("wild_%s_%d" % [key, generation])
	)


func _create(entity: WorldEntityState, key: String, generation: int) -> Body:
	var body := Body.new()
	body.entity = entity
	body.spawn = key
	body.generation = generation
	var spawn: Spawn = _spawns[key]
	if generation == 1 and _fixed_boars.has(entity.instance_id):
		body.boar = _fixed_boars[entity.instance_id]
	elif spawn.species == &"e_boar":
		body.boar = ForestBoar.new()
		body.boar.name = String(entity.instance_id)
		body.boar.setup(
			entity,
			_session.definitions.get_definition(spawn.species),
			_session.buildings.rules.navigation,
			_session.world_state
		)
		body.boar.home = _session.grid.cell_to_world(spawn.cell)
		body.boar.died.connect(_boar_died)
		body.boar.charged_player.connect(_session.combat._charge_hit)
		body.boar.warned.connect(func() -> void: _session.combat.feedback.emit("听见野猪低吼，侧移躲开冲撞。"))
		add_child(body.boar)
		_session.combat.boars.append(body.boar)
	elif spawn.species == &"e_dog":
		body.dog = WildDog.new()
		body.dog.name = String(entity.instance_id)
		add_child(body.dog)
		body.dog.setup(
			entity,
			_session.definitions.get_definition(spawn.species),
			_session.buildings.rules.navigation,
			_session.world_state
		)
		body.dog.home = _session.grid.cell_to_world(spawn.cell)
		body.dog.pack_id = StringName(spawn.pack)
		body.dog.obstacles = _session.combat.obstacles
		body.dog.attack_allowed = true
		body.dog.died.connect(_dog_died)
		body.dog.bite.connect(_session.combat.receive_dog_hit)
		body.dog.structure_strike.connect(_damage_structure)
		body.dog.warned.connect(
			func(_actor: WildDog, text: String) -> void: _session.combat.feedback.emit(text)
		)
		dogs.append(body.dog)
	else:
		body.deer = ForestDeer.new()
		body.deer.name = String(entity.instance_id)
		body.deer.setup(
			entity,
			_session.definitions.get_definition(spawn.species),
			_session.buildings.rules.navigation,
			_session.world_state
		)
		body.deer.home = _session.grid.cell_to_world(spawn.cell)
		body.deer.died.connect(_deer_died)
		add_child(body.deer)
		deer.append(body.deer)
	_bodies[entity.instance_id] = body
	return body


func _record_death(id: StringName) -> Body:
	var body: Body = _bodies[id]
	body.died_at = _session.world_clock.game_minutes
	_spawns[body.spawn].due = body.died_at + RENEWAL
	return body


func _fixed_died(boar: ForestBoar) -> void:
	_record_death(boar.entity.instance_id)


func _boar_died(boar: ForestBoar) -> void:
	_leave_loot(_record_death(boar.entity.instance_id))


func _deer_died(animal: ForestDeer) -> void:
	_leave_loot(_record_death(animal.entity.instance_id))


func _dog_died(animal: WildDog) -> void:
	_leave_loot(_record_death(animal.entity.instance_id))


func _damage_structure(actor: WildDog, id: StringName, damage: float) -> void:
	if _owner.camp_events.structure_damage_allowed(actor):
		_session.buildings.damage(id, damage)


func _leave_loot(body: Body) -> void:
	var species: EnemyDefinition = _session.definitions.get_definition(_spawns[body.spawn].species)
	var bag := InventoryState.new()
	bag.container_id = body.entity.instance_id
	bag.soft_weight_limit_kg = 0.0
	for id: StringName in species.drops:
		var definition: ItemDefinition = _session.definitions.get_definition(id)
		var item := ItemStack.new()
		item.instance_id = StringName("%s_%s" % [bag.container_id, id])
		item.definition_id = id
		item.quantity = species.drops[id]
		if definition.shelf_life_game_minutes > 0.0:
			item.freshness_remaining_game_minutes = definition.shelf_life_game_minutes
		bag.stacks.append(item)
	var result := _session.supplies.inventory.register_inventory(bag)
	assert(result.ok, "动物固定掉落无法登记")


func _age(body: Body) -> void:
	body.entity.kind = &"animal_remains"
	body.entity.display_name = NAMES[_spawns[body.spawn].species] + "残骸"
	if body.boar != null:
		body.boar.show_remains()
	elif body.dog != null:
		body.dog.show_remains()
	else:
		body.deer.show_remains()


func references() -> Array[WorldEntityState]:
	var result: Array[WorldEntityState] = []
	for body: Body in _bodies.values():
		if _id(body.spawn, body.generation) != StringName(body.spawn):
			result.append(body.entity)
	return result


func dog_positions_valid() -> bool:
	for actor: WildDog in dogs:
		if actor.health <= 0.0:
			continue
		var cell := _session.grid.world_to_cell(actor.position)
		if not _session.grid.is_walkable(cell) or _session.grid.space_at(cell) != &"surface":
			return false
	return true


func to_snapshot() -> Dictionary:
	var spawns := {}
	for key: String in _spawns:
		spawns[key] = {"generation": _spawns[key].generation, "due": _spawns[key].due}
	var bodies: Array[Dictionary] = []
	for body: Body in _bodies.values():
		var actor := {}
		if _id(body.spawn, body.generation) != StringName(body.spawn):
			actor = _actor_snapshot(body)
		bodies.append(
			{
				"spawn": body.spawn,
				"generation": body.generation,
				"died_at": body.died_at,
				"actor": actor
			}
		)
	return {"spawns": spawns, "bodies": bodies, "next_poll": _next_poll}


func _actor_snapshot(body: Body) -> Dictionary:
	if body.boar != null:
		return body.boar.to_snapshot()
	if body.dog != null:
		return body.dog.to_snapshot()
	return body.deer.to_snapshot()


func legacy_snapshot() -> Dictionary:
	var result := {"spawns": {}, "bodies": [], "next_poll": 0.0}
	for key: String in _spawns:
		var generation := 0
		var due := 0.0
		if _fixed_boars.has(StringName(key)):
			var entity := _session.world_state.entities.get_entity(StringName(key))
			generation = 1
			var died_at := (
				_session.world_clock.game_minutes
				if entity != null and entity.kind != &"boar"
				else -1.0
			)
			if died_at >= 0.0:
				due = died_at + RENEWAL
			result.bodies.append({"spawn": key, "generation": 1, "died_at": died_at, "actor": {}})
		result.spawns[key] = {"generation": generation, "due": due}
	return result


## Fresh candidate only; the fixed first boar remains canonical in combat.animals.
# gdlint: disable=max-returns
func restore(data: Variant) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_fauna")
	var now := _session.world_clock.game_minutes
	if (
		not data is Dictionary
		or not data.get("spawns") is Dictionary
		or data.spawns.size() != _spawns.size()
		or not data.get("bodies") is Array
		or not SurvivalState.finite_nonnegative(data.get("next_poll"))
		or data.next_poll > now + 5.0000001
	):
		return invalid
	for key: String in _spawns:
		var row: Variant = data.spawns.get(key)
		if (
			not row is Dictionary
			or not ItemStack.finite_number(row.get("generation"))
			or row.generation < 0
			or row.generation != floor(row.generation)
			or row.generation > 9007199254740991
			or (_fixed_boars.has(StringName(key)) and row.generation < 1)
			or not SurvivalState.finite_nonnegative(row.get("due"))
			or row.due > now + RENEWAL
		):
			return invalid
		_spawns[key].generation = int(row.generation)
		_spawns[key].due = row.due
	_bodies.clear()
	var generations: Dictionary[String, Dictionary] = {}
	for row: Variant in data.bodies:
		if (
			not row is Dictionary
			or not row.get("spawn") is String
			or not _spawns.has(row.spawn)
			or not ItemStack.positive_integer(row.get("generation"))
			or row.generation > _spawns[row.spawn].generation
			or not row.get("actor") is Dictionary
			or not ItemStack.finite_number(row.get("died_at"))
			or (row.died_at < 0.0 and row.died_at != -1.0)
			or row.died_at > now
		):
			return invalid
		var key: String = row.spawn
		var generation := int(row.generation)
		var id := _id(key, generation)
		var entity := _session.world_state.entities.get_entity(id)
		if entity == null or _bodies.has(id):
			return invalid
		var living: bool = row.died_at == -1.0
		var live_kind: StringName = KINDS[_spawns[key].species]
		if (
			living
			and (
				_has_live(key) or generation != _spawns[key].generation or entity.kind != live_kind
			)
		):
			return invalid
		if (
			not living
			and (
				entity.kind not in [&"carcass", &"animal_remains"]
				or (entity.kind == &"animal_remains" and now < row.died_at + REMAINS)
			)
		):
			return invalid
		var body := _create(entity, key, generation)
		if id == StringName(key):
			if not row.actor.is_empty():
				return invalid
		else:
			var result := _restore_actor(body, row.actor)
			if not result.ok:
				return invalid
			var alive := (
				body.boar.health > 0.0
				if body.boar != null
				else (body.dog.health > 0.0 if body.dog != null else body.deer.health > 0.0)
			)
			if alive != living:
				return invalid
		body.died_at = row.died_at
		if not living and now >= body.died_at + REMAINS:
			_age(body)
		if not generations.has(key):
			generations[key] = {}
		generations[key][generation] = body.died_at
	for key: String in _spawns:
		var spawn: Spawn = _spawns[key]
		var deaths: Dictionary = generations.get(key, {})
		if deaths.size() != spawn.generation:
			return invalid
		var died_at: float = deaths.get(spawn.generation, -1.0)
		if died_at < 0.0:
			died_at = deaths.get(spawn.generation - 1, -1.0)
		# JSON round-tripping can change the sum by a few double-precision ULPs.
		if absf(spawn.due - (died_at + RENEWAL if died_at >= 0.0 else 0.0)) > 0.000000001:
			return invalid
	_next_poll = data.next_poll
	for pack: Array in _packs.values():
		var started := 0
		for key: String in pack:
			started += int(_spawns[key].generation > 0)
		if started != 0 and started != pack.size():
			return invalid
	return OperationResult.success()


func _restore_actor(body: Body, data: Dictionary) -> OperationResult:
	if body.boar != null:
		return body.boar.restore(data, _session.world_state)
	if body.dog != null:
		return body.dog.restore(data, _session.world_state)
	return body.deer.restore(data, _session.world_state)

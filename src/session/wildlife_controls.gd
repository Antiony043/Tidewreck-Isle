class_name WildlifeControls
extends Node2D

const RESPAWN_MINUTES := 5760.0
const REMAINS_MINUTES := 2880.0
const SAVE_TIME_EPSILON := 0.000000001
var listeners: Array[MarshListener] = []
var callers: Array[EchoCaller] = []
var wardens: Array[CaveWarden] = []
var fauna: FaunaControls
var humans: HumanControls
var camp_events: CampEvents
var _session: GameSession
var _spawns: Dictionary[String, Spawn] = {}
var _bodies: Dictionary[StringName, Body] = {}
var _next_poll := 0.0


class Spawn:
	extends RefCounted
	var generation := 0
	var due := 0.0
	var cell: Vector2i
	var species: StringName
	var once := false


class Body:
	extends RefCounted
	var actor: Node2D
	var spawn: String
	var generation: int
	var died_at := -1.0


func attach(session: GameSession) -> OperationResult:
	_session = session
	for group: Array in [
		[session.island_layout.listener_spawns, &"e_listener"],
		[session.island_layout.caller_spawns, &"e_caller"],
		[session.island_layout.warden_spawns, &"e_warden"]
	]:
		if (
			not group[0].is_empty()
			and not session.definitions.get_definition(group[1]) is EnemyDefinition
		):
			return OperationResult.failure(&"unknown_definition")
		for key: String in group[0]:
			var cell: Vector2i = group[0][key]
			if (
				key.is_empty()
				or key.validate_node_name() != key
				or _spawns.has(key)
				or not session.grid.is_walkable(cell)
			):
				return OperationResult.failure(&"invalid_unknown_spawn")
			var spawn := Spawn.new()
			spawn.cell = cell
			spawn.species = group[1]
			spawn.once = group[1] == &"e_warden"
			if spawn.once and (group[0].size() != 1 or cell != CaveWarden.HOME_CELL):
				return OperationResult.failure(&"invalid_warden_spawn")
			_spawns[key] = spawn
	session.combat.listeners = listeners
	session.combat.callers = callers
	session.combat.wardens = wardens
	session.combat.lights = session.facilities.lights
	session.supplies.searched.connect(_read_warden_record)
	fauna = FaunaControls.new()
	add_child(fauna)
	var result := fauna.attach(session, self)
	if not result.ok:
		return result
	humans = HumanControls.new()
	add_child(humans)
	result = humans.attach(session, self)
	if result.ok:
		camp_events = CampEvents.new()
		add_child(camp_events)
		camp_events.attach(session)
	return result


func advance() -> void:
	fauna.advance()
	humans.advance()
	camp_events.advance_live()
	var now := _session.world_clock.game_minutes
	var night := not _session.weather.is_daylight(now)
	for body: Body in _bodies.values():
		if body.actor is MarshListener:
			body.actor.awake = night or _inside_cave(body.actor.position)
		if body.died_at >= 0.0 and now >= body.died_at + REMAINS_MINUTES:
			body.actor.show_remains()
	if now < _next_poll:
		return
	_next_poll = now + 5.0
	for key: String in _spawns:
		var spawn: Spawn = _spawns[key]
		if (
			now < spawn.due
			or _has_live(key)
			or _population() >= 56
			or (spawn.once and spawn.generation > 0)
		):
			continue
		var at := _session.grid.cell_to_world(spawn.cell)
		if not night and not _inside_cave(at):
			continue
		if not _can_spawn(at):
			continue
		spawn.generation += 1
		var entity := WorldEntityState.new()
		entity.instance_id = StringName("wild_%s_%d" % [key, spawn.generation])
		entity.kind = {&"e_listener": &"listener", &"e_caller": &"caller", &"e_warden": &"warden"}[
			spawn.species
		]
		entity.display_name = {&"e_listener": "听行者", &"e_caller": "鸣囊者", &"e_warden": "巢卫"}[
			spawn.species
		]
		entity.position = at
		var result := _session.world_state.entities.register(entity)
		assert(result.ok, "未知生物实例身份冲突：%s" % entity.instance_id)
		_create(entity, key, spawn.generation)


func positions_valid() -> bool:
	if not humans.positions_valid() or not fauna.dog_positions_valid():
		return false
	for actor: EchoCaller in callers:
		if (
			actor.health > 0.0
			and not _session.grid.is_walkable(_session.grid.world_to_cell(actor.position))
		):
			return false
	for actor: CaveWarden in wardens:
		if (
			actor.health > 0.0
			and not _session.grid.is_walkable(_session.grid.world_to_cell(actor.position))
		):
			return false
	return true


func _inside_cave(at: Vector2) -> bool:
	return _session.grid.space_at(_session.grid.world_to_cell(at)) != &"surface"


func _has_live(key: String) -> bool:
	for body: Body in _bodies.values():
		if body.spawn == key and body.actor.health > 0.0:
			return true
	return false


func _population() -> int:
	var count := 0
	for actor: MarshListener in listeners:
		count += int(actor.health > 0.0)
	for actor: EchoCaller in callers:
		count += int(actor.health > 0.0)
	for actor: CaveWarden in wardens:
		count += int(actor.health > 0.0)
	for actor: ForestBoar in _session.combat.boars:
		count += int(actor.health > 0.0)
	for actor: ForestDeer in fauna.deer:
		count += int(actor.health > 0.0)
	for actor: WildDog in fauna.dogs:
		count += int(actor.health > 0.0)
	for actor: BayRaider in _session.bay.raiders:
		count += int(actor.health > 0.0 and actor.visible)
	for actor: HumanScavenger in humans.actors:
		count += int(actor.health > 0.0)
	return count


func _can_spawn(at: Vector2) -> bool:
	if (
		at.distance_to(_session.player.position) <= 24.0 * WorldGrid.CELL_SIZE
		or not _session.grid.is_walkable(_session.grid.world_to_cell(at))
	):
		return false
	var camera: Camera2D = _session.player.get_node("Camera2D")
	var screen_size := _session._viewport.get_visible_rect().size / camera.zoom
	var screen := Rect2(camera.global_position - screen_size * 0.5, screen_size).grow(24.0)
	if screen.has_point(at):
		return false
	for facility: BuildingState in _session.buildings.facilities.values():
		if facility.health <= 0.0:
			continue
		var definition: BuildingDefinition = _session.definitions.get_definition(
			facility.definition_id
		)
		var footprint := PlacementRules.footprint(definition, facility.origin, facility.facing)
		var area := Rect2(Vector2(footprint.position * 16), Vector2(footprint.size * 16))
		if at.distance_to(at.clamp(area.position, area.end)) <= 16.0 * WorldGrid.CELL_SIZE:
			return false
	return true


func _create(entity: WorldEntityState, key: String, generation: int) -> Body:
	var body := Body.new()
	body.spawn = key
	body.generation = generation
	var spawn: Spawn = _spawns[key]
	match spawn.species:
		&"e_listener":
			body.actor = MarshListener.new()
			body.actor.struck_player.connect(_session.combat.receive_listener_hit)
			listeners.append(body.actor)
		&"e_caller":
			body.actor = EchoCaller.new()
			body.actor.called.connect(_call_unknowns)
			body.actor.melee_strike.connect(_session.combat.receive_unknown_hit)
			body.actor.structure_strike.connect(_damage_structure)
			body.actor.trees = _session.world_state.entities.get_all().filter(
				func(entity: WorldEntityState) -> bool: return entity.kind == &"tree"
			)
			body.actor.obstacles = _session.combat.obstacles
			callers.append(body.actor)
		&"e_warden":
			body.actor = CaveWarden.new()
			body.actor.heavy_strike.connect(_session.combat.receive_unknown_hit)
			wardens.append(body.actor)
	body.actor.name = String(entity.instance_id)
	var definition: EnemyDefinition = _session.definitions.get_definition(spawn.species)
	if body.actor is CaveWarden:
		body.actor.setup(entity, definition, _session.buildings.rules.navigation)
	else:
		body.actor.setup(
			entity,
			definition,
			_session.buildings.rules.navigation,
			_session.grid.cell_to_world(spawn.cell)
		)
	if body.actor is MarshListener:
		body.actor.awake = (
			_inside_cave(entity.position)
			or not _session.weather.is_daylight(_session.world_clock.game_minutes)
		)
	body.actor.died.connect(_leave_remains)
	add_child(body.actor)
	_bodies[entity.instance_id] = body
	return body


func _leave_remains(actor: Node2D) -> void:
	var body: Body = _bodies[actor.entity.instance_id]
	body.died_at = _session.world_clock.game_minutes
	var spawn: Spawn = _spawns[body.spawn]
	spawn.due = 0.0 if spawn.once else body.died_at + RESPAWN_MINUTES
	var bag := InventoryState.new()
	bag.container_id = actor.entity.instance_id
	bag.soft_weight_limit_kg = 0.0
	for id: StringName in actor.definition.drops:
		var stack := ItemStack.new()
		stack.instance_id = StringName("%s_%s" % [bag.container_id, id])
		stack.definition_id = id
		stack.quantity = actor.definition.drops[id]
		bag.stacks.append(stack)
	var result := _session.supplies.inventory.register_inventory(bag)
	assert(result.ok, "未知生物固定掉落无法登记：%s" % actor.entity.instance_id)


func references() -> Array[WorldEntityState]:
	var entities: Array[WorldEntityState] = []
	for body: Body in _bodies.values():
		entities.append(body.actor.entity)
	entities.append_array(fauna.references())
	entities.append_array(humans.references())
	return entities


func to_snapshot() -> Dictionary:
	var spawns := {}
	for key: String in _spawns:
		spawns[key] = {"generation": _spawns[key].generation, "due": _spawns[key].due}
	var bodies: Array[Dictionary] = []
	for body: Body in _bodies.values():
		bodies.append(
			{
				"spawn": body.spawn,
				"generation": body.generation,
				"died_at": body.died_at,
				"actor": body.actor.to_snapshot()
			}
		)
	return {
		"spawns": spawns, "bodies": bodies, "next_poll": _next_poll, "fauna": fauna.to_snapshot()
	}


## Called only while restoring an uninstalled candidate session, before geometry is rebuilt.
# Keep one save boundary with direct rejection rather than splitting checks to count returns.
# gdlint: disable=max-returns
func restore(
	data: Variant, version := SaveRepository.CONTENT_VERSION, human_data: Variant = null
) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_wildlife")
	if version < 35 and data is Dictionary and data.get("spawns") is Dictionary:
		data = data.duplicate(true)
		for key: String in _spawns:
			if _spawns[key].species != &"e_listener" and not data.spawns.has(key):
				data.spawns[key] = {"generation": 0, "due": 0.0}
	if (
		not data is Dictionary
		or not data.get("spawns") is Dictionary
		or data.spawns.size() != _spawns.size()
		or not data.get("bodies") is Array
		or not SurvivalState.finite_nonnegative(data.get("next_poll"))
		or data.next_poll > _session.world_clock.game_minutes + 5.0000001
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
			or (_spawns[key].once and row.generation > 1)
			or not SurvivalState.finite_nonnegative(row.get("due"))
			or row.due > _session.world_clock.game_minutes + RESPAWN_MINUTES + SAVE_TIME_EPSILON
		):
			return invalid
		_spawns[key].generation = int(row.generation)
		_spawns[key].due = row.due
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
			or row.died_at < -1.0
			or row.died_at > _session.world_clock.game_minutes
		):
			return invalid
		var key: String = row.spawn
		var id := StringName("wild_%s_%d" % [key, int(row.generation)])
		var entity := _session.world_state.entities.get_entity(id)
		if entity == null or _bodies.has(id):
			return invalid
		if row.died_at == -1.0:
			if _has_live(key) or row.generation != _spawns[key].generation:
				return invalid
		elif row.died_at < 0.0:
			return invalid
		var body := _create(entity, key, int(row.generation))
		var result: OperationResult = body.actor.restore(row.actor)
		if not result.ok or (body.actor.health > 0.0) != (row.died_at == -1.0):
			return invalid
		body.died_at = row.died_at
		if (
			body.died_at >= 0.0
			and _session.world_clock.game_minutes >= body.died_at + REMAINS_MINUTES
		):
			body.actor.show_remains()
		if not generations.has(key):
			generations[key] = {}
		generations[key][int(row.generation)] = body.died_at
	for key: String in _spawns:
		var spawn: Spawn = _spawns[key]
		var deaths: Dictionary = generations.get(key, {})
		if deaths.size() != spawn.generation:
			return invalid
		var last_death: float = deaths.get(spawn.generation, -1.0)
		if last_death == -1.0:
			last_death = deaths.get(spawn.generation - 1, -1.0)
		var expected := (
			last_death + RESPAWN_MINUTES if last_death >= 0.0 and not spawn.once else 0.0
		)
		if absf(spawn.due - expected) > SAVE_TIME_EPSILON:
			return invalid
	_next_poll = data.next_poll
	var result := fauna.restore(fauna.legacy_snapshot() if version < 23 else data.get("fauna"))
	return humans.restore(human_data) if result.ok else result


func _call_unknowns(caller: EchoCaller, at: Vector2, radius_m: float) -> void:
	for body: Body in _bodies.values():
		var actor := body.actor
		if (
			actor == caller
			or actor.health <= 0.0
			or not _session.combat._same_space(at, actor.position)
			or actor.position.distance_to(at) > radius_m * WorldGrid.CELL_SIZE
		):
			continue
		_session.combat.ecology.flush(actor)
		actor.hear_noise(at, radius_m)


func _damage_structure(_actor: EchoCaller, id: StringName, damage: float) -> void:
	_session.buildings.damage(id, damage)


func _read_warden_record(id: StringName) -> void:
	var body: Body = _bodies.get(id)
	if (
		body != null
		and body.actor is CaveWarden
		and body.died_at >= 0.0
		and &"note_z06_b" not in _session.expedition.read_notes
	):
		_session.expedition.read_note(&"note_z06_b")
		_session._on_supply_feedback(InputHints.text("巢卫遗骸夹着一页《停机指令》，已收入日记。按 {journal} 查看。"))

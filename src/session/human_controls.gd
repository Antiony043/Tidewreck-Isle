class_name HumanControls
extends Node2D

signal feedback(text: String)

const REINFORCE_MINUTES := 7200.0
const WARNING_LEAD_MINUTES := 240.0
const REMAINS_MINUTES := 2880.0
const SAVE_TIME_EPSILON := 0.000000001
var actors: Array[HumanScavenger] = []
var _session: GameSession
var _owner: WildlifeControls
var _definitions: Dictionary[String, Dictionary] = {}
var _outposts: Dictionary[String, Dictionary] = {}
var _bodies: Dictionary[StringName, Body] = {}
var _trees: Array[WorldEntityState] = []
var _warning_labels: Dictionary[String, Label] = {}
var _next_poll := 0.0


static func upgrade_snapshot(session: GameSession, data: Dictionary, version: int) -> bool:
	if version < 30 and not CaveControls.upgrade_snapshot(session, data):
		return false
	data["humans"] = session._wildlife.humans.to_snapshot()
	return true


class Body:
	extends RefCounted
	var actor: HumanScavenger
	var outpost: String
	var slot: String
	var generation: int
	var died_at := -1.0
	var loot_choice: StringName = &""


func attach(session: GameSession, owner: WildlifeControls) -> OperationResult:
	_session = session
	_owner = owner
	z_index = 3
	_bind_trees()
	for point: Dictionary in session.island_layout.human_outposts:
		var valid := _validate_outpost(point)
		if not valid.ok:
			return valid
		_definitions[point.id] = point
		_outposts[point.id] = {
			"generation": 0, "cleared_at": -1.0, "reinforce_at": -1.0, "warned": false
		}
		var label := Label.new()
		label.position = session.grid.cell_to_world(point.reinforcement) + Vector2(-96, -100)
		label.text = point.name + "方向有新烟迹"
		label.add_theme_font_size_override("font_size", 12)
		label.add_theme_constant_override("outline_size", 3)
		label.add_theme_color_override("font_outline_color", Color("202827"))
		label.hide()
		add_child(label)
		_warning_labels[point.id] = label
	session.combat.humans = actors
	feedback.connect(session._on_supply_feedback)
	return OperationResult.success()


func _validate_outpost(point: Dictionary) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_human_outpost")
	if (
		not ItemStack.valid_id(point.get("id"))
		or _definitions.has(point.id)
		or not point.get("name") is String
		or not point.get("reinforcement") is Vector2i
		or not point.get("slots") is Array
		or point.slots.is_empty()
	):
		return invalid
	if not _surface_floor(point.reinforcement):
		return invalid
	var seen := {}
	for slot: Variant in point.slots:
		if (
			not slot is Dictionary
			or not ItemStack.valid_id(slot.get("id"))
			or seen.has(slot.id)
			or not slot.get("species") is String
			or not slot.get("home") is Vector2i
			or not _session.definitions.get_definition(StringName(slot.species)) is EnemyDefinition
		):
			return invalid
		if not _surface_floor(slot.home):
			return invalid
		seen[slot.id] = true
	return OperationResult.success()


func _surface_floor(cell: Vector2i) -> bool:
	return _session.grid.is_walkable(cell) and _session.grid.space_at(cell) == &"surface"


func _bind_trees() -> void:
	_trees.clear()
	for entity: WorldEntityState in _session.world_state.entities.get_all():
		if entity.kind == &"tree":
			_trees.append(entity)


func advance() -> void:
	var now := _session.world_clock.game_minutes
	for body: Body in _bodies.values():
		if body.died_at >= 0.0 and now >= body.died_at + REMAINS_MINUTES:
			body.actor.show_remains()
	if now < _next_poll:
		return
	_next_poll = now + 5.0
	for id: String in _outposts:
		var state: Dictionary = _outposts[id]
		var point: Dictionary = _definitions[id]
		if state.generation > 0:
			if state.cleared_at < 0.0:
				continue
			if not state.warned and now >= state.reinforce_at - WARNING_LEAD_MINUTES:
				state.warned = true
				_warning_labels[id].show()
				feedback.emit(point.name + "方向出现了新烟迹，海边巡队正在靠近。")
				queue_redraw()
			if now < state.reinforce_at:
				continue
		if (
			_owner._population() + point.slots.size() > 56
			or not _can_arrive(point, state.generation == 0)
		):
			continue
		state.generation += 1
		var initial: bool = state.generation == 1
		for slot: Dictionary in point.slots:
			var entity := WorldEntityState.new()
			entity.instance_id = _id(id, state.generation, slot.id)
			entity.kind = &"human"
			entity.display_name = (
				_session.definitions.get_definition(StringName(slot.species)).resource_name
			)
			entity.position = _session.grid.cell_to_world(
				slot.home if initial else point.reinforcement
			)
			var registered := _session.world_state.entities.register(entity)
			assert(registered.ok, "人类实例身份冲突")
			_create(entity, id, state.generation, slot)
		state.cleared_at = -1.0
		state.reinforce_at = -1.0
		state.warned = false
		_warning_labels[id].hide()
		queue_redraw()


func _can_arrive(point: Dictionary, initial: bool) -> bool:
	var navigation := _session.buildings.rules.navigation
	for slot: Dictionary in point.slots:
		var cell: Vector2i = slot.home
		var at := _session.grid.cell_to_world(cell)
		if not _surface_floor(cell) or navigation.trunk_at(at, _trees):
			return false
		if initial:
			if not _owner._can_spawn(at):
				return false
		elif navigation.get_path(point.reinforcement, cell).is_empty():
			return false
	var entry := _session.grid.cell_to_world(point.reinforcement)
	return initial or (_owner._can_spawn(entry) and not navigation.trunk_at(entry, _trees))


func _id(outpost: String, generation: int, slot: String) -> StringName:
	return StringName("human_%s_%d_%s" % [outpost, generation, slot])


func _create(
	entity: WorldEntityState,
	outpost: String,
	generation: int,
	slot: Dictionary,
	recorded_loot: StringName = &""
) -> Body:
	var body := Body.new()
	body.outpost = outpost
	body.generation = generation
	body.slot = slot.id
	body.loot_choice = recorded_loot
	if slot.species == "e_scavenger" and recorded_loot == &"":
		var rng := RandomNumberGenerator.new()
		rng.seed = _session.weather_seed ^ String(entity.instance_id).hash()
		body.loot_choice = &"biscuit" if rng.randi_range(0, 1) == 0 else &"bandage"
	body.actor = HumanScavenger.new()
	body.actor.name = entity.instance_id
	body.actor.trees = _trees
	body.actor.obstacles = _session.combat.obstacles
	add_child(body.actor)
	body.actor.setup(
		entity,
		_session.definitions.get_definition(StringName(slot.species)),
		_session.buildings.rules.navigation,
		_session.grid.cell_to_world(slot.home)
	)
	body.actor.died.connect(_leave_corpse)
	body.actor.melee_strike.connect(_session.combat.receive_human_hit)
	body.actor.arrow_released.connect(_session.combat.hostile_arrows.release)
	body.actor.structure_strike.connect(_damage_structure)
	body.actor.warned.connect(
		func(_actor: HumanScavenger, text: String) -> void: feedback.emit(text)
	)
	actors.append(body.actor)
	_bodies[entity.instance_id] = body
	return body


func _leave_corpse(actor: HumanScavenger) -> void:
	var body: Body = _bodies[actor.entity.instance_id]
	if body.died_at >= 0.0:
		return
	body.died_at = _session.world_clock.game_minutes
	var bag := InventoryState.new()
	bag.container_id = actor.entity.instance_id
	bag.soft_weight_limit_kg = 0.0
	var drops: Dictionary = actor.definition.drops.duplicate()
	if body.loot_choice != &"":
		drops[body.loot_choice] = 1
	for id: StringName in drops:
		var stack := ItemStack.new()
		stack.instance_id = StringName("%s_%s" % [bag.container_id, id])
		stack.definition_id = id
		stack.quantity = drops[id]
		bag.stacks.append(stack)
	var registered := _session.supplies.inventory.register_inventory(bag)
	assert(registered.ok, "人类固定掉落无法登记")
	var alive := false
	for other: Body in _bodies.values():
		alive = alive or (other.outpost == body.outpost and other.actor.health > 0.0)
	if not alive:
		var state: Dictionary = _outposts[body.outpost]
		state.cleared_at = body.died_at
		state.reinforce_at = body.died_at + REINFORCE_MINUTES
		state.warned = false


func _damage_structure(actor: HumanScavenger, id: StringName, damage: float) -> void:
	if _owner.camp_events.structure_damage_allowed(actor):
		_session.buildings.damage(id, damage)


func camp_members(id: StringName) -> Array[HumanScavenger]:
	var group: Array[HumanScavenger] = []
	var source: Body = _bodies.get(id)
	if source != null:
		for body: Body in _bodies.values():
			if body.outpost == source.outpost and body.generation == source.generation:
				group.append(body.actor)
	return group


func references() -> Array[WorldEntityState]:
	var result: Array[WorldEntityState] = []
	for actor: HumanScavenger in actors:
		result.append(actor.entity)
	return result


func to_snapshot() -> Dictionary:
	var bodies: Array[Dictionary] = []
	for body: Body in _bodies.values():
		bodies.append(
			{
				"outpost": body.outpost,
				"slot": body.slot,
				"generation": body.generation,
				"died_at": body.died_at,
				"loot_choice": String(body.loot_choice),
				"actor": body.actor.to_snapshot()
			}
		)
	return {
		"outposts": _outposts.duplicate(true),
		"bodies": bodies,
		"next_poll": _next_poll,
		"arrows": _session.combat.hostile_arrows.to_snapshot()
	}


func _slot(outpost: String, id: String) -> Dictionary:
	for slot: Dictionary in _definitions[outpost].slots:
		if slot.id == id:
			return slot
	return {}


## Restore is only called on the uninstalled candidate, after inventories and world identities.
# gdlint: disable=max-returns
func restore(data: Variant) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_humans")
	var now := _session.world_clock.game_minutes
	_bind_trees()
	if (
		not data is Dictionary
		or not data.get("outposts") is Dictionary
		or data.outposts.size() != _definitions.size()
		or not data.get("bodies") is Array
		or not SurvivalState.finite_nonnegative(data.get("next_poll"))
		or data.next_poll > now + 5.0000001
	):
		return invalid
	for id: String in _definitions:
		var row: Variant = data.outposts.get(id)
		if (
			not row is Dictionary
			or not SurvivalState.finite_nonnegative(row.get("generation"))
			or row.generation != floor(row.generation)
			or row.generation > data.bodies.size()
			or not ItemStack.finite_number(row.get("cleared_at"))
			or (row.cleared_at != -1.0 and (row.cleared_at < 0.0 or row.cleared_at > now))
			or not ItemStack.finite_number(row.get("reinforce_at"))
			or (
				row.reinforce_at != -1.0
				and (
					row.reinforce_at < 0.0
					or row.reinforce_at > now + REINFORCE_MINUTES + SAVE_TIME_EPSILON
				)
			)
			or not row.get("warned") is bool
		):
			return invalid
		_outposts[id] = {
			"generation": int(row.generation),
			"cleared_at": float(row.cleared_at),
			"reinforce_at": float(row.reinforce_at),
			"warned": row.warned
		}
	var groups: Dictionary[String, Dictionary] = {}
	for row: Variant in data.bodies:
		if (
			not row is Dictionary
			or not row.get("outpost") is String
			or not _definitions.has(row.outpost)
			or not row.get("slot") is String
			or not ItemStack.positive_integer(row.get("generation"))
			or row.generation > _outposts[row.outpost].generation
			or not ItemStack.finite_number(row.get("died_at"))
			or (row.died_at != -1.0 and (row.died_at < 0.0 or row.died_at > now))
			or not row.get("loot_choice") is String
			or not row.get("actor") is Dictionary
		):
			return invalid
		var slot := _slot(row.outpost, row.slot)
		if slot.is_empty():
			return invalid
		if (
			(slot.species == "e_scavenger" and row.loot_choice not in ["biscuit", "bandage"])
			or (slot.species != "e_scavenger" and row.loot_choice != "")
		):
			return invalid
		var id := _id(row.outpost, int(row.generation), row.slot)
		var entity := _session.world_state.entities.get_entity(id)
		var alive: bool = row.died_at == -1.0
		if (
			entity == null
			or _bodies.has(id)
			or entity.kind != (&"human" if alive else &"container")
		):
			return invalid
		var body := _create(
			entity, row.outpost, int(row.generation), slot, StringName(row.loot_choice)
		)
		var result := body.actor.restore(row.actor)
		if not result.ok or (body.actor.health > 0.0) != alive:
			return invalid
		body.died_at = row.died_at
		if not alive and now >= body.died_at + REMAINS_MINUTES:
			body.actor.show_remains()
		if not groups.has(row.outpost):
			groups[row.outpost] = {}
		var generation := int(row.generation)
		if not groups[row.outpost].has(generation):
			groups[row.outpost][generation] = {"count": 0, "alive": 0, "last_death": -1.0}
		var group: Dictionary = groups[row.outpost][generation]
		group.count += 1
		group.alive += int(alive)
		group.last_death = maxf(group.last_death, body.died_at)
	for id: String in _outposts:
		var state: Dictionary = _outposts[id]
		var generations: Dictionary = groups.get(id, {})
		if generations.size() != state.generation:
			return invalid
		for generation: int in generations:
			var group: Dictionary = generations[generation]
			if (
				group.count != _definitions[id].slots.size()
				or (generation < state.generation and group.alive > 0)
			):
				return invalid
		var latest: Dictionary = generations.get(state.generation, {"alive": 1, "last_death": -1.0})
		if latest.alive > 0:
			if state.cleared_at != -1.0 or state.reinforce_at != -1.0 or state.warned:
				return invalid
		elif (
			absf(state.cleared_at - latest.last_death) > SAVE_TIME_EPSILON
			or (
				absf(state.reinforce_at - (latest.last_death + REINFORCE_MINUTES))
				> SAVE_TIME_EPSILON
			)
			or (
				state.warned and now < state.reinforce_at - WARNING_LEAD_MINUTES - SAVE_TIME_EPSILON
			)
		):
			return invalid
		_warning_labels[id].visible = state.warned
	_next_poll = data.next_poll
	queue_redraw()
	return _session.combat.hostile_arrows.restore(data.get("arrows"))


func positions_valid() -> bool:
	for actor: HumanScavenger in actors:
		if not _surface_floor(_session.grid.world_to_cell(actor.position)):
			return false
	return true


func _draw() -> void:
	if _session == null:
		return
	for id: String in _outposts:
		if not _outposts[id].warned:
			continue
		var at := _session.grid.cell_to_world(_definitions[id].reinforcement)
		for puff: int in 4:
			draw_rect(
				Rect2(
					at + Vector2(-5 + (puff % 2) * 4, -20 - puff * 16), Vector2(12 + puff * 4, 14)
				),
				Color(0.38, 0.43, 0.41, 0.72 - puff * 0.13)
			)

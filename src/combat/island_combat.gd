class_name IslandCombat
extends Node2D

signal feedback(text: String)

const RATTLE := preload("res://assets/audio/tin_decoy.wav")
const OBSERVATIONS := {
	&"deer": "林鹿听见脚步会逃跑，不会主动攻击。潜行和远射可用于狩猎。",
	&"boar": "岩背野猪低头蓄力时，往侧面躲。",
	&"listener": "它看不远，却能听见细小动静；亮火可阻止接近，受击后会短时冲入。",
	&"caller": "鸣囊鼓胀时将发出叫声，只会引来附近已有的未知生物；留意1.5秒预警。",
	&"warden": "胸腔亮起后会朝原位置扑进，重击无法格挡；侧移或退出北侧岔室。",
	&"dog": "野犬低吼后会朝原位置扑咬，侧移或利用遮挡；受重伤会撤回群落。"
}

var boars: Array[ForestBoar] = []
var deer: Array[ForestDeer] = []
var raiders: Array[BayRaider] = []
var listeners: Array[MarshListener] = []
var callers: Array[EchoCaller] = []
var wardens: Array[CaveWarden] = []
var humans: Array[HumanScavenger] = []
var dogs: Array[WildDog] = []
var lights: Dictionary[StringName, Vector2] = {}
var ranged := BowCombat.new()
var hostile_arrows := HostileArrows.new()
var bay: BaySignal
var ecology := EcologySchedule.new(self)
var obstacles: Dictionary[StringName, Array] = {}
var decoys: Array[Dictionary] = []
var swing_left := 0.0
var aim := Vector2.RIGHT
var guarding := false
var _rattle := AudioStreamPlayer.new()
var _spent_hit := false
var _weapon: StringName
var _inventory: InventoryService
var _injuries: InjuryService
var _world: WorldState
var _nav: NavigationService
var _buildings: BuildingService
var _player: PlayerController
var _hit_grace := 0.0
var _fixed_boars: Array[ForestBoar] = []
var _recovery := 0.45
var _reach_px := 18.0
var _waiting_cells: Dictionary[StringName, Vector2i] = {}
var _waiting_origin := Vector2i.MAX
var _waiting_offsets: Array[Vector2i] = []


func setup(
	player: PlayerController,
	inventory: InventoryService,
	injuries: InjuryService,
	world: WorldState,
	buildings: BuildingService
) -> void:
	_player = player
	_inventory = inventory
	_injuries = injuries
	_world = world
	_buildings = buildings
	_nav = buildings.rules.navigation
	buildings.placed.connect(_refresh_obstacles)
	buildings.destroyed.connect(_refresh_obstacles)
	buildings.removed.connect(_refresh_obstacles)
	_refresh_obstacles(null)
	for radius: int in [3, 4]:
		for edge: int in range(-radius, radius + 1):
			for cell: Vector2i in [
				Vector2i(radius, edge),
				Vector2i(-radius, edge),
				Vector2i(edge, radius),
				Vector2i(edge, -radius)
			]:
				if cell not in _waiting_offsets:
					_waiting_offsets.append(cell)
	add_child(ranged)
	ranged.setup(self)
	add_child(hostile_arrows)
	hostile_arrows.setup(self)
	_rattle.stream = RATTLE
	add_child(_rattle)
	z_index = 4
	for entity: WorldEntityState in world.entities.get_all():
		if entity.kind != &"boar":
			continue
		var boar := ForestBoar.new()
		boar.name = "ForestBoar" if boars.is_empty() else String(entity.instance_id)
		boar.setup(entity, inventory._registry.get_definition(&"e_boar"), _nav, world)
		get_parent().add_child(boar)
		boar.died.connect(_leave_carcass)
		boar.charged_player.connect(_charge_hit)
		boar.warned.connect(func() -> void: feedback.emit("听见野猪低吼，侧移躲开冲撞。"))
		boars.append(boar)
		_fixed_boars.append(boar)


func _refresh_obstacles(_changed: BuildingState) -> void:
	obstacles.clear()
	_waiting_cells.clear()
	for building: BuildingState in _buildings.facilities.values():
		if building.health <= 0.0:
			continue
		var definition: BuildingDefinition = _inventory._registry.get_definition(
			building.definition_id
		)
		var rectangles: Array[Rect2] = []
		for cell: Vector2i in PlacementRules.solid_cells(
			definition, building.origin, building.facing
		):
			rectangles.append(Rect2(Vector2(cell * 16), Vector2(16, 16)))
		obstacles[building.instance_id] = rectangles


func start_swing(id: StringName, target: Vector2) -> OperationResult:
	var stack := _inventory.get_item(&"pack", id)
	if stack == null or stack.durability < 1 or _inventory.available_quantity(&"pack", id) == 0:
		return OperationResult.failure(&"tool_unusable")
	var weapon: ItemDefinition = _inventory._registry.get_definition(stack.definition_id)
	if weapon.melee_damage <= 0 or swing_left > 0.000001 or guarding:
		return OperationResult.failure(&"not_ready")
	if _injuries.state.stamina < weapon.melee_stamina:
		return OperationResult.failure(&"no_stamina")
	_injuries.state.stamina -= weapon.melee_stamina
	_injuries.state.stamina_idle_seconds = 0.0
	aim = _player.position.direction_to(target)
	if aim == Vector2.ZERO:
		aim = Vector2.RIGHT
	_weapon = id
	_spent_hit = false
	_recovery = weapon.melee_recovery_seconds
	_reach_px = weapon.melee_reach_m * WorldGrid.CELL_SIZE
	swing_left = weapon.melee_windup_seconds + 0.1 + _recovery
	queue_redraw()
	return OperationResult.success()


func advance(
	seconds: float,
	night: bool,
	held: StringName,
	patrol_seconds := 0.0,
	game_minutes := 0.0,
	scent_minutes_at_start := -1.0
) -> void:
	ecology.night = night
	if guarding:
		guarding = _injuries.state.stamina > 0 and held == _weapon
		queue_redraw()
	for i: int in range(decoys.size() - 1, -1, -1):
		var d := decoys[i]
		var previous := ceili(d.left)
		d.left = maxf(0.0, d.left - seconds)
		if ceili(d.left) != previous and d.left > 0:
			hear(d.at, 24)
			if _player.position.distance_to(d.at) <= 24 * WorldGrid.CELL_SIZE:
				_rattle.stream = RATTLE
				_rattle.play()
		if d.left <= 0:
			decoys.remove_at(i)
		queue_redraw()
	var left := seconds
	var scent_left: float = (
		_injuries.state.scent_minutes if scent_minutes_at_start < 0.0 else scent_minutes_at_start
	)
	var minutes_per_second: float = game_minutes / seconds if seconds > 0.0 else 0.0
	while left > 0.000001:
		var active := (
			swing_left > 0.0 or not ranged.shots.is_empty() or not hostile_arrows.shots.is_empty()
		)
		var step := (
			minf(left, 0.05) if active or not humans.is_empty() or patrol_seconds > 0 else left
		)
		var scent_boundary := (
			scent_left / minutes_per_second
			if scent_left > 0.0 and minutes_per_second > 0.0
			else INF
		)
		step = minf(step, scent_boundary)
		var scent_radius := 3.0 if scent_left > 0.0 else 6.0
		_hit_grace = maxf(0, _hit_grace - step)
		if _hit_grace < 0.000000001:
			_hit_grace = 0.0
		refresh_engagements()
		if patrol_seconds > 0.0 and not player_down():
			var fraction := step / seconds
			bay.advance(patrol_seconds * fraction, game_minutes * fraction)
		var actors := ecology.actors()
		for id: StringName in actors:
			var actor: Node2D = actors[id]
			if actor is BayRaider:
				continue
			var elapsed := ecology.elapsed(id, step)
			ecology.advance_actor(actor, elapsed[0], true)
			if elapsed[0] > 0.0 or elapsed[1] > 0.0:
				ecology.sample_player_cues(actor, scent_radius)
			ecology.advance_actor(actor, elapsed[1], false)
			if elapsed[1] > 0.0:
				ecology.sample_player_cues(actor, scent_radius, false)
		scent_left = (
			0.0 if step == scent_boundary else maxf(0.0, scent_left - step * minutes_per_second)
		)
		ranged.advance(step, held)
		hostile_arrows.advance(step)
		if swing_left > 0:
			swing_left = maxf(0, swing_left - step)
			if (
				not _spent_hit
				and held == _weapon
				and swing_left <= _recovery + 0.100001
				and swing_left >= _recovery - 0.000001
			):
				_strike()
			queue_redraw()
		left -= step


func refresh_engagements() -> void:
	ecology.refresh()
	var rows: Array[Dictionary] = []
	var active: Array[StringName] = [&"chase", &"warning", &"charge", &"pounce", &"recover"]
	for actor: ForestBoar in boars:
		_enlist(
			rows,
			actor,
			actor.entity.instance_id,
			actor.health > 0 and actor.phase in active,
			actor.phase in [&"warning", &"charge", &"recover"]
		)
	for actor: MarshListener in listeners:
		_enlist(
			rows,
			actor,
			actor.entity.instance_id,
			actor.health > 0 and (actor.awake or actor._anger > 0) and actor.phase in active,
			actor.phase in [&"warning", &"recover"]
		)
	for actor: HumanScavenger in humans:
		_enlist(
			rows,
			actor,
			actor.entity.instance_id,
			actor.health > 0 and actor.phase in active,
			actor.phase in [&"warning", &"recover"],
			actor.definition.definition_id == &"e_archer"
		)
	for actor: WildDog in dogs:
		_enlist(
			rows,
			actor,
			actor.entity.instance_id,
			actor.health > 0 and actor.phase in active,
			actor.phase in [&"warning", &"pounce", &"recover"]
		)
	for actor: EchoCaller in callers:
		var melee_ready := (
			actor.phase in [&"melee_warning", &"recover"]
			or (
				actor.phase == &"chase"
				and (
					actor.call_cooldown > 0.0
					or actor.position.distance_to(_player.position) <= 20.0
				)
			)
		)
		_enlist(
			rows,
			actor,
			actor.entity.instance_id,
			actor.health > 0.0 and melee_ready,
			actor.phase in [&"melee_warning", &"recover"]
		)
	for actor: CaveWarden in wardens:
		_enlist(
			rows,
			actor,
			actor.entity.instance_id,
			actor.health > 0.0 and actor.phase in active,
			actor.phase in [&"warning", &"pounce", &"recover"]
		)
	for index: int in raiders.size():
		var actor := raiders[index]
		_enlist(
			rows,
			actor,
			StringName("bay_%d" % index),
			(
				actor.visible
				and actor.health >= (9.0 if actor.dog else 13.0)
				and (
					actor.can_see_player(_player.position)
					or (actor.windup > 0 and actor.aimed_at_player)
				)
			),
			actor.windup > 0 or actor.cooldown > 0
		)
	rows.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if a.busy != b.busy:
				return a.busy
			if a.distance != b.distance:
				return a.distance < b.distance
			return String(a.id) < String(b.id)
	)
	var origin := _nav.grid.world_to_cell(_player.position)
	if origin != _waiting_origin:
		_waiting_origin = origin
		_waiting_cells.clear()
	var melee := 0
	var ranged_count := 0
	var waiting: Array[Dictionary] = []
	var taken := {origin: true}
	for row: Dictionary in rows:
		var granted: bool = ranged_count < 2 if row.ranged else melee < 4
		if granted:
			ranged_count += int(row.ranged)
			melee += int(not row.ranged)
			var actor: Node2D = row.actor
			_set_engagement(actor, true, actor.position)
			taken[_nav.grid.world_to_cell(actor.position)] = true
		else:
			waiting.append(row)
	var waiting_ids := {}
	for row: Dictionary in waiting:
		var actor: Node2D = row.actor
		_set_engagement(actor, false, _waiting_goal(actor, row.id, taken))
		waiting_ids[row.id] = true
	for id: StringName in _waiting_cells.keys():
		if not waiting_ids.has(id):
			_waiting_cells.erase(id)


func _enlist(
	rows: Array[Dictionary],
	actor: Node2D,
	id: StringName,
	eligible: bool,
	busy: bool,
	ranged_actor := false
) -> void:
	_set_engagement(actor, false, actor.position)
	if eligible and ecology.near.has(id) and _same_space(actor.position, _player.position):
		var distance := actor.position.distance_squared_to(_player.position)
		if distance <= pow(24.0 * WorldGrid.CELL_SIZE, 2):
			rows.append(
				{
					"actor": actor,
					"id": id,
					"distance": distance,
					"busy": busy,
					"ranged": ranged_actor
				}
			)


func _waiting_goal(actor: Node2D, id: StringName, taken: Dictionary) -> Vector2:
	if _waiting_cells.has(id):
		var cell := _waiting_cells[id]
		if not taken.has(cell) and _waiting_floor(cell):
			taken[cell] = true
			return _nav.grid.cell_to_world(cell)
	var offsets := _waiting_offsets.duplicate()
	offsets.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			return (
				actor.position.distance_squared_to(_nav.grid.cell_to_world(_waiting_origin + a))
				< actor.position.distance_squared_to(_nav.grid.cell_to_world(_waiting_origin + b))
			)
	)
	for offset: Vector2i in offsets:
		var cell := _waiting_origin + offset
		if (
			not taken.has(cell)
			and _waiting_floor(cell)
			and not _nav.get_path(_nav.grid.world_to_cell(actor.position), cell).is_empty()
		):
			_waiting_cells[id] = cell
			taken[cell] = true
			return _nav.grid.cell_to_world(cell)
	_waiting_cells.erase(id)
	return actor.position


func _waiting_floor(cell: Vector2i) -> bool:
	if (
		not _nav.grid.is_walkable(cell)
		or _nav.grid.space_at(cell) != _nav.grid.space_at(_waiting_origin)
	):
		return false
	var at := _nav.grid.cell_to_world(cell)
	for entity: WorldEntityState in _world.entities.get_all():
		if entity.kind == &"tree" and not entity.depleted and entity.position.distance_to(at) < 9.0:
			return false
	return true


func _set_engagement(actor: Node2D, allowed: bool, at: Vector2) -> void:
	if actor is ForestBoar:
		actor.attack_allowed = allowed
		actor.waiting_at = at
	elif actor is MarshListener:
		actor.attack_allowed = allowed
		actor.waiting_at = at
	elif actor is HumanScavenger:
		actor.attack_allowed = allowed
		actor.waiting_at = at
	elif actor is WildDog:
		actor.attack_allowed = allowed
		actor.waiting_at = at
	elif actor is EchoCaller or actor is CaveWarden:
		actor.attack_allowed = allowed
		actor.waiting_at = at
	elif actor is BayRaider:
		actor.attack_allowed = allowed
		actor.waiting_at = at


func _strike() -> void:
	var stack := _inventory.get_item(&"pack", _weapon)
	if stack == null:
		return
	var weapon: ItemDefinition = _inventory._registry.get_definition(stack.definition_id)
	while true:
		var nearest: ForestBoar
		var reach := weapon.melee_reach_m * WorldGrid.CELL_SIZE
		for boar: ForestBoar in boars:
			var offset := boar.position - _player.position
			if (
				boar.health > 0
				and offset.length() <= reach
				and (
					offset == Vector2.ZERO or aim.dot(offset.normalized()) >= cos(deg_to_rad(35.0))
				)
				and _nav.grid.has_line_of_sight(_player.position, boar.position)
			):
				nearest = boar
				reach = offset.length()
		var patrol: BayRaider
		for raider: BayRaider in raiders:
			var offset := raider.position - _player.position
			if (
				raider.visible
				and raider.health > 0
				and offset.length() <= reach
				and (
					offset == Vector2.ZERO or aim.dot(offset.normalized()) >= cos(deg_to_rad(35.0))
				)
				and _nav.grid.has_line_of_sight(_player.position, raider.position)
			):
				reach = offset.length()
				patrol = raider
		var unknown: MarshListener
		for listener: MarshListener in listeners:
			var offset := listener.position - _player.position
			if (
				listener.health > 0.0
				and offset.length() <= reach
				and (
					offset == Vector2.ZERO or aim.dot(offset.normalized()) >= cos(deg_to_rad(35.0))
				)
				and _nav.grid.has_line_of_sight(_player.position, listener.position)
			):
				reach = offset.length()
				unknown = listener
		var prey: ForestDeer
		for animal: ForestDeer in deer:
			var offset := animal.position - _player.position
			if (
				animal.health > 0.0
				and offset.length() <= reach
				and (
					offset == Vector2.ZERO or aim.dot(offset.normalized()) >= cos(deg_to_rad(35.0))
				)
				and _nav.grid.has_line_of_sight(_player.position, animal.position)
			):
				reach = offset.length()
				prey = animal
		var person: HumanScavenger
		for human: HumanScavenger in humans:
			var offset := human.position - _player.position
			if (
				human.health > 0.0
				and offset.length() <= reach
				and (
					offset == Vector2.ZERO or aim.dot(offset.normalized()) >= cos(deg_to_rad(35.0))
				)
				and _nav.grid.has_line_of_sight(_player.position, human.position)
			):
				reach = offset.length()
				person = human
		var canine: WildDog
		for dog: WildDog in dogs:
			var offset := dog.position - _player.position
			if (
				dog.health > 0.0
				and offset.length() <= reach
				and (
					offset == Vector2.ZERO or aim.dot(offset.normalized()) >= cos(deg_to_rad(35.0))
				)
				and _nav.grid.has_line_of_sight(_player.position, dog.position)
			):
				reach = offset.length()
				canine = dog
		var strange: Node2D
		for group: Array in [callers, wardens]:
			for enemy: Node2D in group:
				var offset := enemy.position - _player.position
				if (
					enemy.health > 0.0
					and offset.length() <= reach
					and (
						offset == Vector2.ZERO
						or aim.dot(offset.normalized()) >= cos(deg_to_rad(35.0))
					)
					and _nav.grid.has_line_of_sight(_player.position, enemy.position)
				):
					reach = offset.length()
					strange = enemy
		var candidate: Node2D
		for possible: Node2D in [strange, canine, person, prey, unknown, patrol, nearest]:
			if possible != null:
				candidate = possible
				break
		if candidate != null and ecology.flush(candidate):
			continue
		if strange != null and _inventory.wear_tool(_weapon).ok:
			_spent_hit = true
			strange.receive_hit(weapon.melee_damage, _player.position)
			feedback.emit(
				(
					"击中%s。" % strange.definition.resource_name
					if strange.health > 0.0
					else "%s倒下了，可搜索遗骸。" % strange.definition.resource_name
				)
			)
		elif canine != null and _inventory.wear_tool(_weapon).ok:
			_spent_hit = true
			canine.receive_hit(weapon.melee_damage, _player.position)
			feedback.emit("击中野犬。" if canine.health > 0.0 else "野犬倒下了，带刀靠近可剥取物资。")
		elif person != null and _inventory.wear_tool(_weapon).ok:
			_spent_hit = true
			person.receive_hit(weapon.melee_damage, _player.position)
			feedback.emit("击中拾荒者。" if person.health > 0.0 else "拾荒者倒下了，可搜索遗体。")
		elif prey != null and _inventory.wear_tool(_weapon).ok:
			_spent_hit = true
			prey.receive_hit(weapon.melee_damage, _player.position)
			feedback.emit("击中林鹿，它正逃离。" if prey.health > 0.0 else "林鹿倒下了，带刀靠近可剥取物资。")
		elif unknown != null and _inventory.wear_tool(_weapon).ok:
			_spent_hit = true
			unknown.receive_hit(weapon.melee_damage, _player.position)
			feedback.emit("击中听行者，它正扑向火光。" if unknown.health > 0.0 else "听行者倒下了，可搜索遗体。")
		elif patrol != null and _inventory.wear_tool(_weapon).ok:
			_spent_hit = true
			patrol.receive_hit(weapon.melee_damage, _player.position)
			feedback.emit("击中野犬。" if patrol.dog else "击中拾荒者。")
		elif nearest != null and _inventory.wear_tool(_weapon).ok:
			_spent_hit = true
			nearest.receive_hit(weapon.melee_damage, _player.position)
			feedback.emit(
				(
					"命中岩背野猪，剩余生命 %d。" % ceili(nearest.health)
					if nearest.health > 0
					else "岩背野猪倒下了。带刀靠近可剥取物资。"
				)
			)
		return


func set_guard(value: bool, target: Vector2, held: StringName) -> void:
	if held == &"" and (ranged.drawing or _player.bow_aiming):
		ranged.cancel_input()
	var stack := _inventory.get_item(&"pack", held)
	guarding = (
		value
		and swing_left <= 0.000001
		and _injuries.state.stamina > 0
		and stack != null
		and stack.durability >= 1
		and _inventory._registry.get_definition(stack.definition_id).melee_damage > 0
	)
	if guarding:
		_weapon = held
		aim = _player.position.direction_to(target)
	queue_redraw()


func use_noisemaker(item: ItemStack, target: Vector2) -> OperationResult:
	if item.definition_id == &"whistle":
		whistle()
		return OperationResult.success()
	var at := _player.position + (target - _player.position).limit_length(12 * WorldGrid.CELL_SIZE)
	if (
		not _nav.grid.is_walkable(_nav.grid.world_to_cell(at))
		or not _nav.grid.has_line_of_sight(_player.position, at)
	):
		feedback.emit("落点被挡住了，选一处看得见的陆地。")
		return OperationResult.failure(&"blocked_landing")
	var result := _inventory.remove(&"pack", item.instance_id, 1)
	if result.ok:
		decoys.append({"at": at, "left": 8.0})
		hear(at, 24)
		_rattle.stream = RATTLE
		_rattle.play()
		queue_redraw()
		feedback.emit("响罐落地，将响 8 秒。已看见你的敌人仍会追你。")
	return result


func whistle() -> void:
	hear(_player.position, 24)
	_rattle.stream = preload("res://assets/audio/signal_whistle.wav")
	_rattle.play()
	feedback.emit("你吹响了救生哨，声音可传 24 米。")


func to_snapshot() -> Dictionary:
	var noises: Array[Dictionary] = []
	for d: Dictionary in decoys:
		noises.append({"at": SnapshotCodec.encode_position(d.at), "left": d.left})
	var animals: Array[Dictionary] = []
	for boar: ForestBoar in _fixed_boars:
		animals.append(boar.to_snapshot())
	var carried := swing_left > 0 and _inventory.get_item(&"pack", _weapon) != null
	return {
		"animals": animals,
		"ecology_pending": ecology.capture(),
		"decoys": noises,
		"swing_left": swing_left,
		"aim": SnapshotCodec.encode_position(aim),
		"weapon": String(_weapon) if carried else "",
		"spent": _spent_hit or (swing_left > 0 and not carried),
		"grace": _hit_grace
	}


## Fresh candidate only; each failed snapshot constraint returns its domain result.
# gdlint: disable=max-returns
func restore(data: Dictionary) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_combat")
	var pointing := SnapshotCodec.decode_position(data.get("aim"))
	if (
		not pointing.ok
		or not data.get("animals") is Array
		or data.animals.size() != _fixed_boars.size()
	):
		return invalid
	if (
		not SurvivalState.finite_nonnegative(data.get("swing_left"))
		or not SurvivalState.finite_nonnegative(data.get("grace"))
		or not data.get("spent") is bool
		or not data.get("weapon") is String
		or not _restore_decoys(data.get("decoys", []))
		or not data.get("ecology_pending") is Dictionary
	):
		return invalid
	if (
		(data.weapon == "" and data.swing_left > 0 and not data.spent)
		or (data.weapon != "" and _inventory.get_item(&"pack", StringName(data.weapon)) == null)
	):
		return invalid
	var limit := 0.0
	for definition: Resource in _inventory._registry._definitions.values():
		if definition is ItemDefinition and definition.melee_damage > 0.0:
			limit = maxf(
				limit, definition.melee_windup_seconds + 0.1 + definition.melee_recovery_seconds
			)
	if data.weapon != "":
		var stack := _inventory.get_item(&"pack", StringName(data.weapon))
		var definition: ItemDefinition = _inventory._registry.get_definition(stack.definition_id)
		if definition.melee_damage <= 0.0:
			return invalid
		_recovery = definition.melee_recovery_seconds
		_reach_px = definition.melee_reach_m * WorldGrid.CELL_SIZE
		limit = definition.melee_windup_seconds + 0.1 + _recovery
	if data.swing_left > limit + 0.000001:
		return invalid
	for i: int in _fixed_boars.size():
		var row: Variant = data.animals[i]
		if not row is Dictionary or row.get("id") != String(_fixed_boars[i].entity.instance_id):
			return invalid
		var result := _fixed_boars[i].restore(row, _world)
		if not result.ok:
			return result
	swing_left = data.swing_left
	aim = pointing.position
	_weapon = StringName(data.weapon)
	_spent_hit = data.spent
	_hit_grace = data.grace
	if not ecology.restore(data.ecology_pending):
		return invalid
	queue_redraw()
	return OperationResult.success()


# gdlint: enable=max-returns


func _restore_decoys(noises: Variant) -> bool:
	if not noises is Array:
		return false
	for d: Variant in noises:
		if (
			not d is Dictionary
			or not SurvivalState.finite_nonnegative(d.get("left"))
			or d.left <= 0
			or d.left > 8
		):
			return false
		var at := SnapshotCodec.decode_position(d.get("at"))
		if not at.ok or not _nav.grid.contains(_nav.grid.world_to_cell(at.position)):
			return false
		decoys.append({"at": at.position, "left": d.left})
	return true


func hear(at: Vector2, radius_m: float) -> void:
	# Discrete sounds settle only actual receivers; regular footsteps use scheduled sampling.
	for actor: Node2D in ecology.actors().values():
		var radius := radius_m * (2.0 if actor is MarshListener else 1.0)
		if (
			not _same_space(actor.position, at)
			or actor.position.distance_to(at) > radius * WorldGrid.CELL_SIZE
		):
			continue
		ecology.flush(actor)
		actor.call("hear" if actor is BayRaider else "hear_noise", at, radius_m)


func scent_reaches(receiver: Vector2, source: Vector2, radius_m: float) -> bool:
	return (
		_same_space(receiver, source)
		and receiver.distance_to(source) <= radius_m * WorldGrid.CELL_SIZE
		and _nav.grid.has_line_of_sight(receiver, source)
	)


func smell(at: Vector2, radius_m: float) -> void:
	for dog: WildDog in dogs:
		if scent_reaches(dog.position, at, radius_m):
			dog.notice_scent(at)
	for boar: ForestBoar in boars:
		if scent_reaches(boar.position, at, radius_m):
			boar.notice_scent(at)
	for animal: ForestDeer in deer:
		if scent_reaches(animal.position, at, radius_m):
			animal.notice_scent(at)


func _same_space(first: Vector2, second: Vector2) -> bool:
	return (
		_nav.grid.space_at(_nav.grid.world_to_cell(first))
		== _nav.grid.space_at(_nav.grid.world_to_cell(second))
	)


func player_down() -> bool:
	return _injuries.state.health <= 0


func rest_threats() -> Dictionary:
	var nearby := false
	var alert := false
	for group: Array in [callers, wardens]:
		for actor: Node2D in group:
			if actor.health > 0.0 and _same_space(actor.position, _player.position):
				var metres := _player.position.distance_to(actor.position) / WorldGrid.CELL_SIZE
				nearby = nearby or metres <= 16.0
				alert = alert or (metres <= 24.0 and actor.phase not in [&"rest", &"return"])
	for dog: WildDog in dogs:
		if dog.health > 0.0 and _same_space(dog.position, _player.position):
			var metres := _player.position.distance_to(dog.position) / WorldGrid.CELL_SIZE
			nearby = nearby or metres <= 16.0
			alert = alert or (metres <= 24.0 and dog.phase not in [&"rest", &"return", &"retreat"])
	for human: HumanScavenger in humans:
		if human.health > 0.0:
			var metres := _player.position.distance_to(human.position) / WorldGrid.CELL_SIZE
			nearby = nearby or metres <= 16.0
			alert = (
				alert or (metres <= 24.0 and human.phase not in [&"rest", &"return", &"retreat"])
			)
	for boar: ForestBoar in boars:
		if boar.health > 0.0:
			var metres := _player.position.distance_to(boar.position) / WorldGrid.CELL_SIZE
			nearby = nearby or metres <= 16.0
			alert = alert or (metres <= 24.0 and boar.phase not in [&"rest", &"return"])
	for listener: MarshListener in listeners:
		if listener.health > 0.0 and (listener.awake or listener.phase not in [&"rest", &"return"]):
			var metres := _player.position.distance_to(listener.position) / WorldGrid.CELL_SIZE
			nearby = nearby or metres <= 16.0
			alert = alert or (metres <= 24.0 and listener.phase not in [&"rest", &"return"])
	return {"nearby": nearby, "alert": alert}


func receive_listener_hit(enemy: MarshListener) -> void:
	receive_unknown_hit(enemy, enemy.position, 16.0)


func receive_unknown_hit(enemy: Node2D, _target_at: Vector2, damage: float) -> void:
	if ecology.settling_old_time or _hit_grace > 0.0 or player_down():
		return
	_hit_grace = 0.25
	if (
		not enemy is CaveWarden
		and guarding
		and aim.dot(_player.position.direction_to(enemy.position)) >= cos(deg_to_rad(50))
	):
		damage *= 0.55
		_injuries.state.stamina = maxf(0.0, _injuries.state.stamina - 8.0)
		_injuries.state.stamina_idle_seconds = 0.0
	_injuries.receive_hit(damage, false)
	if enemy is CaveWarden:
		feedback.emit("巢卫重击！胸光之后请侧移，格挡无法减轻这次重击。")
	elif enemy is EchoCaller:
		feedback.emit("鸣囊者挥爪！侧移或拉开距离。")
	else:
		feedback.emit("听行者挥爪！侧移离开预警圈。")


func receive_human_hit(enemy: HumanScavenger, _target_at: Vector2, damage: float) -> void:
	_receive_human_attack(enemy.position, damage)


func receive_dog_hit(enemy: WildDog, _target_at: Vector2, damage: float) -> void:
	_receive_human_attack(enemy.position, damage, true)


func receive_hostile_arrow(damage: float, origin: Vector2) -> void:
	_receive_human_attack(origin, damage)


func _receive_human_attack(origin: Vector2, damage: float, bite := false) -> void:
	if ecology.settling_old_time or _hit_grace > 0.0 or player_down():
		return
	_hit_grace = 0.25
	if guarding and aim.dot(_player.position.direction_to(origin)) >= cos(deg_to_rad(50)):
		damage *= 0.55
		_injuries.state.stamina = maxf(0.0, _injuries.state.stamina - 8.0)
		_injuries.state.stamina_idle_seconds = 0.0
	_injuries.receive_hit(damage, bite)
	feedback.emit("野犬扑咬！侧移离开低吼锁定的位置。" if bite else "遭到拾荒者攻击！侧移离开预警位置或弹道。")


func receive_patrol_hit(enemy: BayRaider, damage: float) -> void:
	if ecology.settling_old_time or _hit_grace > 0 or player_down():
		return
	_hit_grace = 0.25
	if guarding and aim.dot(_player.position.direction_to(enemy.position)) >= cos(deg_to_rad(50)):
		damage *= 0.55
		_injuries.state.stamina = maxf(0, _injuries.state.stamina - 8.0)
		_injuries.state.stamina_idle_seconds = 0.0
	_injuries.receive_hit(damage, enemy.dog)
	feedback.emit("野犬扑咬！留意伤口。" if enemy.dog else "拾荒者挥动铁棍。侧移可躲开下一击。")


func _charge_hit() -> void:
	if not ecology.settling_old_time and _hit_grace <= 0 and _injuries.state.health > 0:
		_hit_grace = 0.25
		_injuries.receive_hit(18.0, false, true)
		feedback.emit("野猪冲撞造成 18 点伤害与扭伤。")


func _leave_carcass(boar: ForestBoar) -> void:
	var bag := InventoryState.new()
	bag.container_id = boar.entity.instance_id
	bag.soft_weight_limit_kg = 0
	for id: StringName in boar.definition.drops:
		var item: ItemDefinition = _inventory._registry.get_definition(id)
		var stack := ItemStack.new()
		stack.instance_id = StringName("%s_%s" % [bag.container_id, id])
		stack.definition_id = id
		stack.quantity = boar.definition.drops[id]
		if item.shelf_life_game_minutes > 0:
			stack.freshness_remaining_game_minutes = item.shelf_life_game_minutes
		bag.stacks.append(stack)
	var result := _inventory.register_inventory(bag)
	assert(result.ok, "野猪固定掉落无法登记：" + String(result.code))


func _draw() -> void:
	for d: Dictionary in decoys:
		draw_rect(Rect2(d.at - Vector2(2, 2), Vector2(4, 4)), Color("#e09e67"))
		draw_arc(d.at, 3 + 8 * fposmod(d.left, 1), 0, TAU, 12, Color("#d1c89a"), 1)
	if swing_left <= 0 and not guarding:
		return
	var center := _player.position + Vector2(0, -4)
	var angle := aim.angle()
	if guarding:
		draw_arc(center, 12, angle - 0.87, angle + 0.87, 7, Color("#bddde1"), 2)
	elif swing_left > _recovery + 0.1:
		draw_line(center, center + aim.rotated(-0.62) * 12, Color("#d6c6a0"), 1.5)
	elif swing_left >= _recovery:
		var carried := _inventory.get_item(&"pack", _weapon)
		if carried != null and carried.definition_id == &"spear":
			draw_line(center, center + aim * _reach_px, Color("#f3e9cc"), 2.0)
		else:
			draw_arc(center, _reach_px, angle - 0.61, angle + 0.61, 8, Color("#f3e9cc"), 2)

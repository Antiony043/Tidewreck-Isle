class_name BaySignal
extends Node2D

signal feedback(line: String)
signal defense_started

const BELL := preload("res://assets/audio/signal_bell.wav")
const HORN := preload("res://assets/audio/skiff_horn.wav")
const COST: Dictionary[StringName, int] = {&"wood": 8, &"resin": 2}
const DURATION := 180.0
const METRE := WorldGrid.CELL_SIZE
var seconds := 0.0
var away := 0.0
var departure := -1.0
var raiders: Array[BayRaider] = []
var fire: BuildingState
var _relay: RelayControls
var _camp: CampControls
var _combat: IslandCombat
var _buoy: WorldEntityState
var _sound := AudioStreamPlayer.new()
var _boat := Sprite2D.new()
var _mooring := Vector2.ZERO
var _last_hud := ""
var _scorched := 0.0
var _barricades: Dictionary[StringName, Rect2] = {}
var _lamps: Dictionary[StringName, Vector2] = {}


func setup(radio: RelayControls, controls: CampControls, combat: IslandCombat) -> void:
	_relay = radio
	_camp = controls
	_combat = combat
	combat.bay = self
	var buildings := _relay.supplies.buildings
	buildings.placed.connect(_track_barricade)
	buildings.destroyed.connect(_forget_barricade)
	buildings.removed.connect(_forget_barricade)
	_lamps = _relay.supplies.facilities.lamp_lures
	for facility: BuildingState in buildings.facilities.values():
		_track_barricade(facility)
	_combat.raiders = raiders
	_buoy = _relay.supplies.buildings.rules.world.entities.get_entity(&"rescue_buoy")
	_relay.boarding_offered.connect(_offer_boarding)
	_camp.get_node("%Board").pressed.connect(_board)
	_camp.get_node("%Stay").pressed.connect(_stay)
	_camp.get_node("%SignalFire").pressed.connect(_press)
	add_child(_sound)
	_boat.texture = preload("res://assets/sprites/tiles/rescue_skiff.svg")
	_boat.hide()
	if _buoy != null:
		var grid := _relay.supplies.buildings.rules.grid
		var shore := grid.world_to_cell(_buoy.position)
		for x: int in range(shore.x, grid.map_size.x):
			var cell := Vector2i(x, shore.y)
			if (
				grid.terrain_at(cell)
				in [WorldGrid.Terrain.SHALLOW_WATER, WorldGrid.Terrain.DEEP_WATER]
			):
				_mooring = grid.cell_to_world(cell + Vector2i.RIGHT)
				break
		_boat.position = _mooring
	add_child(_boat)
	z_index = 5


func _track_barricade(facility: BuildingState) -> void:
	if facility.definition_id != &"b_barricade" or facility.health <= 0.0:
		return
	var definition: BuildingDefinition = _relay.supplies.crafting.definitions.get_definition(
		facility.definition_id
	)
	var area := PlacementRules.footprint(definition, facility.origin, facility.facing)
	_barricades[facility.instance_id] = Rect2(
		Vector2(area.position * METRE), Vector2(area.size * METRE)
	)


func _forget_barricade(facility: BuildingState) -> void:
	_barricades.erase(facility.instance_id)


func _offer_boarding() -> void:
	if _relay.supplies.active != null and _relay.supplies.active.action_type == &"board":
		feedback.emit("已抓住船舷，移动可返回岸上。")
		return
	_camp.show_boarding(ceili(departure - _relay.clock.game_minutes))


func _board() -> void:
	var supplies := _relay.supplies
	if supplies.active != null:
		_camp.get_node("%Stock").text = "请先完成手上的动作。"
		return
	if departure - _relay.clock.game_minutes <= 3.0 / _relay.clock.REAL_SECONDS_PER_GAME_MINUTE:
		_camp.get_node("%Stock").text = "船已开始收缆，赶不上这班了。可返回岛上再约。"
		return
	var board := PersonalActionState.new(
		&"board", &"player_1", &"rescue_buoy", 3.0, &"real_seconds"
	)
	if supplies._start(board, [], _relay.player.position).ok:
		_camp.dismiss()
		feedback.emit("抓住船舷，正在登艇。移动可取消。")


func _stay() -> void:
	if _relay.logbook.rescue.status != &"arrived":
		return
	_camp.dismiss()
	_relay.logbook.rescue.stayed += 1
	_finish(&"departed", "你把缆绳递回船上。营地还在，之后可以再约接应。")


func _press() -> void:
	if not _camp.visible or _relay.paused or _relay.supplies.active != null or _buoy == null:
		return
	var candidate: BuildingState = _relay.supplies.buildings.facilities.get(_camp.facility_id)
	var schedule := _relay.logbook.rescue
	if candidate == null or not _relay.is_bay_brazier(candidate):
		_camp.get_node("%Stock").text = "请到红白浮标 12 米内完好的信号火盆。"
		return
	if schedule.status == &"signaling" and candidate == fire:
		_camp.dismiss()
		_finish(&"failed", "你熄掉了接应信号。此次燃料已烧掉，可以回塔台重约。")
		return
	var minute := _relay.clock.game_minutes
	if schedule.status != &"booked" or minute < schedule.start or minute >= schedule.start + 60:
		_camp.get_node("%Stock").text = InputHints.text(
			"须在预约当天 06:00 至 07:00 前发信。按 {journal} 查看接应表。"
		)
		return
	var supplies := _relay.supplies
	var action := PersonalActionState.new(&"tend_fire", &"player_1", candidate.instance_id, 0.0)
	var lines := supplies.inventory.material_lines(action.action_id, COST)
	if lines.is_empty():
		_camp.get_node("%Stock").text = "发信需要随身木料 × 8、树脂 × 2。凑齐后再点。"
		return
	var result := supplies.locks.start(action, lines)
	if result.ok:
		result = supplies.locks.complete(action.action_id)
		if not result.ok:
			supplies.locks.release_unsettled(action.action_id)
	if not result.ok:
		return
	fire = candidate
	seconds = 0.0
	away = 0.0
	schedule.status = &"signaling"
	defense_started.emit()
	schedule.reminded = false
	_camp.dismiss()
	_sound.stream = BELL
	_sound.play()
	feedback.emit("烟柱升起，北边传来人声。绕开来人或将他们引离火盆，守住三分钟。")
	_update_hud()
	queue_redraw()


func advance(dt: float, minutes: float) -> void:
	var schedule := _relay.logbook.rescue
	if schedule.status == &"arrived":
		_position_boat()
		if _relay.clock.game_minutes >= departure:
			_finish(&"departed", "救援艇随潮离去。可以继续留岛，准备好再预约。")
		return
	if schedule.status != &"signaling":
		return
	var player_at := _relay.player.position
	away = away + minutes if player_at.distance_to(_buoy.position) > 48 * METRE else 0.0
	if away > 20.000001 or fire.health <= 0:
		_finish(&"failed", "离开海湾太久，船台已失去信号。" if away > 20 else "火盆已损毁，信号中断。修建好火盆可再次预约。")
		return
	var left := dt
	var door := _relay.supplies.buildings.rules.world.entities.get_entity(fire.instance_id).position
	while left > 0.000001:
		var step := minf(left, 0.1)
		var before := seconds
		seconds = minf(DURATION, seconds + step)
		for index: int in raiders.size():
			var elapsed := _combat.ecology.elapsed(StringName("bay_%d" % index), step)
			if not _advance_raider(raiders[index], elapsed[0], player_at, door, true):
				return
			if elapsed[0] > 0.0 or elapsed[1] > 0.0:
				_combat.ecology.sample_player_cues(raiders[index], 0.0)
			if not _advance_raider(raiders[index], elapsed[1], player_at, door, false):
				return
		if before < 60.0 and seconds >= 60.0:
			_spawn_wave(false)
		if before < 120.0 and seconds >= 120.0:
			_spawn_wave(true)
		if seconds >= DURATION - 0.000001:
			_finish(&"arrived", "雾里传来马达声，救援艇已靠近浮标！")
			departure = _relay.clock.game_minutes + 60.0
			_position_boat()
			_boat.show()
			_sound.stream = HORN
			_sound.play()
			_camp.show_arrival()
			return
		_scorched = maxf(0, _scorched - step)
		left -= step
	_update_hud()
	queue_redraw()


func _advance_raider(
	enemy: BayRaider, elapsed: float, player_at: Vector2, door: Vector2, coarse: bool
) -> bool:
	var left := elapsed
	while left > 0.000000001:
		var step := minf(left, 1.0 if coarse else 0.1)
		if enemy.windup > 0.000000001:
			step = minf(step, enemy.windup)
		elif enemy.cooldown > 0.000000001:
			step = minf(step, enemy.cooldown)
		if (
			enemy.visible
			and enemy.health >= (9.0 if enemy.dog else 13.0)
			and enemy.windup <= 0.000000001
			and enemy.attention > 0.000000001
		):
			step = minf(step, enemy.attention)
		var hit := enemy.step(step, player_at, door, coarse)
		var damage := 10.0 if enemy.dog else 14.0
		if hit == &"fire":
			_relay.supplies.buildings.damage(fire.instance_id, damage)
			_scorched = 1.0
			_sound.play()
			if fire.health <= 0.0:
				_finish(&"failed", "火盆被击毁。已建营地保留，在浮标旁重建后可以再约。")
				return false
		elif hit == &"player" and not coarse:
			_combat.receive_patrol_hit(enemy, damage)
			if _combat.player_down():
				return false
		elif _barricades.has(hit):
			_relay.supplies.buildings.damage(hit, damage)
		left -= step
	return true


func _position_boat() -> void:
	var remaining := departure - _relay.clock.game_minutes
	var approach := maxf(remaining - 57.0, 0.0)
	var leaving := maxf(3.0 - remaining, 0.0)
	_boat.position = (_mooring + Vector2((approach + leaving) * METRE, 0)).round()


func _spawn_wave(dogs: bool) -> void:
	var nav := _relay.supplies.buildings.rules.navigation
	var origin := nav.grid.world_to_cell(_buoy.position)
	var door := _relay.supplies.buildings.rules.world.entities.get_entity(fire.instance_id)
	var camera := _relay.player.get_node("Camera2D") as Camera2D
	var size := get_viewport_rect().size / camera.zoom
	var screen := Rect2(camera.get_screen_center_position() - size * 0.5, size).grow(24)
	for flank: int in [-1, 1]:
		var placed := false
		for distance: int in [30, 39, 50, 65, 78]:
			for side: int in [0, -8, 8, -16, 16, -24]:
				var spread := 3 * flank + side
				var cell := (
					origin + (Vector2i(-distance, spread) if dogs else Vector2i(spread, -distance))
				)
				var at := nav.grid.cell_to_world(cell)
				if (
					screen.has_point(at)
					or not nav.grid.is_walkable(cell)
					or nav.get_path(cell, nav.grid.world_to_cell(door.position)).is_empty()
				):
					continue
				var actor := BayRaider.new()
				actor.setup(dogs, at, nav)
				actor.barricades = _barricades
				actor.lamps = _lamps
				raiders.append(actor)
				add_child(actor)
				placed = true
				break
			if placed:
				break
	_sound.play()
	feedback.emit("西坡有两声低吼，野犬正往海湾靠近。" if dogs else "北边两名拾荒者循烟而来。把他们引离火盆！")


func _finish(status: StringName, line: String) -> void:
	for actor: BayRaider in raiders:
		actor.hide()
		actor.queue_free()
	raiders.clear()
	fire = null
	seconds = 0.0
	away = 0.0
	departure = -1.0
	_scorched = 0.0
	_boat.hide()
	var schedule := _relay.logbook.rescue
	schedule.status = status
	schedule.reminded = false
	_last_hud = ""
	schedule.hud_changed.emit(schedule.hud_line())
	feedback.emit(line)
	queue_redraw()


func _update_hud() -> void:
	var line := "守住信号　%03d / 180 秒　火盆 %d / 300" % [floori(seconds), ceili(fire.health)]
	if away > 0:
		line += "　离湾 %d / 20 分钟" % ceili(away)
	if line != _last_hud:
		_last_hud = line
		_relay.logbook.rescue.hud_changed.emit(line)


func to_snapshot() -> Dictionary:
	if _relay.logbook.rescue.status == &"arrived":
		return {"departure": departure}
	if fire == null:
		return {}
	var foes: Array[Dictionary] = []
	for enemy: BayRaider in raiders:
		foes.append(enemy.to_snapshot())
	return {"fire": String(fire.instance_id), "seconds": seconds, "away": away, "raiders": foes}


func restore(data: Variant) -> bool:
	var schedule := _relay.logbook.rescue
	if not data is Dictionary:
		return false
	if schedule.status == &"arrived":
		if (
			not SurvivalState.finite_nonnegative(data.get("departure"))
			or data.departure <= _relay.clock.game_minutes
			or data.departure > _relay.clock.game_minutes + 60.000001
		):
			return false
		departure = data.departure
		_position_boat()
		_boat.show()
		return true
	if schedule.status != &"signaling":
		return data.is_empty()
	return _restore_watch(data)


func _restore_watch(data: Dictionary) -> bool:
	if (
		not ItemStack.valid_id(data.get("fire"))
		or not SurvivalState.finite_nonnegative(data.get("seconds"))
		or data.seconds >= DURATION
		or not SurvivalState.finite_nonnegative(data.get("away"))
		or data.away > 20.000001
		or not data.get("raiders") is Array
	):
		return false
	fire = _relay.supplies.buildings.facilities.get(StringName(data.fire))
	if fire == null or not _relay.is_bay_brazier(fire):
		return false
	if data.raiders.size() != 2 * int(data.seconds >= 60.0) + 2 * int(data.seconds >= 120.0):
		return false
	for i: int in data.raiders.size():
		var actor := BayRaider.new()
		actor.barricades = _barricades
		actor.lamps = _lamps
		if not actor.restore(data.raiders[i], i >= 2, _relay.supplies.buildings.rules.navigation):
			actor.free()
			return false
		raiders.append(actor)
		add_child(actor)
	seconds = data.seconds
	away = data.away
	_update_hud()
	queue_redraw()
	return true


func _draw() -> void:
	if fire == null:
		return
	var base := Vector2(fire.origin + Vector2i.ONE) * METRE
	var phase := int(seconds * 3) % 4
	draw_rect(Rect2(base + Vector2(-6, -12), Vector2(12, 8)), Color("#e67a3d"))
	draw_rect(Rect2(base + Vector2(-2, -16 - phase), Vector2(4, 12)), Color("#ffe7a0"))
	for i: int in 4:
		draw_rect(
			Rect2(base + Vector2((i % 2) * 4 - 2, -21 - i * 6 - phase), Vector2(5 + i * 2, 4)),
			Color(0.74, 0.73, 0.65, 0.7 - i * 0.12)
		)
	if _scorched > 0:
		draw_string(
			ThemeDB.fallback_font,
			base + Vector2(-6, -48),
			"!",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			18,
			Color("#ff7954")
		)

class_name RelayControls
extends RefCounted

signal opened
signal boarding_offered
signal powered
signal noise(at: Vector2, radius: float)
signal feedback(message: String)

const WorldClock = preload("res://src/world/world_clock.gd")
const INSTALL_COST: Dictionary[StringName, int] = {
	&"battery_pack": 1, &"copper_wire": 4, &"scrap": 6
}
var panel: ExpeditionPanel
var logbook: ExpeditionLog
var supplies: SupplyActions
var player: PlayerController
var layout: IslandLayout
var weather: WeatherSystem
var clock: WorldClock
var ground_marker_provider: Callable
var paused := false


func _init(
	book: ExpeditionPanel,
	journal: ExpeditionLog,
	actions: SupplyActions,
	actor: PlayerController,
	island: IslandLayout,
	forecast: WeatherSystem,
	time: WorldClock
) -> void:
	panel = book
	logbook = journal
	supplies = actions
	player = actor
	layout = island
	weather = forecast
	clock = time
	supplies.searched.connect(_on_cache_opened)
	panel.install_requested.connect(_install)
	panel.call_requested.connect(_call_rescue)
	panel.timetable_opened.connect(_refresh_windows)
	panel.booking_requested.connect(_book_window)
	panel.cancel_window_requested.connect(_cancel_window)


func _on_cache_opened(id: StringName) -> void:
	if id == &"ranger_cache" and not logbook.has_plan(&"bp_bow"):
		logbook.read_note(&"bp_bow")
	if id == &"clinic_reward_cache":
		logbook.read_note(&"clinic_handoff")
	if id in [&"clinic_reward_cache", &"sealed_medicine_shelf"]:
		logbook.read_note(&"bp_salve")
		feedback.emit("药膏配方已记入日记。药品留在缓存中，可按需取走。")


func search_cache(entity: WorldEntityState) -> OperationResult:
	if not logbook.can_open_cache(entity.instance_id):
		feedback.emit("先读诊所的医护交接单和山腰仓的转运签收页，再来打开这只医疗缓存。")
		return OperationResult.failure(&"needs_medical_records")
	return supplies.search(entity, player.position)


func present(
	site: StringName, note: StringName, map_page := false, facility_id: StringName = &""
) -> void:
	var camps: Array[Vector2i] = []
	for facility: BuildingState in supplies.buildings.facilities.values():
		camps.append(facility.origin)
	if site in [&"relay_console", &"radio_desk"] and logbook.done(&"m_07"):
		note = &"radio_reply"
	panel.set_ground_marker_provider(ground_marker_provider, clock.game_minutes)
	panel.present(
		logbook,
		layout,
		supplies.buildings.rules.grid.world_to_cell(player.position),
		camps,
		site,
		note,
		map_page
	)
	panel.facility_id = facility_id
	if logbook.repaired and site in [&"relay_console", &"radio_desk"]:
		panel.get_node("%Result").text = _forecast()
	if logbook.done(&"m_08") and site in [&"relay_console", &"radio_desk"] and not map_page:
		panel.show_timetable()
	opened.emit()


func test_frequency(dials: Vector3i, played_seconds: float) -> void:
	if not panel.visible or panel.site != &"marsh_monitor" or paused:
		return
	var result := logbook.tune(dials, played_seconds)
	if result.code == &"wrong_frequency":
		noise.emit(player.position, 12.0)
	panel.show_frequency_result(result, logbook.retry_at - played_seconds)


func _install() -> void:
	if not panel.visible or panel.on_map or panel.site != &"relay_console" or paused:
		return
	var notice: Label = panel.get_node("%Result")
	if logbook.repaired:
		return
	if not logbook.done(&"m_03") or not logbook.frequency_known:
		notice.text = "先取回外洞校准片，并在湿地锁定工作频段。"
		return
	if supplies.active != null:
		notice.text = "先完成手上的动作。"
		return
	var action := PersonalActionState.new(&"install", &"player_1", &"relay_console", 0.0)
	var inventory := supplies.inventory
	var lines := inventory.material_lines(action.action_id, INSTALL_COST)
	if lines.is_empty():
		var counts := supplies.crafting.ingredient_counts(&"")
		var needed := PackedStringArray()
		for id: StringName in INSTALL_COST:
			var missing: int = INSTALL_COST[id] - counts.get(id, 0)
			if missing > 0:
				needed.append(
					"%s ×%d" % [inventory._registry.get_definition(id).resource_name, missing]
				)
		notice.text = "还缺 " + "、".join(needed) + "。物资已保留。"
		return
	var locks := supplies.locks
	var result := locks.start(action, lines)
	if result.ok:
		result = locks.complete(action.action_id)
		if not result.ok:
			locks.release_unsettled(action.action_id)
	if not result.ok:
		notice.text = "安装失败：" + String(result.code)
		return
	logbook.repaired = true
	powered.emit()
	panel.refresh()
	notice.text = "机组恢复供电，已解锁营地收听台。\n" + _forecast()


func channel_open(minute: float) -> bool:
	var local_minute := fposmod(minute, 1440.0)
	return local_minute >= 360 and local_minute < 1140 and weather.weather_at(minute) != &"storm"


func _call_rescue() -> void:
	if (
		not panel.visible
		or panel.on_map
		or panel.site != &"relay_console"
		or paused
		or not logbook.repaired
		or logbook.done(&"m_07")
	):
		return
	var notice: Label = panel.get_node("%Result")
	if not channel_open(clock.game_minutes):
		notice.text = "船台只在 06:00 至 19:00 前值守，暴雨会盖过回应。\n" + _forecast()
		return
	if supplies.active != null:
		notice.text = "先完成手上的动作，再呼叫。"
		return
	var call := PersonalActionState.new(&"contact", &"player_1", &"relay_console", 12.0)
	var result := supplies._start(call, [], player.position)
	if result.ok:
		panel.dismiss()
		panel.get_node("%RadioStatic").play()
		noise.emit(player.position, 12.0)
		feedback.emit("耳机里传来杂音。坡下有人喊了一声；继续守听，移动或受伤会中断。")


func receive_reply() -> void:
	logbook.read_note(&"radio_reply")
	feedback.emit("收到船台回应！接应海湾和信号火盆图纸已记入日记。")
	present(&"relay_console", &"radio_reply")


func inspect_site(id: StringName) -> void:
	if id == &"rescue_buoy" and logbook.rescue.status == &"arrived":
		boarding_offered.emit()
		return
	var note: StringName = ExpeditionLog.SITE_NOTES[id]
	logbook.read_note(note)
	if id == &"rescue_buoy":
		check_bay()
	present(id, note)


func check_bay() -> void:
	if (
		not logbook.done(&"m_07")
		or logbook.done(&"m_08")
		or &"bay_survey" not in logbook.read_notes
	):
		return
	if has_bay_brazier():
		logbook.read_note(&"bay_ready")
		feedback.emit("海湾已标定，浮标旁的信号火盆可用于接应。")


func has_bay_brazier() -> bool:
	for facility: BuildingState in supplies.buildings.facilities.values():
		if is_bay_brazier(facility):
			return true
	return false


func is_bay_brazier(b: BuildingState) -> bool:
	if b.definition_id != &"b_signal_brazier" or b.health <= 0:
		return false
	var buoy := supplies.buildings.rules.world.entities.get_entity(&"rescue_buoy").position
	var center := Vector2(b.origin + Vector2i.ONE) * WorldGrid.CELL_SIZE
	return center.distance_to(buoy) <= 12 * WorldGrid.CELL_SIZE


func advance_contact(minute: float) -> void:
	if (
		supplies.active != null
		and supplies.active.action_type == &"contact"
		and not channel_open(minute)
	):
		supplies.cancel()
		feedback.emit("船台信道已关闭。等白天和暴雨以外的天气再试。")


func _refresh_windows() -> void:
	var at_radio := panel.site in [&"relay_console", &"radio_desk"]
	var choices: Array[int] = []
	if logbook.rescue.status in [&"signaling", &"arrived"]:
		at_radio = false
	if at_radio:
		choices = logbook.rescue.available_windows(clock.game_minutes, weather)
	panel.show_windows(choices, at_radio)


func _can_transmit() -> bool:
	return (
		panel.visible
		and panel.on_schedule
		and not paused
		and logbook.done(&"m_08")
		and panel.site in [&"relay_console", &"radio_desk"]
	)


func _book_window(start: int) -> void:
	if not _can_transmit():
		return
	if not has_bay_brazier():
		panel.get_node("%WindowStatus").text = "接应浮标 12 米内缺少可用火盆。修复或重建后再预约。"
		return
	var result := logbook.rescue.reserve(start, clock.game_minutes, weather)
	_refresh_windows()
	if not result.ok:
		panel.get_node("%WindowStatus").text = "这个时段已不能预约，请从当前晴窗重新选择。"


func _cancel_window() -> void:
	if _can_transmit():
		logbook.rescue.cancel()
		_refresh_windows()


func _forecast() -> String:
	var minute := int(clock.game_minutes)
	var labels := PackedStringArray()
	var names := {&"clear": "晴", &"rain": "雨", &"storm": "暴雨"}
	var at := minute
	while at < minute + 1440:
		labels.append(
			"%02d:%02d %s" % [int(at / 60.0) % 24, at % 60, names[weather.weather_at(at)]]
		)
		at = (floori(at / 240.0) + 1) * 240
	return "未来 24 小时预报\n" + "　".join(labels)

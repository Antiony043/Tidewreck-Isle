class_name ExpeditionPanel
extends ColorRect

signal timetable_opened
signal booking_requested(start: int)
signal cancel_window_requested
signal call_requested
signal install_requested
signal closed
signal test_frequency(dials: Vector3i)
var logbook: ExpeditionLog
var site: StringName
var facility_id: StringName = &""
var on_map := false
var on_schedule := false
var open_note: StringName
var camp_journal: Callable


func apply_preferences(values: Dictionary) -> void:
	var adjusted: Theme = load("res://assets/ui/game_theme.tres").duplicate()
	adjusted.default_font_size = roundi(
		24.0 * float(values.get("ui_scale", 1.0)) * float(values.get("text_scale", 1.0))
	)
	theme = adjusted
	if is_node_ready():
		%Left.custom_minimum_size.x = clampf(adjusted.default_font_size * 10, 280, 360)
		%MapSide.custom_minimum_size.x = clampf(adjusted.default_font_size * 9, 240, 340)
		_refresh_header()
		%Chart.queue_redraw()


func _ready() -> void:
	%Recall.pressed.connect(_recall)
	%FocusPlayer.pressed.connect(%Chart.focus_player)
	%FitExplored.pressed.connect(%Chart.fit_explored)
	%Overview.pressed.connect(%Chart.fit_chart)
	%ZoomIn.pressed.connect(func() -> void: %Chart.zoom_at(1.3, %Chart.size / 2))
	%ZoomOut.pressed.connect(func() -> void: %Chart.zoom_at(1.0 / 1.3, %Chart.size / 2))
	%Chart.view_changed.connect(_update_map_controls)
	%Chart.selection_changed.connect(_show_map_selection)
	%FoodSites.toggled.connect(
		func(enabled: bool) -> void:
			%Chart.show_food = enabled
			%Chart.queue_redraw()
	)
	%TimetableTab.pressed.connect(show_timetable)
	%WindowChoices.item_selected.connect(_select_window)
	%ReserveWindow.pressed.connect(
		func() -> void:
			var selected: PackedInt32Array = %WindowChoices.get_selected_items()
			if not selected.is_empty():
				booking_requested.emit(int(%WindowChoices.get_item_metadata(selected[0])))
	)
	%CancelWindow.pressed.connect(func() -> void: cancel_window_requested.emit())
	%Call.pressed.connect(func() -> void: call_requested.emit())
	%Install.pressed.connect(func() -> void: install_requested.emit())
	%CloseBook.pressed.connect(dismiss)
	%JournalTab.pressed.connect(show_page.bind(false))
	%MapTab.pressed.connect(show_page.bind(true))
	%Records.item_selected.connect(_record_selected)
	for dial: OptionButton in [%DialA, %DialB, %DialC]:
		for n: int in range(1, 4):
			dial.add_item("%d 档" % n)
	%Tune.pressed.connect(
		func() -> void:
			test_frequency.emit(
				Vector3i(%DialA.selected + 1, %DialB.selected + 1, %DialC.selected + 1)
			)
	)
	_refresh_header()


func set_ground_marker_provider(provider: Callable, now: float) -> void:
	%Chart.ground_marker_provider = provider
	%Chart.map_minutes = now
	%Chart.queue_redraw()


func present(
	session_log: ExpeditionLog,
	layout: IslandLayout,
	cell: Vector2i,
	buildings: Array[Vector2i],
	station: StringName,
	note: StringName,
	map_first: bool
) -> void:
	logbook = session_log
	site = station
	facility_id = &""
	open_note = note
	%TimetableTab.visible = logbook.done(&"m_08")
	var chart: IslandChart = %Chart
	chart.logbook = logbook
	chart.layout = layout
	chart.player_cell = cell
	chart.camps = buildings
	chart.waters.clear()
	for entry: Dictionary in layout.entities:
		if entry.kind == "creek":
			chart.waters.append(Vector2i(Vector2(entry.position) / WorldGrid.CELL_SIZE))
	var cave := layout.cave_at(cell)
	var local: Vector2i = cell if cave.is_empty() else cell - cave.bounds.position
	var place: String = layout.region_at(cell) if cave.is_empty() else cave.name
	%MapPosition.text = "%s\n%d 东 / %d 南" % [place, local.x, local.y]
	%MapLegend.text = (
		"● 你　△ 营地\n房形 建筑　□ 远望\n小点 站点　○ 线索\n水滴 淡水　旗 设标\n袋形 地面袋\n标记仅24h\n数字为邻近地点\n"
		+ "棕线 道路\n实色 已探　斜线 未探"
	)
	if not cave.is_empty():
		%MapLegend.text = "● 你　旗 本洞标记\n阶梯 地表出口\n袋形 地面袋\n标记仅24h\n灰绿 已探洞道\n深线 岩壁轮廓\n斜线 尚未探索\n右键在已探处设标"
	%MapSelection.text = "点选标识查看详情；数字可缩放展开。"
	%Overview.disabled = cave.is_empty() and &"note_z01_b" not in logbook.read_notes
	%Overview.text = "海图" if cave.is_empty() else "洞图"
	%Overview.tooltip_text = (
		"已读救生海图提供的岛屿轮廓；不会展示未知站点" if cave.is_empty() else "缩放到本洞范围；仅显示已经探明的通道。"
	)
	%FoodSites.visible = cave.is_empty()
	%DialA.select(0)
	%DialB.select(0)
	%DialC.select(0)
	%Result.text = ""
	show()
	show_page(map_first)
	%TaskScroll.set_deferred("scroll_vertical", 0)
	%CloseBook.grab_focus()


func show_page(map_page: bool) -> void:
	on_schedule = false
	%Timetable.hide()
	%TimetableScroll.hide()
	%TimetableTab.disabled = false
	on_map = map_page
	%JournalBody.visible = not on_map
	%MapBody.visible = on_map
	%BookTitle.text = "岛屿手绘图" if on_map else "野外日记"
	if on_map:
		var cave: Dictionary = %Chart.layout.cave_at(%Chart.player_cell)
		if not cave.is_empty():
			%BookTitle.text = String(cave.name) + " · 洞图"
	%MapTab.disabled = on_map
	%JournalTab.disabled = not on_map
	_refresh_header()
	if on_map:
		%Chart.open_view.call_deferred()
	else:
		refresh()


func show_timetable() -> void:
	if not logbook.done(&"m_08"):
		return
	on_map = false
	on_schedule = true
	%MapBody.hide()
	%JournalBody.hide()
	%Timetable.show()
	%TimetableScroll.show()
	%BookTitle.text = "船台接应表"
	%TimetableTab.disabled = true
	%MapTab.disabled = false
	%JournalTab.disabled = false
	_refresh_header()
	timetable_opened.emit()


func show_windows(choices: Array[int], at_radio: bool) -> void:
	var schedule := logbook.rescue
	%WindowStatus.text = schedule.journal_line()
	%WindowChoices.visible = at_radio
	%WindowActions.visible = at_radio
	%WhereToBook.visible = not at_radio and schedule.status not in [&"signaling", &"arrived"]
	%ChoicesHeading.visible = at_radio
	%WindowChoices.clear()
	var selected := 0
	for start: int in choices:
		var day := floori(float(start) / RescueEventService.DAY) + 1
		var row: int = %WindowChoices.add_item("第%d天　　 06:00–09:00　　 晴" % day)
		%WindowChoices.set_item_metadata(row, start)
		if schedule.status == &"booked" and start == schedule.start:
			selected = row
	if not choices.is_empty():
		%WindowChoices.select(selected)
	_select_window(selected)
	%CancelWindow.visible = schedule.status == &"booked"


func _select_window(index: int) -> void:
	var schedule := logbook.rescue
	var booked := schedule.status == &"booked"
	%ReserveWindow.text = "改约所选日期" if booked else "预约所选日期"
	%ReserveWindow.disabled = (
		not %WindowChoices.item_count
		or (booked and %WindowChoices.get_item_metadata(index) == schedule.start)
	)


func refresh() -> void:
	_refresh_header()
	var camp_line := String(camp_journal.call()) if camp_journal.is_valid() else ""
	%CampActivity.visible = not camp_line.is_empty()
	%CampActivityText.text = camp_line
	var lines := PackedStringArray()
	for id: StringName in ExpeditionLog.TASKS:
		var complete := logbook.done(id)
		if (
			complete
			or id == &"m_01"
			or (id == &"s_01" and &"note_z02_a" in logbook.read_notes)
			or (
				id == &"s_02"
				and (&"note_z03_b" in logbook.read_notes or &"note_z05_b" in logbook.read_notes)
			)
			or (id == &"m_02" and logbook.done(&"m_01"))
			or (logbook.done(&"m_02") and id in [&"m_03", &"m_04", &"m_05"])
			or (id == &"m_07" and logbook.repaired)
			or (id == &"m_08" and logbook.done(&"m_07"))
			or (id == &"m_09" and logbook.done(&"m_08"))
			or (id == &"m_10" and logbook.done(&"m_09"))
			or (id == &"m_11" and logbook.done(&"m_10"))
			or (id == &"m_06" and logbook.battery_made)
			or (id == &"m_05" and logbook.has_plan(&"bp_battery"))
			or (id == &"m_04" and &"note_z04_a" in logbook.read_notes)
		):
			lines.append(("已完成　" if complete else "待探索　") + String(ExpeditionLog.TASKS[id]))
	if not logbook.done(&"s_04") and logbook.story_page_count() > 0:
		lines.append("潮声的源头　·　手记 %d / 16，搜集十二份并读取封存终端" % logbook.story_page_count())
	if (
		not logbook.done(&"s_02")
		and (&"note_z03_b" in logbook.read_notes or &"note_z05_b" in logbook.read_notes)
	):
		lines.append("撤离诊所：读齐诊所/山腰仓两份医护记录，返回诊所奖励缓存。")
	%Tasks.text = "\n".join(lines)
	%Next.text = (
		"从潮白湾的救生袋取出海图，在背包中阅读。也可以自行探索。"
		if not logbook.done(&"m_01")
		else InputHints.text("到东北岬角，靠近机房控制台按 {interact} 检查。")
	)
	if logbook.done(&"m_02"):
		%Next.text = InputHints.text("已抄录缺件清单。按 {island_map} 查看三个搜寻区域，在这里可随时重读记录。")
	if logbook.done(&"m_02") and logbook.done(&"m_03") and logbook.done(&"m_04"):
		%Next.text = "去冲毁观察站抄工单，按渔具铺维修册建好修理台，备齐材料后装回机组。"
	if logbook.battery_made and logbook.done(&"m_02"):
		%Next.text = "将蓄电组、铜线 4、废金属 6 带回机房。两处校准调查也需完成。"
	if logbook.repaired:
		%Next.text = "06:00 至 19:00 前，去岬灯机房保持联络 12 分钟。暴雨时等天气好转。"
	if logbook.done(&"m_07"):
		%Next.text = InputHints.text("按 {island_map} 找接应海湾。查看红白浮标，在它 12 米内建信号火盆。")
	if logbook.done(&"m_08"):
		%Next.text = (
			logbook.rescue.journal_line()
			if logbook.rescue.status != &"none"
			else "到塔台或营地收听台选择接应日期。"
		)
	%Call.visible = site == &"relay_console" and logbook.repaired and not logbook.done(&"m_07")
	%Install.visible = site == &"relay_console" and not logbook.repaired
	%Records.clear()
	for id: StringName in logbook.read_notes:
		var index: int = %Records.add_item(ExpeditionLog.RECORDS[id][0])
		%Records.set_item_metadata(index, id)
		if open_note == id:
			%Records.select(index)
	if open_note == &"" and not logbook.read_notes.is_empty():
		open_note = logbook.read_notes.back()
		%Records.select(logbook.read_notes.size() - 1)
	if open_note != &"":
		%Records.ensure_current_is_visible()
	%Excerpt.text = (
		InputHints.text(ExpeditionLog.RECORDS[open_note][1])
		if open_note != &""
		else ("已发现救生海图。取到背包中，选择「阅读海图」。" if not logbook.discovered.is_empty() else "读过的手记会保存在这里。")
	)
	%Dials.visible = site == &"marsh_monitor" and not logbook.frequency_known


func show_frequency_result(result: OperationResult, seconds_left: float) -> void:
	match result.code:
		&"ok":
			%Result.text = "频率锁定，已记入日记。"
		&"wrong_frequency":
			%Result.text = "继电器响了一声。合上日记，在岛上等 15 秒后再试。"
		_:
			%Result.text = "继电器正在冷却。合上日记，等 %d 秒。" % ceili(seconds_left)
	refresh()


func _record_selected(index: int) -> void:
	open_note = %Records.get_item_metadata(index)
	%Excerpt.text = InputHints.text(ExpeditionLog.RECORDS[open_note][1])
	%RecordScroll.scroll_vertical = 0


func _refresh_header() -> void:
	%CloseBook.text = InputHints.text("合上 {pause}")
	%JournalTab.text = InputHints.text("日记 {journal}")
	%MapTab.text = InputHints.text("地图 {island_map}")
	%Recall.visible = not on_schedule


func _recall() -> void:
	show_page(false)
	%Excerpt.text = Opening.CONTEXT
	%RecordScroll.scroll_vertical = 0


func _update_map_controls() -> void:
	%ZoomLevel.text = "%d%%" % roundi(%Chart.zoom * 100)


func _show_map_selection(details: Dictionary) -> void:
	%MapSelection.text = details.get("description", details.get("title", ""))
	%MapSideScroll.scroll_vertical = 0


func dismiss() -> void:
	hide()
	site = &""
	closed.emit()

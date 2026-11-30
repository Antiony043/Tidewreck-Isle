extends "res://addons/gut/test.gd"

const PANEL := preload("res://scenes/ui/expedition_panel.tscn")
const SESSION := preload("res://scenes/session/game_session.tscn")
const LAYOUT := preload("res://data/world/island_layout.tres")
const EVENTS := preload("res://src/session/camp_events.gd")


## A detached, read-only presentation fixture: no attach, orders, discovery or world references.
func _event_text_fixture(parent: Node, active := false) -> CampEvents:
	var events: CampEvents = EVENTS.new()
	parent.add_child(events)
	var now := 720.0 if active else 480.0
	assert_true(
		(
			events
			. restore(
				{
					"phase": "active" if active else "warned",
					"now": now,
					"cooldown_until": 0.0,
					"event":
					{
						"kind": "scout",
						"anchor_id": "ui_text_anchor",
						"position": [0.0, 0.0],
						"participants": ["ui_text_participant"],
						"found_at": 480.0,
						"warn_at": 480.0,
						"ready_at": 720.0,
						"started_at": 720.0 if active else -1.0,
						"absent_since": -1.0
					}
				},
				now
			)
			. ok
		)
	)
	return events


func test_journal_camp_activity_queries_live_callable_without_changing_progress() -> void:
	var panel: ExpeditionPanel = autofree(PANEL.instantiate())
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.size = Vector2(1280, 720)
	add_child(panel)
	assert_true(panel.has_node("%CampActivity"), "营地动静需要独立的可滚动日记段落")
	if not panel.has_node("%CampActivity"):
		return
	var logbook := ExpeditionLog.new()
	var before := logbook.to_snapshot()
	var state := {"line": "野犬闻到了食物气味，至少240游戏分钟后可能接近这片区域。", "calls": 0}
	panel.camp_journal = func() -> String:
		state.calls += 1
		return state.line
	panel.present(logbook, LAYOUT, LAYOUT.spawn_cell, [], &"", &"", false)
	assert_true(panel.get_node("%CampActivity").visible)
	assert_eq(panel.get_node("%CampActivityText").text, state.line)
	state.line = ""
	panel.refresh()
	assert_false(panel.get_node("%CampActivity").visible, "idle/pending不留下虚假的预警")
	assert_gte(state.calls, 2)
	assert_eq(logbook.to_snapshot(), before, "读取事件不能当成已读记录、任务或奖励")


func test_hud_uses_one_bounded_scrolling_column_and_keeps_existing_unique_nodes() -> void:
	var scene := SESSION.get_state()
	var nodes: Dictionary[String, StringName] = {}
	for index: int in scene.get_node_count():
		nodes[String(scene.get_node_path(index)).trim_prefix("./")] = scene.get_node_type(index)
	var camps: Array[String] = []
	var intents: Array[String] = []
	for path: String in nodes:
		if path.ends_with("/CampPanel"):
			camps.append(path)
		if path.ends_with("/IntentPanel"):
			intents.append(path)
	assert_eq(camps.size(), 1, "关闭引导后也须有独立警示面板")
	if camps.size() != 1:
		return
	assert_eq(camps[0].get_base_dir(), intents[0].get_base_dir())
	assert_eq(nodes[camps[0].get_base_dir()], &"VBoxContainer")
	assert_eq(nodes[camps[0].get_base_dir().get_base_dir()], &"ScrollContainer")
	assert_true(nodes.has("HUD/BottomBar/Controls"))
	assert_true(nodes.has("HUD/TopBar/Row/PauseButton"))
	assert_true(nodes.has("HUD/Quickbar"))


func test_large_journal_camp_description_stays_in_task_scroll_at_720p() -> void:
	var panel: ExpeditionPanel = autofree(PANEL.instantiate())
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.size = Vector2(1280, 720)
	add_child(panel)
	assert_true(panel.has_node("%CampActivityText"))
	if not panel.has_node("%CampActivityText"):
		return
	panel.camp_journal = func() -> String: return "侦察者记下了火光的位置，至少240游戏分钟后可能接近营地。".repeat(8)
	panel.apply_preferences({"ui_scale": 1.5, "text_scale": 1.4})
	panel.present(ExpeditionLog.new(), LAYOUT, LAYOUT.spawn_cell, [], &"", &"", false)
	await wait_process_frames(4)
	var scroll: ScrollContainer = panel.get_node("%TaskScroll")
	var label: Label = panel.get_node("%CampActivityText")
	assert_true(scroll.is_ancestor_of(label))
	assert_eq(scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED)
	assert_gt(scroll.get_v_scroll_bar().max_value, scroll.size.y)
	assert_lte(label.get_global_rect().end.x, scroll.get_global_rect().end.x)
	assert_true(panel.get_global_rect().encloses(panel.get_node("%CloseBook").get_global_rect()))


func test_guidance_switch_does_not_hide_warning_and_queries_do_not_change_progress() -> void:
	var session: GameSession = autofree(SESSION.instantiate())
	add_child(session)
	session.set_process(false)
	session.player.set_physics_process(false)
	assert_true(session.startup_result.ok)
	var actual := session._wildlife.camp_events
	assert_same(session._journal.camp_journal.get_object(), actual, "SessionFeedback初始化绑定真实日记查询")
	var ui_only := _event_text_fixture(session)
	session._wildlife.camp_events = ui_only
	session._journal.camp_journal = ui_only.journal_line
	var progress := session.expedition.to_snapshot()
	var supplies := session.supplies.inventory.to_snapshot()
	session.guidance_enabled = false
	session._feedback.refresh_guidance()
	assert_false(session.get_node("%IntentPanel").visible)
	assert_true(session.get_node("%CampPanel").visible)
	assert_eq(session.get_node("%CampText").text, ui_only.hud_line())
	assert_true(session.get_node("%HintRail").visible)
	session.guidance_enabled = true
	session._feedback.refresh_guidance()
	assert_true(session.get_node("%IntentPanel").visible)
	session.survival_state.health = 0.0
	session._feedback.refresh_guidance()
	assert_false(session.get_node("%CampPanel").visible)
	assert_false(session.get_node("%HintRail").visible)
	assert_eq(session.expedition.to_snapshot(), progress)
	assert_eq(session.supplies.inventory.to_snapshot(), supplies)
	session._wildlife.camp_events = actual
	session.close()


func test_largest_warning_scrolls_above_quickbar_and_bottom_controls_at_720p() -> void:
	var session: GameSession = autofree(SESSION.instantiate())
	session.set_anchors_preset(Control.PRESET_TOP_LEFT)
	session.size = Vector2(1280, 720)
	add_child(session)
	session.set_process(false)
	session.player.set_physics_process(false)
	var actual := session._wildlife.camp_events
	var ui_only := _event_text_fixture(session, true)
	session._wildlife.camp_events = ui_only
	var preferences := GameSettings.new().defaults()
	preferences.ui_scale = 1.5
	preferences.text_scale = 1.4
	session._feedback.apply_preferences(preferences)
	await wait_process_frames(4)
	var rail: ScrollContainer = session.get_node("%HintRail")
	var camp: Control = session.get_node("%CampPanel")
	var intent: Control = session.get_node("%IntentPanel")
	assert_gte(session.get_node("%CampText").get_theme_font_size("font_size"), 39)
	assert_true(session.get_global_rect().encloses(rail.get_global_rect()))
	assert_lte(
		rail.get_global_rect().end.y, session.get_node("HUD/Quickbar").get_global_rect().position.y
	)
	assert_false(
		rail.get_global_rect().intersects(session.get_node("HUD/BottomBar").get_global_rect())
	)
	assert_lt(camp.get_index(), intent.get_index())
	assert_gt(rail.get_v_scroll_bar().max_value, rail.size.y, "大字完整警示与指引可纵向滚动")
	rail.scroll_vertical = 100000
	await wait_process_frames(2)
	assert_lte(intent.get_global_rect().end.y, rail.get_global_rect().end.y + 1.0)
	session._wildlife.camp_events = actual
	session.close()

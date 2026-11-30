class_name SessionFeedback
extends RefCounted

var _session: GameSession
var _action_feedback: ActionFeedback
var _player_audio: PlayerAudio
var _guidance_refresh := 0.0


func _init(owner: GameSession) -> void:
	_session = owner
	_player_audio = owner.player.get_node("PlayerAudio") as PlayerAudio
	_action_feedback = ActionFeedback.new()
	_action_feedback.name = "ActionFeedback"
	owner.get_node("HUD").add_child(_action_feedback)
	owner._journal.camp_journal = owner._wildlife.camp_events.journal_line


func update(delta: float) -> void:
	(_session.get_node("HUD") as PlayerHUD).advance_notices(delta, _session._simulation_paused())
	_guidance_refresh -= delta
	if _guidance_refresh <= 0.0:
		refresh_guidance()
		_guidance_refresh = 0.5
	# ReservationService owns the running action; supplies.active is its start identity.
	var action := (
		_session.supplies.locks.get_action(_session.supplies.active.action_id)
		if _session.supplies.active != null
		else _session.sleep_controller.action
	)
	_session.player.personal_action = action
	_player_audio.present(action)
	var caption := ""
	if action != null and action.action_type == &"craft":
		caption = CraftingPanel.recipe_title(
			StringName(action.parameters.recipe),
			_session.definitions,
			int(action.parameters.get("batches", 1))
		)
	_action_feedback.present(
		action,
		(
			_session.world_display.position
			+ _session.world_display.world_to_display(_session.player.position)
		),
		_session._simulation_paused(),
		_session.sleep_controller.time_scale,
		caption
	)


func survival_warnings() -> Array[String]:
	var state := _session.survival_state
	var warnings: Array[String] = []
	if state.satiety <= 20.0:
		warnings.append("饥饿")
	if state.hydration <= 20.0:
		warnings.append("缺水")
	if state.rest <= 20.0:
		warnings.append("疲惫")
	if state.cold_stress >= 60.0:
		warnings.append("受寒")
	if state.bleeding_layers() > 0:
		warnings.append("流血 ×%d" % state.bleeding_layers())
	if state.infected:
		warnings.append("感染")
	if state.ointment_minutes > 0.0:
		warnings.append("药膏恢复 · 余%d分钟" % ceili(state.ointment_minutes))
	if state.scent_minutes > 0.0:
		warnings.append("驱味 · 余%d分钟" % ceili(state.scent_minutes))
	if state.poison_minutes > 0.0:
		warnings.append("食物中毒")
	if state.sprain_minutes > 0.0:
		warnings.append("扭伤")
	return warnings


func refresh_input_hints() -> void:
	_session.get_node("HUD/BottomBar/Controls").text = (
		InputHints
		. text(
			(
				"{move_up}{move_left}{move_down}{move_right} 移动　{sprint} 疾跑　{sneak} 潜行　{interact} 交互"
				+ "　{inventory} 背包　{use_item} 使用一份　{crafting} 制作　{building} 建营　{island_map} 地图　{journal} 日记"
			)
		)
	)
	_session.get_node("HUD/TopBar/Row/PauseButton").text = InputHints.text("暂停 {pause}")
	_session.get_node("HUD/TopBar/Row/PauseButton").tooltip_text = (
		_session.get_node("HUD/BottomBar/Controls").text
	)
	_session._journal.get_node("%JournalTab").text = InputHints.text("日记 {journal}")
	_session._journal.get_node("%MapTab").text = InputHints.text("地图 {island_map}")


func refresh_guidance() -> void:
	var camp_line: String = _session._wildlife.camp_events.hud_line()
	_session.get_node("%CampText").text = camp_line
	_session.get_node("%CampPanel").visible = (
		not camp_line.is_empty() and _session.survival_state.health > 0.0
	)
	_session.get_node("%IntentPanel").visible = (
		_session.guidance_enabled and _session.survival_state.health > 0.0
	)
	_session.get_node("%HintRail").visible = (
		_session.get_node("%CampPanel").visible or _session.get_node("%IntentPanel").visible
	)
	if not _session.get_node("%IntentPanel").visible:
		return
	var line: String
	var pack := _session.supplies.inventory.get_inventory(&"pack")
	var first_cache := _session.world_state.entities.get_entity(&"coast_crate_01")
	var fire := false
	var shelter := false
	for building: BuildingState in _session.buildings.facilities.values():
		if building.health <= 0.0:
			continue
		fire = fire or building.definition_id == &"b_firepit"
		shelter = shelter or building.definition_id in [&"b_lean_to", &"b_hut"]
	if _session.survival_state.bleeding_layers() > 0:
		line = "先稳住伤口。背包中的布条或绷带能止血，别带着流血远行。"
	elif _session.survival_state.hydration <= 20.0:
		line = "口渴比探路更紧迫。看看水壶，或沿低处找淡水；生水得先煮沸。"
	elif _session.survival_state.satiety <= 20.0:
		line = "先找点能安全吃的。检查随身干粮，或沿海岸搜集食物；生肉和贝要熟制。"
	elif first_cache != null and not first_cache.opened:
		line = InputHints.text("救生物资散落在船骸附近。靠近高亮目标，按 {interact} 翻找。")
	elif (
		first_cache != null
		and not _session.supplies.inventory.get_inventory(first_cache.instance_id).stacks.is_empty()
	):
		line = "救生袋里还有东西。打开它，用“全部拿取”收好能带走的物资。"
	elif not fire:
		line = InputHints.text("先留一处火种。沿海岸找木料、石头与纤维，按 {building} 看看篝火需要什么。")
	elif not pack.stacks.any(
		func(item: ItemStack) -> bool: return item.definition_id == &"clay_pot"
	):
		line = InputHints.text("可靠饮水要有陶锅。靠近篝火按 {interact}，先点火，再选“烧陶 / 烹饪”制锅、煮淡水。")
	elif not shelter:
		line = "今晚要有遮风的地方。高于潮线的平地适合扎营，别堵住往返的小路。"
	elif not _session.expedition.done(&"m_01"):
		line = InputHints.text("救生物资里的海图也许能辨清方向。在背包阅读，或按 {island_map} 看看已经走过的地方。")
	elif not _session.expedition.tower_seen:
		line = "海图标着东北岬角的中继塔。先备足食水，再沿维护道看看；留下来经营也可以。"
	elif not _session.expedition.repaired:
		line = InputHints.text("塔台可能还有希望。按 {journal} 回看现场记录，也别忘了补充营地的水与燃料。")
	else:
		line = InputHints.text("营地让你有了选择。继续经营，或按 {journal} 整理联络与接应的线索。")
	_session.get_node("%IntentText").text = line


func apply_preferences(values: Dictionary) -> void:
	_session.held_items.release_use()
	_session.guidance_enabled = values.guidance
	_session.pause_unfocused = values.pause_unfocused
	_session.player.sprint_toggle = values.sprint_toggle
	_session.player.sneak_toggle = values.sneak_toggle
	_session._inventory_panel.apply_preferences(values)
	_session._craft_panel.apply_preferences(values)
	_session._journal.apply_preferences(values)
	(_session.get_node("HUD") as PlayerHUD).apply_preferences(values)
	_session._quickbar.apply_preferences(values)
	_action_feedback.apply_preferences(values)
	var scale := float(values.get("ui_scale", 1.0)) * float(values.get("text_scale", 1.0))
	_session.get_node("%CampHeading").add_theme_font_size_override(
		"font_size", roundi(16.0 * scale)
	)
	_session.get_node("%CampText").add_theme_font_size_override("font_size", roundi(19.0 * scale))
	_session.get_node("%IntentText").add_theme_font_size_override("font_size", roundi(16.0 * scale))
	_session.get_node("%IntentPanel/Rows/Heading").add_theme_font_size_override(
		"font_size", roundi(14.0 * scale)
	)
	refresh_guidance()
	refresh_input_hints()
	_session._quickbar.refresh()
	if not _session.pause_unfocused:
		_session.focus_paused = false
	_session._apply_pause()

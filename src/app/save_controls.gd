class_name SaveControls
extends RefCounted

const PANEL := preload("res://scenes/ui/save_panel.tscn")
const LABELS := [
	"手动 1", "手动 2", "手动 3", "手动 4", "手动 5", "自动 1", "自动 2", "自动 3", "快速槽", "安全休息", "离岛前"
]
var app: Node
var panel: Control
var _previous_pause := false
var _confirm_write := false


func _init(owner: Node) -> void:
	app = owner


func open(replace := false) -> void:
	if panel != null:
		return
	var session: GameSession = app.active_session
	var parent: Control = app._menu if session == null else session
	if session != null:
		_previous_pause = session.manual_paused
		session.set_paused(true)
		session.set_process_input(false)
		session.set_process_unhandled_input(false)
	panel = PANEL.instantiate()
	parent.add_child(panel)
	panel.get_node("%Title").text = "世界档案 %d" % app.profile
	panel.get_node("%Location").text = (
		"本地存档 · " + ProjectSettings.globalize_path(app.saves.directory.path_join(str(app.profile)))
	)
	if OS.has_feature("web"):
		panel.get_node("%Location").text = (
			"存档仅在当前浏览器。清除网站数据会删除进度；离开前请保存并稍候。"
			if OS.is_userfs_persistent()
			else "此浏览器无法长期保存。此页内可暂存，刷新或关闭后进度会丢失。"
		)
	panel.get_node("%Back").pressed.connect(close)
	if replace:
		panel.get_node("%Title").text += " · 重新开始？"
		panel.get_node("%Note").text = "此档案已有探索记录。重新开始会替换该档案里的存档和备份。"
		panel.get_node("%Read").hide()
		panel.get_node("%Backup").hide()
		panel.get_node("%Slot").hide()
		panel.get_node("%Write").text = "替换并开始"
		panel.get_node("%Write").pressed.connect(_replace_world)
	else:
		var slots: OptionButton = panel.get_node("%Slot")
		for i: int in LABELS.size():
			var path: String = app.saves.slot_path(app.profile, SaveRepository.SLOTS[i])
			slots.add_item(LABELS[i] + ("　·　已保存" if FileAccess.file_exists(path) else "　·　空"))
		slots.select(SaveRepository.SLOTS.find("quick"))
		slots.item_selected.connect(_selected)
		panel.get_node("%Read").pressed.connect(_load.bind(false))
		panel.get_node("%Backup").pressed.connect(_load.bind(true))
		panel.get_node("%Write").pressed.connect(_save)
		refresh()
	panel.get_node("%Back").grab_focus()


func _selected(_index: int) -> void:
	refresh()


func refresh() -> void:
	_confirm_write = false
	var slot: String = SaveRepository.SLOTS[panel.get_node("%Slot").selected]
	var session: GameSession = app.active_session
	var saved := FileAccess.file_exists(app.saves.slot_path(app.profile, slot))
	panel.get_node("%Read").disabled = not saved
	panel.get_node("%Backup").disabled = not FileAccess.file_exists(
		app.saves.slot_path(app.profile, slot, true)
	)
	panel.get_node("%Write").visible = (
		session != null
		and session.survival_state.health > 0
		and (slot == "quick" or slot.begins_with("manual_"))
	)
	panel.get_node("%Note").text = "读取后回到保存时刻。" if saved else "此槽位还没有存档。"
	if session != null and near_threat(session):
		panel.get_node("%Note").text += "　附近有威胁。"


static func near_threat(session: GameSession) -> bool:
	return session.combat.rest_threats().alert


func _save() -> void:
	var index: int = panel.get_node("%Slot").selected
	var slot: String = SaveRepository.SLOTS[index]
	if not _confirm_write and FileAccess.file_exists(app.saves.slot_path(app.profile, slot)):
		_confirm_write = true
		panel.get_node("%Note").text = "再次点击保存，覆盖此槽。上一份存档会移入备份。"
		return
	var result: OperationResult = app.save_game(slot)
	if result.ok:
		panel.get_node("%Slot").set_item_text(index, LABELS[index] + "　·　已保存")
	refresh()
	panel.get_node("%Note").text = outcome(result, true)


func _load(backup: bool) -> void:
	var slot: String = SaveRepository.SLOTS[panel.get_node("%Slot").selected]
	var result: OperationResult = app.load_game(slot, backup)
	if not result.ok:
		panel.get_node("%Note").text = outcome(result, false)


func _replace_world() -> void:
	var result: OperationResult = app.start_game(true)
	if not result.ok:
		panel.get_node("%Note").text = outcome(result, false)


func outcome(result: OperationResult, saving: bool) -> String:
	if result.ok:
		var msg := "进度已保存。"
		if saving and OS.has_feature("web"):
			msg = ("进度已暂存。离开前请稍候，让浏览器完成保存。" if OS.is_userfs_persistent() else "进度仅在此页暂存；刷新或关闭后会丢失。")
		if saving and app.active_session != null and near_threat(app.active_session):
			msg += "　附近有威胁。"
		return msg
	var errors := {
		&"slot_empty": "此槽位为空。",
		&"damaged_save": "文件已损坏，可选同槽备份。",
		&"damaged_existing_slot": "原文件损坏，请另选手动槽保存，或读取备份。",
		&"unsupported_save_version": "此版本不能读取该存档。",
		&"invalid_equipment": "装备或背包记录不一致，原存档与当前进度已保留。",
		&"invalid_fauna": "动物群或刷新记录不一致，原存档与当前进度已保留。",
		&"invalid_ranged": "弓箭或落箭记录不一致，原存档与当前进度已保留。",
		&"invalid_portable_lights": "便携照明或燃料记录不一致，原存档与当前进度已保留。",
		&"cannot_save": "当前无法保存。",
		&"write_failed":
		"保存失败，请检查浏览器存储空间与网站权限。" if OS.has_feature("web") else "无法写入存档，请检查目录权限和磁盘空间。"
	}
	return errors.get(result.code, "操作失败 · " + String(result.code))


func close() -> void:
	if panel == null:
		return
	panel.hide()
	panel.get_parent().remove_child(panel)
	panel.queue_free()
	panel = null
	var session: GameSession = app.active_session
	if session != null:
		session.held_items.release_use()
		session.set_process_input(true)
		session.set_process_unhandled_input(true)
		session.set_paused(_previous_pause)
	else:
		app._menu.get_node("%StartButton").grab_focus()

extends Control

signal quit_requested(exit_code: int)
signal start_requested

var _status_override := false


func _ready() -> void:
	for i: int in range(1, 4):
		%Profile.add_item("世界档案 %d" % i, i)
	%StartButton.grab_focus()
	refresh_input_hints()
	_apply_text_sizes()
	resized.connect(queue_redraw)
	%ArtArea.resized.connect(queue_redraw)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready():
		_apply_text_sizes()


func _apply_text_sizes() -> void:
	var scale := float(get_theme_default_font_size()) / 24.0
	for label: Label in [%Category, %Status, %IslandCaption]:
		label.add_theme_font_size_override("font_size", roundi(20 * scale))
	%Title.add_theme_font_size_override("font_size", roundi(58 * scale))


func refresh_input_hints() -> void:
	if _status_override:
		return
	if OS.has_feature("web"):
		%Status.text = (
			"存档仅在当前浏览器 · 保存与读取请用暂停菜单" if OS.is_userfs_persistent() else "此浏览器无法长期保存 · 刷新或关闭后进度会丢失"
		)
	else:
		%Status.text = InputHints.text("{quick_save} 快速保存　·　{quick_load} 读取快速槽")


func show_error(message: String) -> void:
	_status_override = true
	%Status.text = message
	# Wait for the wrapping label and then the scroll range to finish layout.
	await get_tree().process_frame
	await get_tree().process_frame
	%MenuScroll.ensure_control_visible(%Status)


func _on_start_pressed() -> void:
	start_requested.emit()


func _on_quit_pressed() -> void:
	quit_requested.emit(0)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("10252c"))

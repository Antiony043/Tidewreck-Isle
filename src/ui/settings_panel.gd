class_name SettingsPanel
extends Control

signal closed
signal capture_changed(capturing: bool)

var settings: GameSettings
var draft: Dictionary = {}
var _fields: Dictionary = {}
var _binding_buttons: Dictionary = {}
var _capture_action: StringName = &""
var _conflict_action: StringName = &""
var _conflict_key := 0
var _display_seconds := 0.0
var _resolutions: Array[Vector2i] = []


func setup(service: GameSettings) -> void:
	settings = service


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	set_process(false)
	%Apply.pressed.connect(apply)
	%Cancel.pressed.connect(cancel)
	%Defaults.pressed.connect(_restore_defaults)
	%Keep.pressed.connect(_keep_display)
	%Revert.pressed.connect(_revert_display)
	%Swap.pressed.connect(_swap_binding)
	%KeepBinding.pressed.connect(_cancel_conflict)
	_build_fields()


func open() -> void:
	draft = settings.snapshot()
	_refresh()
	%Status.text = "应用后保存到本机；取消将丢弃尚未应用的修改。"
	show()
	%Cancel.grab_focus()


func cancel() -> void:
	if settings.display_confirmation_pending():
		_revert_display()
	_stop_capture()
	%Conflict.hide()
	draft = settings.snapshot()
	hide()
	closed.emit()


func apply() -> void:
	var error := settings.apply_settings(draft, get_window())
	if error != OK:
		%Status.text = "设置未能保存（错误 %d），请检查可用空间与设置内容。" % error
		return
	settings.apply_ui(self)
	%Status.text = "设置已应用并保存。"
	if settings.display_confirmation_pending():
		_display_seconds = 15.0
		%DisplayConfirm.show()
		%Apply.disabled = true
		set_process(true)
		%Keep.grab_focus()
		_update_countdown()


func begin_rebind(action: StringName) -> void:
	_capture_action = action
	capture_changed.emit(true)
	%Status.text = "请按下「%s」的新按键；Esc 取消。" % GameSettings.ACTION_LABELS[action]
	_binding_buttons[action].text = "等待按键…"


func is_capturing_input() -> bool:
	return not _capture_action.is_empty()


func blocks_gameplay_input() -> bool:
	return visible


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if is_capturing_input():
		get_viewport().set_input_as_handled()
		var key: int = event.physical_keycode if event.physical_keycode else event.keycode
		if key == KEY_ESCAPE:
			_stop_capture()
			_refresh()
			%Status.text = "已取消重绑定。"
			return
		if (
			(event.alt_pressed and key != KEY_ALT)
			or event.meta_pressed
			or (event.ctrl_pressed and key != KEY_CTRL)
			or (event.shift_pressed and key != KEY_SHIFT)
		):
			%Status.text = "请使用单个按键；系统组合键不会用于游戏绑定。"
			return
		var action := _capture_action
		_stop_capture()
		var conflict := settings.binding_conflict(draft, action, key)
		if not conflict.is_empty():
			_conflict_action = action
			_conflict_key = key
			%ConflictText.text = (
				"%s 已用于「%s」。交换相关操作的按键？"
				% [OS.get_keycode_string(key), GameSettings.ACTION_LABELS[conflict]]
			)
			%Conflict.show()
			%KeepBinding.grab_focus()
		else:
			settings.rebind(draft, action, key)
			%Status.text = "按键已修改，点击应用后生效。"
		_refresh()
	elif event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if %DisplayConfirm.visible:
			_revert_display()
		elif %Conflict.visible:
			_cancel_conflict()
		else:
			cancel()


func _unhandled_input(_event: InputEvent) -> void:
	if visible:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_display_seconds -= delta
	if _display_seconds <= 0.0:
		_revert_display()
	else:
		_update_countdown()


func _build_fields() -> void:
	var display := _category("显示")
	_option(display, "窗口模式", "window_mode", ["窗口", "全屏"], ["windowed", "fullscreen"])
	_resolutions = settings.supported_resolutions()
	var labels: Array = []
	for resolution: Vector2i in _resolutions:
		labels.append("%d × %d" % [resolution.x, resolution.y])
	_option(display, "窗口分辨率", "resolution", labels, _resolutions)
	_check(display, "垂直同步（VSync）", "vsync")
	_option(
		display,
		"帧率上限",
		"fps_limit",
		["不限", "30 FPS", "60 FPS", "120 FPS", "144 FPS", "240 FPS"],
		GameSettings.FPS_LIMITS
	)
	_note(display, "分辨率作用于窗口模式；显示模式与分辨率修改须在15秒内确认。")
	var audio := _category("音频")
	_volume(audio, "主音量", "master_volume")
	_volume(audio, "音乐", "music_volume")
	_volume(audio, "环境", "ambient_volume")
	_volume(audio, "效果音量", "effects_volume")
	_volume(audio, "界面音效", "ui_volume")
	_note(audio, "各分组独立调节；主音量影响所有声音。应用后保存，取消保留原设置。")
	var input := _category("输入")
	_check(input, "疾跑：按一次切换（关闭则按住）", "sprint_toggle")
	_check(input, "潜行：按一次切换（关闭则按住）", "sneak_toggle")
	_note(input, "点击按键重新绑定。冲突时可交换；Esc保留用于关闭面板与暂停。")
	for action: StringName in settings.defaults().bindings:
		var button := Button.new()
		button.pressed.connect(begin_rebind.bind(action))
		_row(input, GameSettings.ACTION_LABELS[action], button)
		_binding_buttons[action] = button
	_note(input, "使用一份与旋转建筑处于不同情境，可共用按键。方向键仍可作为移动备用键。")
	var interface := _category("界面与辅助")
	_option(interface, "界面大小", "ui_scale", ["100%", "125%", "150%"], GameSettings.UI_SCALES)
	_option(interface, "文字大小", "text_scale", ["标准", "较大 120%", "大字 140%"], GameSettings.TEXT_SCALES)
	_check(interface, "显示近期目标与操作引导", "guidance")
	_check(interface, "切换到其他窗口时自动暂停", "pause_unfocused")
	_note(interface, "当前没有屏幕震动或全屏闪光效果。设置独立于世界存档，读档不会覆盖。")


func _category(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	%Categories.add_child(scroll)
	var contents := VBoxContainer.new()
	contents.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	contents.add_theme_constant_override("separation", 16)
	scroll.add_child(contents)
	return contents


func _row(parent: VBoxContainer, title: String, control: Control) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)


func _option(
	parent: VBoxContainer, title: String, key: String, labels: Array, options: Array
) -> void:
	var option := OptionButton.new()
	for label: String in labels:
		option.add_item(label)
	option.item_selected.connect(func(index: int) -> void: draft[key] = options[index])
	_row(parent, title, option)
	_fields[key] = {"control": option, "options": options}


func _check(parent: VBoxContainer, title: String, key: String) -> void:
	var check := CheckButton.new()
	check.text = "开启"
	check.toggled.connect(func(pressed: bool) -> void: draft[key] = pressed)
	_row(parent, title, check)
	_fields[key] = {"control": check}


func _volume(parent: VBoxContainer, title: String, key: String) -> void:
	var column := VBoxContainer.new()
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.custom_minimum_size.y = 30
	var percent := Label.new()
	slider.value_changed.connect(
		func(value: float) -> void:
			draft[key] = value
			percent.text = "%d%%" % roundi(value * 100)
	)
	column.add_child(slider)
	column.add_child(percent)
	_row(parent, title, column)
	_fields[key] = {"control": slider, "percent": percent}


func _note(parent: VBoxContainer, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", Color("b5c9c2"))
	parent.add_child(label)


func _refresh() -> void:
	settings.apply_ui(self)
	for key: String in _fields:
		var field: Dictionary = _fields[key]
		var control: Control = field.control
		if control is OptionButton:
			control.select(maxi(0, field.options.find(draft[key])))
		elif control is CheckButton:
			control.set_pressed_no_signal(draft[key])
		elif control is HSlider:
			control.set_value_no_signal(draft[key])
			field.percent.text = "%d%%" % roundi(float(draft[key]) * 100)
	for action: StringName in _binding_buttons:
		var keys := PackedStringArray()
		for key: int in draft.bindings[action]:
			keys.append(OS.get_keycode_string(key))
		_binding_buttons[action].text = " / ".join(keys)


func _restore_defaults() -> void:
	draft = settings.defaults()
	_refresh()
	%Status.text = "已载入默认值；点击应用后保存，取消可保留原设置。"


func _stop_capture() -> void:
	_capture_action = &""
	capture_changed.emit(false)


func _swap_binding() -> void:
	var error := settings.rebind(draft, _conflict_action, _conflict_key, true)
	%Conflict.hide()
	%Status.text = ("已交换按键，点击应用后生效。" if error == OK else "该交换仍有按键冲突，请选择其他按键。")
	_refresh()


func _cancel_conflict() -> void:
	%Conflict.hide()
	%Status.text = "保留原按键。"


func _keep_display() -> void:
	var error := settings.confirm_display()
	if error != OK:
		%Status.text = "保存失败（错误 %d）；显示设置仍将在倒计时结束后还原。" % error
		return
	_end_display_confirmation()
	%Status.text = "已保留显示设置并保存。"


func _revert_display() -> void:
	settings.revert_display()
	_end_display_confirmation()
	draft = settings.snapshot()
	_refresh()
	%Status.text = "已还原显示修改之前的设置。"


func _end_display_confirmation() -> void:
	%DisplayConfirm.hide()
	%Apply.disabled = false
	set_process(false)


func _update_countdown() -> void:
	%DisplayText.text = "画面显示是否正常？%d 秒内确认，否则自动还原。" % ceili(_display_seconds)

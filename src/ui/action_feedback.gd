class_name ActionFeedback
extends PanelContainer

const CLOCK := preload("res://src/world/world_clock.gd")
const NAMES := {
	&"search": "翻找物资",
	&"skin": "剥取材料",
	&"eat": "进食",
	&"drink": "饮水",
	&"treatment": "处理伤口",
	&"medicate": "用药",
	&"apply_scent": "使用驱味包",
	&"craft": "手工制作",
	&"build": "搭建设施",
	&"garden": "照料作物",
	&"transfer_water": "转移水",
	&"facility_craft": "准备生产",
	&"load_fuel": "添加燃料",
	&"load_bait": "添加鱼饵",
	&"snare_hunt": "处理套索",
	&"dismantle": "拆除回收",
	&"repair_facility": "修理设施",
	&"contact": "保持联络",
	&"board": "登上接应艇",
	&"install": "安装部件",
	&"sleep": "休息",
	&"tend_fire": "引燃火种",
	&"fell_tree": "伐木",
	&"mine": "采矿"
}

var title := Label.new()
var progress := ProgressBar.new()
var instruction := Label.new()
var _rows := VBoxContainer.new()
var _style := StyleBoxFlat.new()
var _screen_position := Vector2.ZERO
var _ui_scale := 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style.bg_color = Color("10272bf5")
	_style.border_color = Color("cdb581")
	add_theme_stylebox_override("panel", _style)
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rows)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_color_override("font_color", Color("f3e0b4"))
	_rows.add_child(title)
	progress.show_percentage = false
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rail := StyleBoxFlat.new()
	rail.bg_color = Color("32494b")
	progress.add_theme_stylebox_override("background", rail)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("c7d99b")
	progress.add_theme_stylebox_override("fill", fill)
	_rows.add_child(progress)
	instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instruction.add_theme_color_override("font_color", Color("a8bcb3"))
	_rows.add_child(instruction)
	resized.connect(_place)
	apply_preferences({"ui_scale": 1.0, "text_scale": 1.0})
	visible = false


func apply_preferences(values: Dictionary) -> void:
	var ui_scale := float(values.ui_scale)
	_ui_scale = ui_scale
	var font_scale := ui_scale * float(values.text_scale)
	_style.set_border_width_all(maxi(1, roundi(ui_scale)))
	_style.content_margin_left = 12 * ui_scale
	_style.content_margin_right = 12 * ui_scale
	_style.content_margin_top = 8 * ui_scale
	_style.content_margin_bottom = 8 * ui_scale
	_rows.add_theme_constant_override("separation", roundi(5 * ui_scale))
	title.add_theme_font_size_override("font_size", roundi(18 * font_scale))
	instruction.add_theme_font_size_override("font_size", roundi(14 * font_scale))
	progress.custom_minimum_size = Vector2(210, 9) * ui_scale
	size = get_combined_minimum_size()


func present(
	action: PersonalActionState,
	screen_position: Vector2,
	paused: bool,
	time_scale := 1.0,
	caption := ""
) -> void:
	visible = action != null and not action.settled
	if not visible:
		return
	var seconds := action.remaining_duration
	if action.clock_unit == &"game_minutes":
		seconds *= CLOCK.REAL_SECONDS_PER_GAME_MINUTE / time_scale
	title.text = (
		"%s  ·  %s"
		% [
			caption if not caption.is_empty() else NAMES[action.action_type],
			"已暂停" if paused else "%.1f 秒" % seconds
		]
	)
	progress.value = action.progress_ratio() * 100.0
	instruction.text = (
		"%s 取消%s"
		% [InputHints.label(&"interact"), "" if action.action_type == &"sleep" else "  ·  移动可中断"]
	)
	_screen_position = screen_position
	size = get_combined_minimum_size()
	_place()


func _place() -> void:
	# The right hint rail is wider than the left status card; bias into their open gap.
	position = _screen_position - Vector2(size.x * 0.5 + 12 * _ui_scale, size.y + 80)
	position = position.clamp(Vector2(8, 8), (get_parent() as Control).size - size - Vector2(8, 8))

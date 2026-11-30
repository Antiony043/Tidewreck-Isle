class_name PlayerHUD
extends Control

const ICONS := preload("res://assets/ui/status_icons.svg")
const PRIMARY := {
	&"health": ["生命", 0, "d78375"],
	&"satiety": ["饱腹", 1, "d6b578"],
	&"hydration": ["水分", 2, "7ebcc6"],
	&"rest": ["精力", 3, "a6bf92"]
}
var _meters: Dictionary[StringName, ProgressBar] = {}
var _numbers: Dictionary[StringName, Label] = {}
var _fills: Dictionary[StringName, StyleBoxFlat] = {}
var _ui_scale := 1.0
var _font_scale := 1.0
var _last_message := ""
var _notice_left := 0.0
@onready var _stats: PanelContainer = $SurvivalPanel
@onready var _grid: GridContainer = $SurvivalPanel/Rows/Stats
@onready var _secondary: HBoxContainer = %SecondaryStats
@onready var _warning: Label = %SurvivalWarning
@onready var _top: PanelContainer = $TopBar
@onready var _bottom: VBoxContainer = $BottomBar
@onready var _message: Label = %Message


func _ready() -> void:
	for field: StringName in PRIMARY:
		var definition: Array = PRIMARY[field]
		var tile := VBoxContainer.new()
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_grid.add_child(tile)
		var header := HBoxContainer.new()
		header.name = "Header"
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(header)
		var icon := TextureRect.new()
		var texture := AtlasTexture.new()
		texture.atlas = ICONS
		texture.region = Rect2(int(definition[1]) * 16, 0, 16, 16)
		icon.texture = texture
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(icon)
		var title := Label.new()
		title.name = "Title"
		title.text = definition[0]
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(title)
		var number := Label.new()
		number.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(number)
		_numbers[field] = number
		var meter := ProgressBar.new()
		meter.show_percentage = false
		meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rail := StyleBoxFlat.new()
		rail.bg_color = Color("314744")
		meter.add_theme_stylebox_override("background", rail)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(definition[2])
		meter.add_theme_stylebox_override("fill", fill)
		tile.add_child(meter)
		_meters[field] = meter
		_fills[field] = fill
	for label_name: String in ["Stamina", "Wetness", "Cold"]:
		var label := Label.new()
		label.name = label_name
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_secondary.add_child(label)
	resized.connect(_layout)
	for control: Control in [_stats, _top, _bottom, %Quickbar, %RescueNotice]:
		control.minimum_size_changed.connect(_layout, CONNECT_DEFERRED)
	apply_preferences({"ui_scale": 1.0, "text_scale": 1.0})


func apply_preferences(values: Dictionary) -> void:
	_ui_scale = float(values.ui_scale)
	_font_scale = _ui_scale * float(values.text_scale)
	for panel: PanelContainer in [_stats, _top]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("142724ed")
		style.border_color = Color("7d9078")
		style.set_border_width_all(1)
		style.content_margin_left = 8.0 * _ui_scale
		style.content_margin_right = 8.0 * _ui_scale
		style.content_margin_top = 6.0 * _ui_scale
		style.content_margin_bottom = 6.0 * _ui_scale
		panel.add_theme_stylebox_override("panel", style)
	_grid.add_theme_constant_override("h_separation", roundi(8 * _ui_scale))
	_grid.add_theme_constant_override("v_separation", roundi(6 * _ui_scale))
	for tile: VBoxContainer in _grid.get_children():
		tile.custom_minimum_size.x = 126.0 * _ui_scale
		tile.add_theme_constant_override("separation", roundi(2 * _ui_scale))
		var header: HBoxContainer = tile.get_node("Header")
		header.add_theme_constant_override("separation", roundi(4 * _ui_scale))
		(header.get_child(0) as Control).custom_minimum_size = Vector2(16, 16) * _ui_scale
		for label: Label in [header.get_child(1), header.get_child(2)]:
			label.add_theme_font_size_override("font_size", roundi(14 * _font_scale))
	for meter: ProgressBar in _meters.values():
		meter.custom_minimum_size.y = 4.0 * _ui_scale
	for label: Label in _secondary.get_children():
		label.add_theme_font_size_override("font_size", roundi(12 * _font_scale))
	_secondary.add_theme_constant_override("separation", roundi(10 * _ui_scale))
	for label: Control in [
		%Clock, %Slice, %Environment, %SavePending, %SurvivalWarning, %RescueNotice
	]:
		label.add_theme_font_size_override("font_size", roundi(14 * _font_scale))
	%Prompt.add_theme_font_size_override("font_size", roundi(16 * _font_scale))
	_message.add_theme_font_size_override("font_size", roundi(14 * _font_scale))
	$TopBar/Row/PauseButton.add_theme_font_size_override("font_size", roundi(14 * _font_scale))
	_layout.call_deferred()


func present(state: SurvivalState, stamina_limit: float) -> void:
	for field: StringName in PRIMARY:
		var value := float(state.get(field))
		_meters[field].value = value
		_numbers[field].text = str(roundi(value))
		var danger := value <= 20.0
		_fills[field].bg_color = Color("ef9879") if danger else Color(PRIMARY[field][2])
		_numbers[field].add_theme_color_override(
			"font_color", Color("ffc49a") if danger else Color("e8e7d5")
		)
	var stamina: Label = _secondary.get_node("Stamina")
	stamina.visible = state.stamina < stamina_limit - 0.5 or stamina_limit < 99.5
	stamina.text = "体力 %d/%d" % [roundi(state.stamina), roundi(stamina_limit)]
	var wet: Label = _secondary.get_node("Wetness")
	wet.visible = state.wetness > 0.5
	wet.text = "湿度 %d" % roundi(state.wetness)
	var cold: Label = _secondary.get_node("Cold")
	cold.visible = state.cold_stress > 0.5
	cold.text = "受寒 %d" % roundi(state.cold_stress)
	_secondary.visible = stamina.visible or wet.visible or cold.visible
	var complete := _warning.text
	var brief: Array[String] = []
	for part: String in complete.split(" · "):
		if not part.begins_with("余") and not part.is_empty():
			brief.append(part)
	_warning.text = " · ".join(brief)
	_warning.tooltip_text = complete
	_warning.visible = not _warning.text.is_empty()
	_stats.tooltip_text = %SurvivalStats.text + "\n" + %SurvivalStats.tooltip_text
	if not complete.is_empty():
		_stats.tooltip_text += "\n" + complete
	%RescueNotice.visible = not %RescueNotice.text.is_empty()


func advance_notices(delta: float, paused: bool) -> void:
	if _message.text != _last_message:
		_last_message = _message.text
		_notice_left = 7.0 if not _last_message.is_empty() else 0.0
	if not paused:
		_notice_left = maxf(0.0, _notice_left - delta)
	if _notice_left == 0.0 and not _message.text.is_empty():
		_message.text = ""
		_last_message = ""
	_message.visible = not _message.text.is_empty()


func _layout() -> void:
	if not is_node_ready():
		return
	var margin := 12.0 * _ui_scale
	var left_width := 276.0 * _ui_scale
	_stats.position = Vector2(margin, margin)
	_stats.size = Vector2(left_width, 0)
	var right_width := 290.0 * _ui_scale
	_top.position = Vector2(size.x - margin - right_width, margin)
	_top.size = Vector2(right_width, 0)
	var bar: Quickbar = %Quickbar
	bar.size = bar.get_combined_minimum_size()
	bar.position = Vector2(margin, size.y - margin - bar.size.y)
	_bottom.size = Vector2(minf(560.0 * _ui_scale, size.x * 0.52), 0)
	_bottom.position = Vector2(margin, bar.position.y - _bottom.size.y - 8.0 * _ui_scale)
	var rescue: Label = %RescueNotice
	rescue.position = Vector2(_top.position.x, _top.position.y + _top.size.y + 8 * _ui_scale)
	rescue.size = Vector2(right_width, 0)
	var rail: ScrollContainer = %HintRail
	rail.position = Vector2(size.x - margin - 300 * _ui_scale, rescue.position.y)
	if rescue.visible:
		rail.position.y += rescue.size.y + 8 * _ui_scale
	rail.size = Vector2(300 * _ui_scale, maxf(40, bar.position.y - rail.position.y - 12))

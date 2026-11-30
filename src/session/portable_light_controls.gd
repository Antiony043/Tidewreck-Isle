class_name PortableLightControls
extends Node2D

var glow := PointLight2D.new()
var _sprite := Sprite2D.new()
var _session: GameSession
var _panel: InventoryPanel


func attach(session: GameSession, panel: InventoryPanel) -> void:
	_session = session
	_panel = panel
	z_index = 5
	glow.texture = preload("res://assets/sprites/tiles/fire_glow.tres")
	glow.energy = 0.8
	add_child(glow)
	_sprite.texture = preload("res://assets/sprites/tiles/carried_lights.svg")
	_sprite.hframes = 4
	add_child(_sprite)
	panel.lights = session.supplies.lights
	panel.light_toggle_requested.connect(_toggle_inventory)
	session.supplies.advance_lighting = advance
	session.supplies.lights.changed.connect(_refresh)
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func exposed_storm() -> bool:
	return (
		_session.grid.space_at(_session.grid.world_to_cell(_session.player.position)) == &"surface"
		and _session.weather.storm_elapsed(_session.world_clock.game_minutes) >= 10.0
		and _session.buildings.shelter_at(_session.player.position, true) == &""
	)


func advance(minutes: float) -> void:
	var was_lit := _session.supplies.lights.lit
	var exposed := exposed_storm()
	_session.supplies.lights.advance(minutes, exposed)
	if was_lit and not _session.supplies.lights.lit:
		_session._message.text = "暴雨浸湿了露天照明，已熄灭，剩余燃料保留。" if exposed else "照明燃料已用尽；换一支火炬，或给提灯补充木炭。"
	_refresh()


func _refresh() -> void:
	position = _session.player.position
	var item := _session.supplies.lights.current_item()
	var on := item != null and _session.supplies.lights.lit
	glow.enabled = on
	_sprite.visible = item != null
	_session.facilities.set_carried_light(on, position)
	if item != null:
		_sprite.frame = (0 if item.definition_id == &"torch" else 2) + int(on)
		_sprite.position = Vector2(
			7 if _session.player.get_node("Visual").flip_h else -7,
			-8 if item.definition_id == &"torch" else -2
		)
		glow.texture_scale = PortableLights.RADIUS[item.definition_id] * WorldGrid.CELL_SIZE / 48.0


func toggle() -> OperationResult:
	var item := _session.supplies.lights.current_item()
	var empty_lantern := (
		item != null
		and item.definition_id == &"lantern"
		and _session.supplies.lights.fuel(item.instance_id) <= 0.0
	)
	var result := _session.supplies.lights.toggle(exposed_storm())
	if result.ok:
		_session._message.text = "照明已关闭，剩余燃料保留。"
		if _session.supplies.lights.lit:
			var definition: ItemDefinition = _session.definitions.get_definition(item.definition_id)
			_session._message.text = (
				("已加入木炭1。" if empty_lantern else "")
				+ (
					"%s已点亮，剩余%d分钟。"
					% [
						definition.resource_name,
						ceili(_session.supplies.lights.fuel(item.instance_id))
					]
				)
			)
	else:
		_session._message.text = (
			{
				&"no_portable_light": InputHints.text("先在背包拿起火炬或腰挂提灯，再按 {toggle_light} 开关。"),
				&"needs_charcoal": "随身缺少木炭1，提灯尚未点亮。",
				&"spent_torch": "火炬已经燃尽，请收起并换一支。",
				&"exposed_storm": "暴雨已浸湿露天照明，到木屋内再点亮。",
				&"reserved_items": "这件照明正在用于其他作业，暂不能点亮。"
			}
			. get(result.code, "暂时无法切换照明。")
		)
	return result


func _toggle_inventory(id: StringName) -> void:
	if not _panel.visible or _session.manual_paused or _session.focus_paused:
		return
	if id != _session.supplies.equipment._slots[&"light"]:
		return
	toggle()
	_session._show_inventory(_panel.other_id)
	_panel.select_pack_item(id)
	_panel.get_node("%Notice").text += "\n" + _session._message.text
	_panel.get_node("%Use").grab_focus()

class_name EquipmentControls
extends RefCounted

var _session: GameSession
var _panel: InventoryPanel


func _init(session: GameSession, panel: InventoryPanel) -> void:
	_session = session
	_panel = panel
	panel.equipment = session.supplies.equipment
	panel.equip_requested.connect(_toggle)


func _toggle(id: StringName) -> void:
	if not _panel.visible or _session.manual_paused or _session.focus_paused:
		return
	var result := _session.supplies.equipment.toggle(id)
	if not result.ok:
		_panel.show_error(result.code)
		return
	_session.supplies.lights.equipment_changed()
	_session._update_load()
	_session._show_inventory(_panel.other_id)
	_panel.select_pack_item(id)
	_panel.get_node("%EquipGear").grab_focus()

class_name CaveControls
extends RefCounted

signal feedback(message: String)

var _session: GameSession


static func upgrade_snapshot(session: GameSession, data: Dictionary) -> bool:
	if not data.world.get("entities") is Array:
		return false
	data["space"] = "surface"
	if data.get("expedition") is Dictionary:
		data.expedition["caves"] = {}
	for entry: Dictionary in session.world_state.to_snapshot().entities:
		if entry.kind != "cave_exit":
			continue
		if not data.world.entities.any(
			func(row: Variant) -> bool: return row is Dictionary and row.get("id") == entry.id
		):
			data.world.entities.append(entry)
	if data.get("wildlife") is Dictionary and data.wildlife.get("spawns") is Dictionary:
		for key: String in session.island_layout.listener_spawns:
			var cell: Vector2i = session.island_layout.listener_spawns[key]
			if session.grid.space_at(cell) != &"surface" and not data.wildlife.spawns.has(key):
				data.wildlife.spawns[key] = {"generation": 0, "due": 0.0}
	return true


func _init(session: GameSession) -> void:
	_session = session


func location_name() -> String:
	var cell := _session.grid.world_to_cell(_session.player.position)
	var cave := _session.island_layout.cave_at(cell)
	return String(cave.name) if not cave.is_empty() else _session.island_layout.region_at(cell)


func local_environment(environment: Dictionary) -> Dictionary:
	if _session.grid.space_at(_session.grid.world_to_cell(_session.player.position)) != &"surface":
		environment.temperature = 16.0
		environment.rain = false
		environment.daylight = false
	return environment


func hint(target_id: StringName) -> String:
	var layout := _session.island_layout
	var portal := layout.portal_for(target_id)
	if target_id == StringName(portal.inside_exit):
		return _session.world_state.entities.get_entity(target_id).display_name
	var cave := layout.cave_at(portal.inside_cell)
	for other: Dictionary in cave.portals:
		if other != portal:
			var exit := _session.world_state.entities.get_entity(StringName(other.inside_exit))
			return "进入%s · %s" % [cave.name, exit.display_name.trim_prefix("返回")]
	return "进入" + String(cave.name)


func traverse(target_id: StringName) -> OperationResult:
	var s := _session
	if s.supplies.active != null or s.sleep_controller.action != null or s.combat.swing_left > 0.0:
		feedback.emit("先完成当前动作。")
		return OperationResult.failure(&"action_busy")
	var portal := s.island_layout.portal_for(target_id)
	var destination: Vector2
	if target_id == StringName(portal.surface_anchor):
		destination = s.grid.cell_to_world(portal.inside_cell)
	else:
		destination = s.world_state.entities.get_entity(StringName(portal.surface_anchor)).position
	if not s.grid.is_walkable(s.grid.world_to_cell(destination)):
		feedback.emit("通道出口被挡住了，请从另一端返回。")
		return OperationResult.failure(&"blocked_exit")
	s.combat.ranged.cancel_input()
	s.combat.set_guard(false, Vector2.ZERO, &"")
	s.player.position = destination
	s.player.velocity = Vector2.ZERO
	s.player._sync_render_position()
	s.player.reset_physics_interpolation()
	s.interaction.clear_focus()
	s.selected_target = &""
	s._island.selected = null
	s._island.cave_view.sync_view()
	s.expedition.observe_cave(destination, s.grid)
	s.refresh_survival_hud()
	feedback.emit(hint(target_id))
	return OperationResult.success()

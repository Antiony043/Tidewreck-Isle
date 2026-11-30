extends Node

const MAIN_MENU_SCENE: PackedScene = preload("res://scenes/ui/main_menu.tscn")
const ENDING_SCENE: PackedScene = preload("res://scenes/ui/departure_ending.tscn")
const SESSION_SCENE: PackedScene = preload("res://scenes/session/game_session.tscn")
const SETTINGS_SCENE: PackedScene = preload("res://scenes/ui/settings_panel.tscn")
const OPENING_SCENE: PackedScene = preload("res://scenes/ui/opening.tscn")
@export var content_catalog: ContentCatalog = preload("res://data/catalog.tres")
@export var island_layout: IslandLayout = preload("res://data/world/island_layout.tres")
@export var settings_path := "user://settings.cfg"
@export var opening_enabled := true
var settings := GameSettings.new()
var settings_panel: SettingsPanel
var active_session: GameSession
var saves := SaveRepository.new()
var profile := 1
var _auto_serial := -1
var _ending: Control
var _menu: Control
var _files: SaveControls
var _opening: Opening
var _soundscape := Soundscape.new()


func _ready() -> void:
	var settings_error := settings.setup(settings_path)
	_menu = MAIN_MENU_SCENE.instantiate()
	_menu.quit_requested.connect(_on_quit_requested)
	_menu.start_requested.connect(_on_start)
	add_child(_menu)
	settings.apply_ui(_menu)
	_menu.get_node("%SettingsButton").pressed.connect(open_settings)
	var layer := CanvasLayer.new()
	layer.name = "SettingsLayer"
	layer.layer = 50
	add_child(layer)
	settings_panel = SETTINGS_SCENE.instantiate()
	settings_panel.setup(settings)
	layer.add_child(settings_panel)
	settings_panel.closed.connect(_settings_closed)
	settings.changed.connect(_settings_changed)
	get_tree().node_added.connect(_route_audio_node)
	var opening_layer := CanvasLayer.new()
	opening_layer.name = "OpeningLayer"
	opening_layer.layer = 40
	add_child(opening_layer)
	_opening = OPENING_SCENE.instantiate()
	opening_layer.add_child(_opening)
	_opening.finished.connect(_opening_finished)
	if settings_error != OK:
		_menu.show_error("设置文件未能读取，已使用默认设置；原文件未改动。")
	_files = SaveControls.new(self)
	_menu.get_node("%Profile").item_selected.connect(_select_profile)
	_menu.get_node("%ReturnIsland").pressed.connect(_return_to_island)
	_select_profile(0)
	_menu.get_node("%LoadButton").pressed.connect(_files.open)
	_soundscape.setup(self)
	add_child(_soundscape)
	if OS.has_feature("web"):
		get_window().focus_entered.connect(_sync_web_window_focus)
		get_window().focus_exited.connect(_sync_web_window_focus)
	print("BOOTSTRAP_READY")


func _sync_web_window_focus() -> void:
	# Embedded popups and the browser IME stay inside this game's document.
	var focused: bool = JavaScriptBridge.eval(
		(
			"document.hasFocus() && !document.hidden && ("
			+ "document.activeElement?.tagName === 'CANVAS' || "
			+ "document.activeElement?.isContentEditable)"
		)
	)
	_on_web_window_focus(focused)


func _restore_web_pointer_focus() -> void:
	# Firefox's first iframe click can focus its document without focusing the canvas.
	if JavaScriptBridge.eval("document.hasFocus() && document.activeElement === document.body"):
		JavaScriptBridge.eval("document.getElementById('canvas').focus()")
	_sync_web_window_focus()


func _on_web_window_focus(focused: bool) -> void:
	if active_session != null:
		var paused: bool = not focused and active_session.pause_unfocused
		if active_session.focus_paused != paused:
			active_session.set_focus_paused(paused)
	_soundscape.set_focused(focused)


func open_settings() -> void:
	if active_session != null:
		active_session.set_paused(true)
		active_session.external_input_blocked = true
	settings.apply_ui(settings_panel)
	settings_panel.open()


func _settings_closed() -> void:
	if active_session != null:
		active_session.external_input_blocked = false
		active_session._apply_pause()
	else:
		_menu.get_node("%StartButton").grab_focus()


func _settings_changed(values: Dictionary) -> void:
	settings.apply_ui(_menu)
	_menu.refresh_input_hints()
	if active_session != null:
		active_session._feedback.apply_preferences(values)
		settings.apply_ui(active_session)


func _route_audio_node(node: Node) -> void:
	if is_ancestor_of(node):
		settings.route_audio_node(node)


func present_opening() -> void:
	active_session.external_input_blocked = true
	active_session._apply_pause()
	_opening.present()


func _opening_finished() -> void:
	if active_session != null:
		active_session.external_input_blocked = false
		active_session._apply_pause()


func _select_profile(index: int) -> void:
	profile = index + 1
	var file := saves.read_slot(profile, "departure")
	_menu.get_node("%ReturnIsland").visible = (
		file.ok and file.state.get("ending") in ["rescue", "records"]
	)


func _return_to_island() -> void:
	var result := load_game("departure")
	if not result.ok:
		var line := _files.outcome(result, false)
		if _ending != null:
			_ending.get_node("%Hint").text = line
		else:
			_menu.show_error(line)


func _on_boarded() -> void:
	var s := active_session
	if s._closing or s.expedition.rescue.status != &"arrived" or s.survival_state.health <= 0:
		return
	var complete := s.expedition.done(&"s_04")
	var snapshot := SessionRestorer.capture(s)
	snapshot["ending"] = "records" if complete else "rescue"
	var result := saves.write_slot(profile, "departure", snapshot)
	if not result.ok:
		s._message.text = "离岛前存档写入失败，你仍在岸边。请检查存档目录后重试。"
		return
	s.close()
	s.hide()
	s.set_process(false)
	s.set_process_input(false)
	s.set_process_unhandled_input(false)
	_ending = ENDING_SCENE.instantiate()
	add_child(_ending)
	_ending.present(
		complete,
		floori(s.world_clock.game_minutes / 1440.0) + 1,
		s.expedition.visited_regions.size(),
		s.buildings.facilities.size()
	)
	_ending.get_node("%Return").pressed.connect(_return_to_island)
	_ending.get_node("%Menu").pressed.connect(_on_return_requested)


func _on_start() -> void:
	if saves.has_profile(profile):
		_files.open(true)
	else:
		start_game()


func start_game(replace := false) -> OperationResult:
	if active_session != null:
		return OperationResult.failure(&"session_already_active")
	if saves.has_profile(profile) and not replace:
		return OperationResult.failure(&"profile_exists")
	return _enter({}, replace)


func save_game(slot: String) -> OperationResult:
	if (
		active_session == null
		or active_session._closing
		or active_session.survival_state.health <= 0
	):
		return OperationResult.failure(&"cannot_save")
	return saves.write_slot(profile, slot, SessionRestorer.capture(active_session))


func load_game(slot: String, backup := false) -> OperationResult:
	var file := saves.read_slot(profile, slot, backup)
	if not file.ok:
		return file
	return _enter(file.state, false, file.content_version)


func _enter(snapshot: Dictionary, replace: bool, content_version := 0) -> OperationResult:
	var candidate: GameSession = SESSION_SCENE.instantiate()
	candidate.content_catalog = content_catalog
	candidate.island_layout = island_layout
	add_child(candidate)
	var result := candidate.startup_result
	if result.ok and content_version > 0:
		candidate.set_paused(true)
		result = SessionRestorer.restore(candidate, snapshot, content_version)
	if result.ok and replace:
		result = saves.replace_profile(profile)
	if not result.ok:
		remove_child(candidate)
		candidate.free()
		if active_session == null:
			_menu.show_error("无法进入岛屿：" + String(result.code))
		return result
	# Prepare after restored geometry is final, before any actor starts moving.
	candidate.buildings.rules.navigation.prepare()
	_files.close()
	_remove_session()
	active_session = candidate
	active_session._feedback.apply_preferences(settings.values)
	settings.apply_ui(active_session)
	active_session.name = "GameSession"
	active_session.return_requested.connect(_on_return_requested)
	active_session.get_node("%SaveButton").pressed.connect(_files.open)
	active_session.get_node("%DeathLoad").pressed.connect(_files.open)
	active_session.get_node("%SettingsButton").pressed.connect(open_settings)
	_menu.hide()
	_menu.get_node("%StartButton").release_focus()
	_auto_serial = -1
	candidate.sleep_controller.before_rest = save_game.bind("rest")
	candidate.supplies.boarded.connect(_on_boarded)
	candidate.auto_save_due.connect(_on_auto_due)
	candidate.set_paused(false)
	if content_version > 0:
		candidate._message.text = "已读取存档，可继续探索。"
	elif opening_enabled:
		present_opening()
	print("WORLD_SESSION_READY")
	return result


func _input(event: InputEvent) -> void:
	if (
		OS.has_feature("web")
		and event is InputEventMouseButton
		and event.button_index == MOUSE_BUTTON_LEFT
		and event.pressed
	):
		_restore_web_pointer_focus()
	if _opening != null and _opening.visible:
		return
	if settings_panel != null and settings_panel.visible:
		return
	if _ending != null or _files == null or event.is_echo():
		return
	if _files.panel != null:
		if event.is_action_pressed(&"pause"):
			_files.close()
			get_viewport().set_input_as_handled()
		return
	if active_session == null:
		return
	if event.is_action_pressed(&"quick_save"):
		var result := save_game("quick")
		active_session._message.text = _files.outcome(result, true)
		if active_session.manual_paused:
			active_session.get_node("%PauseReason").text = active_session._message.text
	elif event.is_action_pressed(&"quick_load"):
		_files.open()
	else:
		return
	get_viewport().set_input_as_handled()


func _on_auto_due() -> void:
	var s := active_session
	if s._closing:
		return
	var eligible := (
		s.survival_state.health > 20
		and s.supplies.active == null
		and s.combat.swing_left <= 0.0
		and s.expedition.rescue.status != &"signaling"
		and s.sleep_controller.action == null
		and s.played_seconds >= s.safe_after
		and not SaveControls.near_threat(s)
	)
	s.get_node("%SavePending").visible = not eligible
	if not eligible:
		return
	if _auto_serial < 0:
		_auto_serial = 0
		for slot: String in ["auto_1", "auto_2", "auto_3"]:
			var previous := saves.read_slot(profile, slot)
			if previous.ok and ItemStack.positive_integer(previous.state.get("auto_serial")):
				_auto_serial = maxi(_auto_serial, int(previous.state.auto_serial))
	s.next_auto_at = s.played_seconds + 600
	var data := SessionRestorer.capture(s)
	data["auto_serial"] = _auto_serial + 1
	var result := saves.write_slot(profile, "auto_%d" % (_auto_serial % 3 + 1), data)
	if result.ok:
		_auto_serial += 1
		s._message.text = "已自动保存。"
	else:
		s._message.text = _files.outcome(result, true)
		s.next_auto_at = s.played_seconds + 30


func _remove_session() -> void:
	if _ending != null:
		remove_child(_ending)
		_ending.queue_free()
		_ending = null
	if active_session != null:
		active_session.close()
		remove_child(active_session)
		active_session.queue_free()
		active_session = null


func _on_return_requested() -> void:
	_files.close()
	_remove_session()
	_select_profile(profile - 1)
	_menu.show()
	_menu.get_node("%StartButton").grab_focus()


func _on_quit_requested(exit_code: int) -> void:
	get_tree().quit(exit_code)

class_name Soundscape
extends Node

const THEMES := {
	&"menu": preload("res://assets/audio/music_menu.wav"),
	&"explore": preload("res://assets/audio/music_explore.wav"),
	&"night": preload("res://assets/audio/music_night.wav"),
	&"human": preload("res://assets/audio/music_human.wav"),
	&"unknown": preload("res://assets/audio/music_unknown.wav"),
	&"rescue": preload("res://assets/audio/music_rescue.wav"),
	&"ending": preload("res://assets/audio/music_ending.wav")
}
const ENVIRONMENTS := {
	&"coast": preload("res://assets/audio/ambient_coast.wav"),
	&"forest": preload("res://assets/audio/ambient_forest.wav"),
	&"village": preload("res://assets/audio/ambient_village.wav"),
	&"wetland": preload("res://assets/audio/ambient_wetland.wav"),
	&"ridge": preload("res://assets/audio/ambient_ridge.wav"),
	&"station": preload("res://assets/audio/ambient_station.wav")
}
const REGIONS := {
	"潮白湾": &"coast",
	"棕榈林": &"forest",
	"旧渔村": &"village",
	"芦苇湿地": &"wetland",
	"赤石山脊": &"ridge",
	"岬灯中继站": &"station",
	"废采石场": &"ridge",
	"黑潮入海口": &"coast"
}
var music := AudioStreamPlayer.new()
var environment := AudioStreamPlayer.new()
var rain := AudioStreamPlayer.new()
var night := AudioStreamPlayer.new()
var ui := AudioStreamPlayer.new()
var _app: Node
var _theme: StringName = &""
var _region: StringName = &""
var _transition: Tween
var _sync_left := 0.0
var _last_click := -100
var _focused := true


func setup(app: Node) -> void:
	_app = app
	name = "Soundscape"


func _ready() -> void:
	for player: AudioStreamPlayer in [music, environment, rain, night, ui]:
		player.bus = &"Music" if player == music else (&"UI" if player == ui else &"Ambient")
		add_child(player)
	ui.stream = preload("res://assets/audio/ui_click.wav")
	ui.volume_db = -14.0
	rain.stream = _loop(preload("res://assets/audio/ambient_storm.wav"))
	night.stream = _loop(preload("res://assets/audio/ambient_night.wav"))
	night.volume_db = -24.0
	for button: Node in _app.find_children("*", "BaseButton", true, false):
		button.pressed.connect(_click)
	get_tree().node_added.connect(_node_added)
	sync()


func sync() -> void:
	var s: GameSession = _app.active_session
	var theme: StringName = &"menu"
	var region: StringName = &""
	var wet := false
	var dark := false
	var danger := false
	if s != null and not s._closing and s.startup_result.ok and _app._ending == null:
		var cell := s.grid.world_to_cell(s.player.position)
		var space := s.grid.space_at(cell)
		var underground := space != &"surface"
		dark = not s.weather.is_daylight(s.world_clock.game_minutes)
		if not underground:
			region = REGIONS.get(s.island_layout.region_at(cell), &"coast")
			wet = s.weather.weather_at(s.world_clock.game_minutes) != &"clear"
		theme = &"unknown" if underground else (&"night" if dark else &"explore")
		if s.expedition.rescue.status in [&"signaling", &"arrived"]:
			theme = &"rescue"
		for listener: MarshListener in s.combat.listeners:
			if (
				listener.health > 0.0
				and listener.phase not in [&"rest", &"return"]
				and s.player.position.distance_to(listener.position) <= 24.0 * WorldGrid.CELL_SIZE
				and s.grid.space_at(s.grid.world_to_cell(listener.position)) == space
			):
				theme = &"unknown"
				danger = true
		for group: Array in [s.combat.callers, s.combat.wardens]:
			for actor: Node2D in group:
				if (
					actor.health > 0.0
					and actor.phase not in [&"rest", &"return"]
					and s.player.position.distance_to(actor.position) <= 24.0 * WorldGrid.CELL_SIZE
					and s.grid.space_at(s.grid.world_to_cell(actor.position)) == space
				):
					theme = &"unknown"
					danger = true
		for human: HumanScavenger in s.combat.humans:
			if (
				human.health > 0.0
				and human.phase not in [&"rest", &"return", &"retreat", &"travel"]
				and s.player.position.distance_to(human.position) <= 24.0 * WorldGrid.CELL_SIZE
				and s.grid.space_at(s.grid.world_to_cell(human.position)) == space
			):
				theme = &"human"
				danger = true
		if s.bay.seconds > 0.0:
			var defending := s.bay.raiders.any(
				func(raider: BayRaider) -> bool: return raider.health > 0.0 and raider.visible
			)
			if defending:
				theme = &"human"
				danger = true
			elif not danger:
				theme = &"rescue"
	if _app._ending != null:
		theme = &"ending"
	if theme != _theme:
		_change_music(theme)
	if region != _region:
		_region = region
		environment.stop()
		if not region.is_empty():
			environment.stream = _loop(ENVIRONMENTS[region])
			environment.play()
	environment.volume_db = -26.0 if danger else -20.0
	rain.volume_db = -28.0 if danger else -20.0
	if wet and not region.is_empty():
		if not rain.playing:
			rain.play()
	else:
		rain.stop()
	if dark and region in [&"forest", &"wetland", &"coast"]:
		if not night.playing:
			night.play()
	else:
		night.stop()
	_pause_layers()


func _change_music(theme: StringName) -> void:
	_theme = theme
	if _transition != null:
		_transition.kill()
	_transition = create_tween()
	if music.playing:
		_transition.tween_property(music, "volume_db", -55.0, 0.3)
		_transition.tween_callback(_play_theme.bind(theme))
	else:
		_play_theme(theme)
	_transition.tween_property(music, "volume_db", -23.0, 0.7)


func _play_theme(theme: StringName) -> void:
	music.stream = _loop(THEMES[theme])
	music.volume_db = -55.0
	music.play()
	_pause_layers()


func _loop(source: AudioStreamWAV) -> AudioStreamWAV:
	var stream := source.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	return stream


func _pause_layers() -> void:
	var s: GameSession = _app.active_session
	var paused: bool = (
		(s != null and s._simulation_paused() and _app._ending == null)
		or (not _focused and _app.settings.values.pause_unfocused)
	)
	for player: AudioStreamPlayer in [music, environment, rain, night]:
		player.stream_paused = paused


func _process(delta: float) -> void:
	_pause_layers()
	_sync_left -= delta
	if _sync_left <= 0.0:
		_sync_left = 0.4
		sync()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true


func set_focused(value: bool) -> void:
	_focused = value
	_pause_layers()


func _node_added(node: Node) -> void:
	if node is BaseButton and _app.is_ancestor_of(node) and not node.pressed.is_connected(_click):
		node.pressed.connect(_click)


func _click() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_click >= 40:
		ui.play()
		_last_click = now


func _exit_tree() -> void:
	if _transition != null:
		_transition.kill()
	for player: AudioStreamPlayer in [music, environment, rain, night, ui]:
		player.stop()
		player.stream = null

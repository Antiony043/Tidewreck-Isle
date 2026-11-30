class_name PlayerAudio
extends Node

const STRIDE := 1.2 * WorldGrid.CELL_SIZE
const STEPS := {
	&"sand": preload("res://assets/audio/player/step_sand.wav"),
	&"grass": preload("res://assets/audio/player/step_grass.wav"),
	&"stone": preload("res://assets/audio/player/step_stone.wav"),
	&"wood": preload("res://assets/audio/player/step_wood.wav"),
	&"water": preload("res://assets/audio/player/step_water.wav")
}
const MEDICAL: AudioStreamWAV = preload("res://assets/audio/player/action_medical.wav")
const ACTIONS := {
	&"eat": preload("res://assets/audio/player/action_eat.wav"),
	&"drink": preload("res://assets/audio/player/action_drink.wav"),
	&"search": preload("res://assets/audio/player/action_search.wav"),
	&"treatment": MEDICAL,
	&"medicate": MEDICAL,
	&"apply_scent": MEDICAL,
	&"craft": preload("res://assets/audio/player/action_craft.wav")
}
const GROUND := {
	WorldGrid.Terrain.GRASS: &"grass",
	WorldGrid.Terrain.ROCK: &"stone",
	WorldGrid.Terrain.SHALLOW_WATER: &"water"
}
var steps := AudioStreamPlayer.new()
var actions := AudioStreamPlayer.new()
var _player: PlayerController
var _last_position := Vector2.ZERO
var _distance := STRIDE * 0.5
var _alternate := false
var _action_id: StringName = &""


func _ready() -> void:
	_player = get_parent() as PlayerController
	_last_position = _player.global_position
	steps.name = "Footsteps"
	actions.name = "PersonalAction"
	for player: AudioStreamPlayer in [steps, actions]:
		player.bus = &"Effects"
		add_child(player)
	actions.volume_db = -25.0


func _physics_process(_delta: float) -> void:
	var moved := _player.global_position.distance_to(_last_position)
	_last_position = _player.global_position
	if _player.input_blocked or _player.activity == &"idle":
		_distance = STRIDE * 0.5
		return
	# Portals and restored placement are not physical footfalls.
	if moved > STRIDE * 3.0:
		_distance = STRIDE * 0.5
		return
	_distance += moved
	if _distance < STRIDE:
		return
	_distance = fmod(_distance, STRIDE)
	steps.stream = STEPS[_surface()]
	steps.volume_db = -28.0 if _player.activity == &"sneak" else -19.0
	steps.pitch_scale = 1.02 if _alternate else 0.98
	_alternate = not _alternate
	steps.play()


func _surface() -> StringName:
	var grid := _player.grid
	if grid == null:
		return &"grass"
	var cell := grid.world_to_cell(_player.global_position)
	if grid.space_at(cell) != &"surface":
		return &"stone"
	if grid.fixed_floor_cover.has(cell) or grid.floor_owners.has(cell):
		return &"wood"
	return GROUND.get(grid.terrain_at(cell), &"sand")


func present(action: PersonalActionState) -> void:
	if action == null or action.settled or not ACTIONS.has(action.action_type):
		if not _action_id.is_empty():
			_action_id = &""
			actions.stop()
		return
	if action.action_id == _action_id:
		return
	_action_id = action.action_id
	var stream := (ACTIONS[action.action_type] as AudioStreamWAV).duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	actions.stream = stream
	actions.play()


func _exit_tree() -> void:
	for player: AudioStreamPlayer in [steps, actions]:
		player.stop()
		player.stream = null

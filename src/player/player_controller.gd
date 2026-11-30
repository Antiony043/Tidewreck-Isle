class_name PlayerController
extends CharacterBody2D

const WALK_SPEED: float = 48.0
const VISUAL_OFFSET := Vector2(0, -12)
const GAITS: Array[StringName] = [&"idle", &"walk", &"sprint", &"sneak"]
const FRAME_RATES: Array[float] = [2.0, 8.0, 12.0, 5.0]
var grid: WorldGrid
var input_blocked: bool = false:
	set(value):
		input_blocked = value
		if value:
			_sprint_latched = false
			_sneak_latched = false
var survival_system: SurvivalSystem
var overburdened: bool = false
var activity: StringName = &"idle"
var bow_aiming := false
var sprint_toggle := false
var sneak_toggle := false
var personal_action: PersonalActionState
var _sprint_latched := false
var _sneak_latched := false
var _facing := 0
var _animation_time := 0.0
var _last_activity: StringName = &"idle"
var _held_visible := false
@onready var _visual: Sprite2D = $Visual
@onready var _camera: Camera2D = $Camera2D


func show_held_tool(definition: StringName) -> void:
	var hand: Sprite2D = $Visual/Hand
	var advanced := [&"metal_axe", &"spear", &"machete"].find(definition)
	hand.texture = (
		preload("res://assets/sprites/tiles/bow.svg")
		if definition == &"bow"
		else (
			preload("res://assets/sprites/tiles/advanced_weapons.svg")
			if advanced >= 0
			else preload("res://assets/sprites/tiles/hand_tools.svg")
		)
	)
	hand.hframes = 1 if definition == &"bow" else (3 if advanced >= 0 else 4)
	var frame := (
		advanced
		if advanced >= 0
		else [&"stone_knife", &"salvage_knife", &"stone_axe", &"pickaxe"].find(definition)
	)
	_held_visible = frame >= 0 or definition == &"bow"
	hand.visible = _held_visible
	if hand.visible:
		hand.frame = maxi(0, frame)


func aim_tool(at: Vector2) -> void:
	var hand: Sprite2D = $Visual/Hand
	if not hand.visible:
		return
	var dir := position.direction_to(at)
	_face(dir)
	_visual.flip_h = dir.x < 0
	hand.position = Vector2(dir.x * 7.0, 5.0 + dir.y * 3.0)
	hand.rotation = dir.angle() + PI / 4.0
	hand.z_index = -1 if dir.y < -0.5 else 1


func toggle_movement(action: StringName) -> void:
	if input_blocked:
		return
	if action == &"sprint" and sprint_toggle:
		_sprint_latched = not _sprint_latched
		_sneak_latched = false
	elif action == &"sneak" and sneak_toggle:
		_sneak_latched = not _sneak_latched
		_sprint_latched = false


func _physics_process(_delta: float) -> void:
	if input_blocked:
		velocity = Vector2.ZERO
		activity = &"idle"
		_sync_render_position()
		_refresh_animation()
		return
	var direction := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	var speed: float = WALK_SPEED
	activity = &"idle" if direction == Vector2.ZERO else &"walk"
	if _sneak_latched if sneak_toggle else Input.is_action_pressed(&"sneak"):
		speed = 26.4
		if direction != Vector2.ZERO:
			activity = &"sneak"
	elif (
		(_sprint_latched if sprint_toggle else Input.is_action_pressed(&"sprint"))
		and not bow_aiming
		and (survival_system == null or survival_system.can_sprint(overburdened))
	):
		speed = 81.6
		if direction != Vector2.ZERO:
			activity = &"sprint"
	if (
		grid != null
		and grid.terrain_at(grid.world_to_cell(position)) == WorldGrid.Terrain.SHALLOW_WATER
	):
		speed *= 0.65
	if bow_aiming:
		speed *= 0.6
	if survival_system != null:
		speed *= survival_system.speed_multiplier(overburdened)
	velocity = direction * speed
	move_and_slide()
	if direction != Vector2.ZERO and not bow_aiming:
		_face(direction)
	if not _held_visible:
		_visual.flip_h = false
	_sync_render_position()
	_refresh_animation()


func _sync_render_position() -> void:
	# The floor, body sprite and camera share the same physics sample. Never round the body.
	# At camera zoom 2, half a world pixel is one render pixel.
	var sampled := (global_position * 2.0).round() * 0.5
	_visual.position = sampled - global_position + VISUAL_OFFSET
	_camera.global_position = sampled


func _face(direction: Vector2) -> void:
	if direction == Vector2.ZERO:
		return
	if absf(direction.x) > absf(direction.y):
		_facing = 1 if direction.x < 0 else 2
	else:
		_facing = 3 if direction.y < 0 else 0


func _process(delta: float) -> void:
	if activity != _last_activity:
		_animation_time = 0.0
		_last_activity = activity
	if not input_blocked:
		_animation_time += delta
	_refresh_animation()


func _refresh_animation() -> void:
	var gait := GAITS.find(activity)
	var column := int(_animation_time * FRAME_RATES[gait]) % 6
	var action_row := -1
	if personal_action != null and not personal_action.settled:
		match personal_action.action_type:
			&"eat":
				action_row = 4
			&"drink":
				action_row = 5
			&"treatment", &"medicate", &"apply_scent":
				action_row = 6
			&"search":
				action_row = 7
			&"craft":
				action_row = 8
	if action_row >= 0:
		gait = action_row
		# Formal remaining time is the only action clock. Pause/restore cannot drift.
		column = mini(5, int(personal_action.progress_ratio() * 6.0))
		if personal_action.action_type in [&"search", &"craft"]:
			# Repeat hand work once per formal action unit, including after restore.
			var elapsed := personal_action.total_duration - personal_action.remaining_duration
			column = int(elapsed * 6.0) % 6
	$Visual/Hand.visible = _held_visible and action_row < 0
	var facing := _facing
	# Sprite2D.flip_h is retained for the existing aimed-tool contract.
	if _visual.flip_h and facing in [1, 2]:
		facing = 3 - facing
	_visual.frame_coords = Vector2i(column, gait * 4 + facing)

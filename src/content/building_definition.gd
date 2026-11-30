class_name BuildingDefinition
extends "res://src/content/definition.gd"

@export var texture: Texture2D
@export var visual_frames := 1
@export var storage_slots := 0
@export var required_plan: StringName
@export var materials: Dictionary[StringName, int] = {}
@export var duration_game_minutes: float = 1.0
@export var footprint: Vector2i = Vector2i.ONE
@export var max_health: float = 1.0
@export var walkable_floor := Rect2i()
@export var doorway: Array[Vector2i] = []
@export var door_offset := Vector2i(-1, -1)
@export var roof_texture: Texture2D

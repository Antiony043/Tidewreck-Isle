class_name RecipeDefinition
extends "res://src/content/definition.gd"

@export var materials: Dictionary[StringName, int] = {}
@export var output_definition_id: StringName = &""
@export var output_volume_l: float = 0.0
@export var output_quantity: int = 1
@export var duration_game_minutes: float = 1.0
@export var restores_durability: bool = false

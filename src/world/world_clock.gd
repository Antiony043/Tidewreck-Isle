extends RefCounted

const REAL_SECONDS_PER_GAME_MINUTE: float = 1.5

var game_minutes: float = 480.0
var paused: bool = false


func advance(real_delta_seconds: float) -> void:
	if not paused and is_finite(real_delta_seconds) and real_delta_seconds >= 0.0:
		game_minutes += real_delta_seconds / REAL_SECONDS_PER_GAME_MINUTE


func set_paused(value: bool) -> void:
	paused = value

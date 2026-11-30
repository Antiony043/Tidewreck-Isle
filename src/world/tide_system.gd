class_name TideSystem
extends RefCounted


func phase(minutes: float) -> float:
	return fposmod(minutes, 720.0) / 720.0 if is_finite(minutes) else 0.0


func is_low_tide(minutes: float) -> bool:
	# Query only: tides never modify the walkability grid or seal main routes.
	return cos(phase(minutes) * TAU) >= 0.0

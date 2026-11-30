class_name WorldDisplay
extends TextureRect

# The physical display area follows the logical view, independently of render resolution.
const WORLD_SIZE := Vector2i(640, 360)
var world_viewport: SubViewport


func apply_environment_light(game_minutes: float, weather: StringName, in_cave: bool) -> void:
	if in_cave:
		modulate = Color.WHITE
		return
	var minute := fposmod(game_minutes, 1440.0)
	var daylight := 1.0
	if minute < 300.0 or minute >= 1260.0:
		daylight = 0.45
	elif minute < 360.0:
		daylight = lerpf(0.45, 1.0, (minute - 300.0) / 60.0)
	elif minute >= 1140.0:
		daylight = lerpf(1.0, 0.45, (minute - 1140.0) / 120.0)
	var weather_light := 1.0 if weather == &"clear" else (0.85 if weather == &"rain" else 0.7)
	modulate = Color(
		daylight * weather_light,
		daylight * weather_light,
		minf(1.0, daylight * weather_light + 0.1)
	)


static func physical_display_rect(physical_size: Vector2i) -> Rect2i:
	var factor: int = maxi(1, mini(physical_size.x / WORLD_SIZE.x, physical_size.y / WORLD_SIZE.y))
	var scaled: Vector2i = WORLD_SIZE * factor
	return Rect2i((physical_size - scaled) / 2, scaled)


static func ui_rect_for_physical(rect: Rect2i, root_transform: Transform2D) -> Rect2:
	return root_transform.affine_inverse() * Rect2(rect)


func update_layout() -> void:
	var rect := physical_display_rect(get_window().size)
	var ui_rect := ui_rect_for_physical(rect, get_viewport().get_final_transform())
	position = ui_rect.position
	size = ui_rect.size


func display_to_world(local_position: Vector2) -> Vector2:
	var viewport_position := local_position / size * Vector2(world_viewport.size)
	return world_viewport.canvas_transform.affine_inverse() * viewport_position


func world_to_display(world_position: Vector2) -> Vector2:
	return (world_viewport.canvas_transform * world_position) / Vector2(world_viewport.size) * size

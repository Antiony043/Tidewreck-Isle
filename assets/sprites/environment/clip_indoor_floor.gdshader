shader_type canvas_item;

uniform vec4 floor_a;
uniform vec4 floor_b;
uniform int floor_count = 0;
varying vec2 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

bool inside_floor(vec4 area) {
	return all(greaterThanEqual(world_position, area.xy)) && all(lessThan(world_position, area.zw));
}

void fragment() {
	if ((floor_count > 0 && inside_floor(floor_a)) || (floor_count > 1 && inside_floor(floor_b))) {
		COLOR.a = 0.0;
	}
}

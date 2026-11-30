class_name SnapshotCodec
extends RefCounted


static func index_in(value: Variant, count: int) -> bool:
	return ItemStack.finite_number(value) and value >= 0 and value < count and value == int(value)


class PositionResult:
	extends OperationResult
	var position: Vector2 = Vector2.ZERO


class RandomStateResult:
	extends OperationResult
	var state: int = 0


static func encode_position(position: Vector2) -> Array[float]:
	return [position.x, position.y]


static func decode_position(value: Variant) -> PositionResult:
	var result := PositionResult.new()
	result.code = &"invalid_position"
	if not value is Array or value.size() != 2:
		return result
	for component: Variant in value:
		if not (component is int or component is float) or not is_finite(float(component)):
			return result
	var position := Vector2(float(value[0]), float(value[1]))
	if not position.is_finite():
		return result
	result.ok = true
	result.code = &"ok"
	result.position = position
	return result


static func encode_random_state(state: int) -> String:
	return str(state)


static func decode_random_state(value: Variant) -> RandomStateResult:
	var result := RandomStateResult.new()
	result.code = &"invalid_random_state"
	if not value is String or not value.is_valid_int():
		return result
	var state: int = value.to_int()
	if str(state) != value:
		return result
	result.ok = true
	result.code = &"ok"
	result.state = state
	return result


static func is_json_value(value: Variant, depth: int = 0) -> bool:
	# A bound also rejects cyclic in-memory containers before recursive copying.
	if depth > 64:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_STRING:
			return true
		TYPE_INT:
			return value >= -9007199254740991 and value <= 9007199254740991
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			for element: Variant in value:
				if not is_json_value(element, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			for key: Variant in value:
				if not key is String or not is_json_value(value[key], depth + 1):
					return false
			return true
	return false


static func json_copy(value: Variant) -> Variant:
	if value is StringName:
		return String(value)
	if value is Array:
		var array: Array = []
		for element: Variant in value:
			array.append(json_copy(element))
		return array
	if value is Dictionary:
		var dictionary: Dictionary = {}
		for key: Variant in value:
			var json_key: Variant = String(key) if key is StringName else key
			dictionary[json_key] = json_copy(value[key])
		return dictionary
	return value

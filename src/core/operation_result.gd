class_name OperationResult
extends RefCounted

var ok: bool = false
var code: StringName = &"invalid_operation"
var changed_ids: Array[StringName] = []


static func success(ids: Array[StringName] = []) -> OperationResult:
	var result := OperationResult.new()
	result.ok = true
	result.code = &"ok"
	result.changed_ids = ids.duplicate()
	return result


static func failure(failure_code: StringName) -> OperationResult:
	var result := OperationResult.new()
	result.code = failure_code
	return result

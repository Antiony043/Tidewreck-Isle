class_name WorldEntityState
extends RefCounted

var instance_id: StringName = &""
var position: Vector2 = Vector2.ZERO
var kind: StringName = &"container"
var display_name: String = ""
var opened: bool = false
var depleted: bool = false
## Absolute game minute of the most recent harvest's next yield. Retained after regrowth.
var regrow_at: float = -1.0

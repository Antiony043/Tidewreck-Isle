class_name SurvivalState
extends RefCounted

const PERCENT_FIELDS: Array[String] = [
	"health", "satiety", "hydration", "rest", "stamina", "wetness", "cold_stress"
]
const TIMER_FIELDS: Array[String] = [
	"stamina_idle_seconds", "poison_minutes", "sprain_minutes", "ointment_minutes", "scent_minutes"
]

var health: float = 100.0
var satiety: float = 65.0
var hydration: float = 70.0
var rest: float = 80.0
var stamina: float = 100.0
var wetness: float = 0.0
var cold_stress: float = 0.0
var stamina_idle_seconds: float = 1.0
var wounds: Array[Dictionary] = []
var infected: bool = false
var poison_minutes: float = 0.0
var sprain_minutes: float = 0.0
var ointment_minutes: float = 0.0
var scent_minutes: float = 0.0
var death_reported: bool = false


func to_snapshot() -> Dictionary:
	var result: Dictionary = {
		"actor_id": "player_1",
		"clock_unit": "game_minutes",
		"stamina_clock_unit": "real_seconds",
		"wounds": wounds.duplicate(true),
		"infected": infected,
		"death_reported": death_reported
	}
	for field: String in PERCENT_FIELDS + TIMER_FIELDS:
		result[field] = get(field)
	return result


func restore(snapshot: Dictionary) -> OperationResult:
	var result := validate_snapshot(snapshot)
	if not result.ok:
		return result
	for field: String in PERCENT_FIELDS + TIMER_FIELDS + ["infected", "death_reported"]:
		set(field, snapshot[field])
	wounds.assign(snapshot.wounds.duplicate(true))
	return OperationResult.success()


static func validate_snapshot(snapshot: Dictionary) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_survival_snapshot")
	if (
		snapshot.get("actor_id") != "player_1"
		or snapshot.get("clock_unit") != "game_minutes"
		or snapshot.get("stamina_clock_unit") != "real_seconds"
	):
		return invalid
	for field: String in PERCENT_FIELDS + TIMER_FIELDS:
		if not finite_nonnegative(snapshot.get(field)):
			return invalid
		if field in PERCENT_FIELDS and float(snapshot[field]) > 100.0:
			return invalid
	if snapshot.scent_minutes > 240.0:
		return invalid
	if not snapshot.get("infected") is bool or not snapshot.get("death_reported") is bool:
		return invalid
	if not snapshot.get("wounds") is Array:
		return invalid
	var bleeding_count: int = 0
	var seen: Dictionary = {}
	for wound: Variant in snapshot.wounds:
		if not wound is Dictionary:
			return invalid
		if (
			not wound.get("wound_id") is String
			or wound.wound_id.strip_edges().is_empty()
			or seen.has(wound.wound_id)
		):
			return invalid
		seen[wound.wound_id] = true
		for field: String in ["bleeding", "clean", "infection_triggered"]:
			if not wound.get(field) is bool:
				return invalid
		if not finite_nonnegative(wound.get("age_minutes")) or float(wound.age_minutes) > 1440.0:
			return invalid
		bleeding_count += int(wound.bleeding)
	if bleeding_count > 2 or (snapshot.death_reported and float(snapshot.health) > 0.0):
		return invalid
	return OperationResult.success()


static func finite_nonnegative(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= 0.0


func bleeding_layers() -> int:
	var count: int = 0
	for wound: Dictionary in wounds:
		count += int(wound.bleeding)
	return count

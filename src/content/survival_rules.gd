class_name SurvivalRules
extends Resource

@export var satiety_awake_per_hour: float = 4.0
@export var satiety_sleep_per_hour: float = 2.0
@export var hydration_awake_per_hour: float = 6.0
@export var hydration_sleep_per_hour: float = 3.0
@export var sprint_consumption_multiplier: float = 1.5
@export var rest_awake_per_hour: float = 6.0
@export var rest_sleep_per_hour: float = 12.0
@export var stamina_sprint_per_second: float = 14.0
@export var stamina_recovery_per_second: float = 12.0
@export var stamina_recovery_delay_seconds: float = 1.0
@export var poncho_rain_multiplier: float = 0.4
@export var consumption_effects: Dictionary = {
	"clean_water_025": {"hydration": 25.0}, "biscuit": {"satiety": 18.0, "hydration": -2.0}
}

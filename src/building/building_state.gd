class_name BuildingState
extends RefCounted

var instance_id: StringName
var definition_id: StringName
var origin: Vector2i
var facing: int
var health: float
var fuel_minutes := 0.0
var lit := false
var hut_water_l := 0.0
var garden: GardenBed
var barrel: RainBarrel
var kiln: KilnState
var distiller: DistillerState
var fish_trap: FishTrapState
var smoker: SmokerState
var snare: SnareState

extends "res://addons/gut/test.gd"


func test_fixed_twelve_hour_cycle_and_low_water_window() -> void:
	var tide := TideSystem.new()
	assert_almost_eq(tide.phase(180.0), 0.25, 0.000001)
	assert_almost_eq(tide.phase(900.0), 0.25, 0.000001)
	assert_true(tide.is_low_tide(0.0))
	assert_false(tide.is_low_tide(360.0))
	assert_true(tide.is_low_tide(720.0))

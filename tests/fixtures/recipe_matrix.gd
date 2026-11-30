extends RefCounted

# GAME_DESIGN 6.3 的独立期望；材料是合成夹具，时间由仪器推进，不代表自然经营。
# 每行：稳定配方ID、消耗品、产物ID、产量、游戏分钟、工作设施。
const ORDINARY := [
	[&"r_rope", {&"fiber": 4}, &"rope", 1, 4.0, &""],
	[&"r_cloth", {&"fiber": 8}, &"cloth", 1, 10.0, &"b_workbench"],
	[&"r_stone_knife", {&"stone": 2, &"fiber": 1}, &"stone_knife", 1, 5.0, &""],
	[&"r_stone_axe", {&"wood": 2, &"stone": 3, &"fiber": 3}, &"stone_axe", 1, 8.0, &""],
	[&"r_drill", {&"wood": 2, &"fiber": 2}, &"drill", 1, 6.0, &""],
	[&"r_pot", {&"clay": 3, &"stone": 1, &"wood": 2}, &"clay_pot", 1, 10.0, &"b_firepit"],
	[&"r_bandage", {&"cloth": 1}, &"bandage", 2, 3.0, &""],
	[&"r_splint", {&"wood": 2, &"cloth": 1}, &"splint", 1, 5.0, &""],
	[&"r_spear", {&"wood": 3, &"fiber": 2}, &"spear", 1, 6.0, &""],
	[&"r_arrow", {&"wood": 2, &"stone": 1, &"fiber": 1}, &"arrow", 6, 5.0, &""],
	[&"r_bow", {&"wood": 4, &"rope": 2, &"sinew": 1}, &"bow", 1, 20.0, &"b_workbench"],
	[&"r_metal_axe", {&"wood": 2, &"scrap": 6, &"rope": 1}, &"metal_axe", 1, 15.0, &"b_workbench"],
	[&"r_pickaxe", {&"wood": 2, &"scrap": 8, &"rope": 1}, &"pickaxe", 1, 20.0, &"b_workbench"],
	[&"r_machete", {&"scrap": 8, &"cloth": 2}, &"machete", 1, 20.0, &"b_workbench"],
	[&"r_torch", {&"wood": 2, &"cloth": 1, &"resin": 1}, &"torch", 2, 5.0, &""],
	[
		&"r_lantern",
		{&"scrap": 4, &"copper_wire": 1, &"charcoal": 1},
		&"lantern",
		1,
		15.0,
		&"b_workbench"
	],
	[&"r_cloak", {&"cloth": 6, &"resin": 2, &"rope": 1}, &"rain_cloak", 1, 25.0, &"b_workbench"],
	[&"r_vest", {&"hide": 3, &"cloth": 2, &"rope": 2}, &"hide_vest", 1, 25.0, &"b_workbench"],
	[&"r_pack", {&"hide": 2, &"cloth": 4, &"rope": 2}, &"reinforced_pack", 1, 25.0, &"b_workbench"],
	[&"r_bait", {&"shellfish": 1}, &"bait", 3, 2.0, &""],
	[&"r_bait_spoiled", {&"spoiled_food": 1}, &"bait", 3, 2.0, &""],
	[&"r_decoy", {&"scrap": 1, &"stone": 1, &"fiber": 1}, &"decoy", 2, 4.0, &""],
	[
		&"r_scent",
		{&"herb": 2, &"sulfur_ore": 1, &"cloth": 1},
		&"scent_pouch",
		2,
		8.0,
		&"b_workbench"
	],
	[&"r_boil", {&"wood": 1}, &"clean_water", 1, 5.0, &"b_firepit"],
	[&"r_fish", {&"raw_fish": 1, &"wood": 1}, &"cooked_fish", 1, 5.0, &"b_firepit"],
	[&"r_meat", {&"raw_meat": 1, &"wood": 1}, &"cooked_meat", 1, 6.0, &"b_firepit"],
	[&"r_shellfish", {&"shellfish": 1, &"wood": 1}, &"cooked_shellfish", 1, 4.0, &"b_firepit"],
	[&"r_stew", {&"root_crop": 2, &"raw_meat": 1, &"wood": 2}, &"stew", 2, 12.0, &"b_firepit"],
	[&"r_tea", {&"herb": 2, &"wood": 1}, &"herbal_tea", 2, 8.0, &"b_firepit"],
	[&"r_salve", {&"herb": 4, &"resin": 1}, &"salve", 2, 12.0, &"b_workbench"],
	[
		&"r_battery",
		{&"electronics": 4, &"copper_wire": 4, &"scrap": 4, &"resin": 2, &"charcoal": 2},
		&"battery_pack",
		1,
		60.0,
		&"b_repair_bench"
	],
	[&"r_repair_light", {&"scrap": 1, &"fiber": 2}, &"", 1, 10.0, &"b_repair_bench"],
	[&"r_repair_cloth", {&"cloth": 2, &"hide": 1}, &"", 1, 12.0, &"b_repair_bench"],
]

# 这些配方由设施作业执行，不混入个人制作成功矩阵。
# 这里登记路由；完整加工行为仍见 test_smoking / test_camp_production。
const FACILITY := {
	&"r_smoke_fish": &"b_smoker",
	&"r_smoke_meat": &"b_smoker",
	&"r_charcoal": &"b_kiln",
	&"r_refine": &"b_kiln",
}
# 第6.3节的这两项没有 RecipeDefinition，由设施液体状态实现。
const FACILITY_LIQUID := {&"r_distill": &"b_distiller", &"r_salt": &"b_rain_barrel"}
const PLANS := {&"r_bow": &"bp_bow", &"r_salve": &"bp_salve", &"r_battery": &"bp_battery"}
const WATER_COST := {&"r_stew": 0.5, &"r_tea": 0.5, &"r_salve": 0.25}


static func rows() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for row: Array in ORDINARY:
		(
			result
			. append(
				{
					"id": row[0],
					"materials": row[1],
					"output": row[2],
					"quantity": row[3],
					"minutes": row[4],
					"station": row[5],
				}
			)
		)
	return result

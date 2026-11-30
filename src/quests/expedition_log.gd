class_name ExpeditionLog
extends RefCounted

const RECORDS := {
	&"bp_hut":
	["风雨木屋施工图", "六格见方的屋架，内留四格见方地板和两格门洞。木40、石12、绳6、布4；屋内可放箱子与工位，禁止明火。清水箱容量20L。巡线营施工册与维修宿舍柜各留一份。"],
	&"clinic_handoff": ["诊所药箱交接", "两份医护记录的编号已经核对。缓存中的两份抗感染药可取走，药膏配方已抄入日记；药草、树脂和清水能继续补充药膏。"],
	&"bp_salve":
	[
		"药草敷剂配方",
		(
			"工作台上用药草4、树脂1、清水0.25L，12分钟制成药膏2。"
			+ "敷药4分钟清除感染，接下来4小时缓慢恢复12生命；效果不叠加。"
			+ "诊所与山腰仓的两份医护记录可解开诊所奖励缓存，封存库医药架还保留一份配方。"
		)
	],
	&"bp_smoker":
	[
		"炭场烟熏架图样",
		"用木料 8、石头 4、绳索 2 搭起烟熏架。每批生鱼或生肉 2、盐 1、木料 2，熏制一小时得到两份能保存五日的食物。最多同时排三批，原料仍会腐坏。旧炭场工具板与东码头渔工箱各存着一份图样。"
	],
	&"bp_distiller":
	["水处理架的蒸馏图样", "海水箱、封闭加热罐、冷凝管与清水箱。每 2 L 海水用 1 份木炭，10 分钟收 1 L 清水。图样已抄入日记，泵房的检修册也有同一份接线图。"],
	&"bp_bow":
	[
		"木弓制作图样",
		"渔具铺挂图与倒木坡埋箱各存一份。工作台用木4、绳2、兽筋1制弓，20分钟；随身刀具配木2、石1、纤维1制箭6，5分钟。左键按住拉弓、松开发射，右键瞄准时移动减慢。埋箱另有布和四包种子。"
	],
	&"note_z01_a": ["航行便笺", "驾驶舱的纸快被盐吃穿了。最后一行写着：“23:10，右舷有两闪，按备用航标转向。”下面只剩一道猛然划歪的铅笔印。"],
	&"note_z02_a": ["林务员储备页", "推开窗能看见三棵断棕榈。倒木坡的储备箱埋在第三棵下坡处（185 东、319 南）。蓝黑浆果熟了才摘，把还青的留给下一趟。"],
	&"note_z02_b": ["炭场值班条", "交班：昨夜锯响后，坡脚传回三声低鸣。我收锯熄灯，等了半小时，它才沿空料车那条路走开。"],
	&"note_z03_b": ["医护交接单", "潮湿、失温、撕裂伤。病床边没有第二名同症病人。最后一箱干绷带转运山腰仓，交接簿仍缺一个签名。"],
	&"note_z04_b": ["水泵检修页", "泵出的水还有咸味。旁路接蒸馏罐，等盖内的水珠流进净桶。你已抄下蒸馏器图样，观察站水处理架还有备份。晴天把桶蓄满，别再往饮水壶灌海水。"],
	&"note_z05_a": ["巡线简图", "铅笔线从赤石山脊向东北绕上中继站。巡线员在采石坑边画了一个叉：涨水后走高路，一直沿坡肩。"],
	&"note_z05_b": ["转运签收页", "收到诊所药箱，干绷带置于第三排高架。仓管在领用栏写下六个名字，把自己的船位留给了担架。"],
	&"note_z06_b": ["停机指令", "副站长签了两次字。第一次要求停止共振测量，第二次要求拉掉共用电闸。值守者在边上写道：“备用电仍在。”"],
	&"note_z07_b": ["封存测量档", "封存终端保留着最后一条同步曲线。23:04 开始共振扫频，23:06 深层探头记录到第一次成群上移。停机后，第二组足迹仍在向洞口延伸。"],
	&"note_z08_b": ["航标接线记录", "防水夹里夹着两张纸。接线人把备用频道的左右灯接反了。改线时间是事故当夜 22:50，比船首便笺上的转向早二十分钟。"],
	&"radio_reply":
	[
		"第一次回应 · 船台抄报",
		"“岬灯台，收到。到黑潮入海口东岸，410 东、248 南。找红白浮标，在它 12 米内架好信号火盆。” 已记下火盆图纸：木料 12、石料 8、废金属 4。"
	],
	&"bay_survey": ["海湾浮标铭牌", "红白浮标固定在滩头。北侧沿岸通向观察站，向西则能绕上内陆缓坡。救援用的火盆必须建在浮标 12 米内。"],
	&"bay_ready": ["海湾勘察记录", "浮标已标定，附近有一座可用的信号火盆。回机房或使用营地收听台，等待合适的潮窗。"],
	&"bp_repair":
	["渔具铺维修册", "按 {building} 选择修理台。建台需要木料 10、废金属 8、铜线 2。渔具铺废件箱有旧线束和拆下的金属件。棕榈林旧炭场的防潮箱里还封着一批木炭。"],
	&"note_z08_a":
	["备用电源工单", "已抄录蓄电组图纸。去旧渔村渔具铺找修理台图纸。台上组装需电子零件 4、铜线 4、废金属 4、树脂 2、木炭 2。设备台旁的机件箱仍然干燥。"],
	&"note_z01_b": ["救生海图", "纸角标着北。潮白湾在岛的南侧，旧中继塔在东北岬角。从湾口沿旧维护道向北，遇到东北向岔道时上坡。红线是最高潮线，搭营要留在它上方。"],
	&"note_z03_a": ["渔村调度记录", "末班撤离船从村东出港，最后一批人没有赶上。调度员把呼叫设备转移到了东北岬角的旧中继站。"],
	&"note_z06_a":
	["机房缺件清单", "要复位机组，先去西北采石场外洞取校准片，到西侧湿地小屋查工作频段。蓄电组图纸在冲毁观察站。实际安装还需蓄电组 ×1、铜线 ×4、废金属 ×6。"],
	&"note_z07_a": ["工具间的旧标签", "校准片夹在工作台的浅槽里，可以取下。你把它收进了防水记录夹。无需进入深处的封存库。"],
	&"note_z04_a": ["监测小屋运行表", "暴潮后切换到备用频段。甲盘停在第 2 档，乙盘第 1 档，丙盘第 3 档。检查三盘后再合上测试开关。"]
}
const SITE_NOTES := {
	&"fishing_bow_chart": &"bp_bow",
	&"line_camp_ledger": &"bp_hut",
	&"maintenance_quarters_cabinet": &"bp_hut",
	&"charcoal_toolboard": &"bp_smoker",
	&"east_dock_box": &"bp_smoker",
	&"water_treatment_rack": &"bp_distiller",
	&"archive_z01_a": &"note_z01_a",
	&"archive_z02_a": &"note_z02_a",
	&"archive_z02_b": &"note_z02_b",
	&"archive_z03_b": &"note_z03_b",
	&"archive_z04_b": &"note_z04_b",
	&"archive_z05_a": &"note_z05_a",
	&"archive_z05_b": &"note_z05_b",
	&"archive_z06_b": &"note_z06_b",
	&"archive_z07_b": &"note_z07_b",
	&"archive_z08_b": &"note_z08_b",
	&"rescue_buoy": &"bay_survey",
	&"fishing_manual": &"bp_repair",
	&"ridge_toolrack": &"bp_repair",
	&"observation_table": &"note_z08_a",
	&"relay_console": &"note_z06_a",
	&"village_dispatch": &"note_z03_a",
	&"quarry_toolroom": &"note_z07_a",
	&"marsh_monitor": &"note_z04_a"
}
const TASK_RECORDS := {
	&"m_02": &"note_z06_a", &"m_03": &"note_z07_a", &"m_07": &"radio_reply", &"m_08": &"bay_ready"
}
const TASKS := {
	&"m_01": "海岸残页",
	&"m_02": "失声的站点",
	&"m_03": "找回校准片",
	&"m_04": "读懂工作频段",
	&"m_05": "备用电源",
	&"m_06": "复位中继站",
	&"m_07": "第一次回应",
	&"m_08": "标定海湾",
	&"m_09": "选择潮窗",
	&"m_10": "让信号亮着",
	&"m_11": "登艇离岛",
	&"s_01": "林务员的储备",
	&"s_02": "撤离诊所",
	&"s_04": "潮声的源头"
}
var rescue := RescueEventService.new()
var discovered: Array[StringName] = []
var read_notes: Array[StringName] = []
var visited_pois: Array[StringName] = []
var visited_regions: Array[String] = []
var tower_seen := false
var frequency_known := false
var battery_made := false
var repaired := false
var retry_at := 0.0
var explored: Dictionary[Vector2i, bool] = {}
var pin := Vector2i(-1, -1)
var surveyed_landmarks: Array[StringName] = []
var layout: IslandLayout
var cave_explored: Dictionary[StringName, Dictionary] = {}
var cave_pins: Dictionary[StringName, Vector2i] = {}


func observe(cell: Vector2i, position: Vector2, tower: Vector2, definition: IslandLayout) -> bool:
	if definition.space_at(cell) != &"surface":
		return false
	var region := definition.region_at(cell)
	if region not in visited_regions:
		visited_regions.append(region)
	explored[Vector2i(Vector2(cell) / 16.0)] = true
	for point: Dictionary in definition.points_of_interest:
		var id := StringName(point.id)
		if (
			id not in visited_pois
			and position.distance_squared_to(point.position) <= pow(6.0 * WorldGrid.CELL_SIZE, 2)
		):
			visited_pois.append(id)
	if not tower_seen and position.distance_squared_to(tower) <= 96.0 * 96.0:
		tower_seen = true
		return true
	return false


func observe_cave(position: Vector2, grid: WorldGrid) -> void:
	var at := grid.world_to_cell(position)
	var cave := layout.cave_at(at)
	if cave.is_empty():
		return
	var id := StringName(cave.id)
	var origin: Vector2i = cave.bounds.position
	if not cave_explored.has(id):
		cave_explored[id] = {}
	for y: int in range(at.y - 3, at.y + 4):
		for x: int in range(at.x - 3, at.x + 4):
			var cell := Vector2i(x, y)
			var center := grid.cell_to_world(cell)
			if (
				cave.bounds.has_point(cell)
				and position.distance_squared_to(center) <= pow(3.0 * WorldGrid.CELL_SIZE, 2)
				and grid.has_line_of_sight(position, center)
			):
				cave_explored[id][cell - origin] = true


func discover(id: StringName) -> void:
	if id not in discovered:
		discovered.append(id)


static func is_survey_landmark(entry: Dictionary) -> bool:
	return entry.kind in ["landmark", "quest_site"]


func survey_landmarks(center: Vector2, definition: IslandLayout) -> int:
	var added := 0
	var space := definition.space_at(Vector2i((center / WorldGrid.CELL_SIZE).floor()))
	for entry: Dictionary in definition.entities:
		if (
			is_survey_landmark(entry)
			and (
				definition.space_at(Vector2i((entry.position / WorldGrid.CELL_SIZE).floor()))
				== space
			)
			and center.distance_squared_to(entry.position) <= pow(40.0 * WorldGrid.CELL_SIZE, 2)
			and StringName(entry.id) not in surveyed_landmarks
		):
			surveyed_landmarks.append(StringName(entry.id))
			added += 1
	return added


func read_note(id: StringName) -> void:
	discover(id)
	if id not in read_notes:
		read_notes.append(id)
	if id == &"note_z06_a":
		tower_seen = true


func has_plan(id: StringName) -> bool:
	match id:
		&"bp_distiller":
			return id in read_notes or &"note_z04_b" in read_notes
		&"bp_repair", &"bp_bow", &"bp_smoker", &"bp_salve", &"bp_hut":
			return id in read_notes
		&"bp_battery":
			return &"note_z08_a" in read_notes
		&"bp_signal":
			return &"radio_reply" in read_notes
		&"relay_repaired":
			return repaired
	return false


func can_open_cache(id: StringName) -> bool:
	return (
		id != &"clinic_reward_cache"
		or (&"note_z03_b" in read_notes and &"note_z05_b" in read_notes)
	)


func story_page_count() -> int:
	var count := 0
	for note: StringName in read_notes:
		if String(note).begins_with("note_z"):
			count += 1
	return count


func done(id: StringName) -> bool:
	var complete: bool
	match id:
		&"s_01":
			complete = &"note_z02_a" in read_notes and &"bp_bow" in read_notes
		&"s_02":
			complete = &"clinic_handoff" in read_notes
		&"s_04":
			complete = &"note_z07_b" in read_notes and story_page_count() >= 12
		&"m_01":
			complete = tower_seen or &"note_z01_b" in read_notes or &"note_z03_a" in read_notes
		&"m_04":
			complete = frequency_known
		&"m_05":
			complete = battery_made
		&"m_06":
			complete = repaired
		&"m_09", &"m_10":
			complete = (
				rescue.status == &"arrived"
				or (id == &"m_09" and rescue.status in [&"booked", &"signaling"])
			)
		_:
			complete = TASK_RECORDS.get(id, &"") in read_notes
	return complete


func tune(dials: Vector3i, now: float) -> OperationResult:
	if frequency_known:
		return OperationResult.success()
	if now < retry_at:
		return OperationResult.failure(&"cooling_down")
	if &"note_z04_a" not in read_notes:
		return OperationResult.failure(&"missing_record")
	if dials != Vector3i(2, 1, 3):
		retry_at = now + 15.0
		return OperationResult.failure(&"wrong_frequency")
	frequency_known = true
	return OperationResult.success()


func to_snapshot() -> Dictionary:
	var cells: Array = []
	for cell: Vector2i in explored:
		cells.append([cell.x, cell.y])
	var caves := {}
	for id: StringName in cave_explored:
		var local_cells: Array = []
		for cell: Vector2i in cave_explored[id]:
			local_cells.append([cell.x, cell.y])
		var marker: Vector2i = cave_pins.get(id, Vector2i(-1, -1))
		caves[String(id)] = {"explored": local_cells, "pin": [marker.x, marker.y]}
	return {
		"caves": caves,
		"regions": visited_regions.duplicate(),
		"pois": Array(PackedStringArray(visited_pois)),
		"found": Array(PackedStringArray(discovered)),
		"read": Array(PackedStringArray(read_notes)),
		"tower": tower_seen,
		"battery": battery_made,
		"repaired": repaired,
		"frequency": frequency_known,
		"retry_at": retry_at,
		"explored": cells,
		"surveyed_landmarks": Array(PackedStringArray(surveyed_landmarks)),
		"pin": [pin.x, pin.y]
	}


func _valid_records(data: Dictionary) -> bool:
	for key: String in ["found", "read", "explored"]:
		if not data.get(key) is Array:
			return false
	for list: Array in [data.found, data.read]:
		for id: Variant in list:
			if not id is String or not RECORDS.has(StringName(id)) or list.count(id) != 1:
				return false
	for id: String in data.read:
		if id not in data.found:
			return false
	if (
		(
			"clinic_handoff" in data.read
			and ("note_z03_b" not in data.read or "note_z05_b" not in data.read)
		)
		or ("radio_reply" in data.found and not data.repaired)
		or (
			"bay_ready" in data.found
			and ("radio_reply" not in data.read or "bay_survey" not in data.read)
		)
		or (data.frequency and "note_z04_a" not in data.read)
		or ("note_z06_a" in data.read and not data.tower)
		or (data.battery and "note_z08_a" not in data.read)
		or (
			data.repaired
			and (
				not data.frequency or "note_z06_a" not in data.read or "note_z07_a" not in data.read
			)
		)
	):
		return false
	return true


# Snapshot boundary rejects malformed fields before installing discovery state.
# gdlint: disable=max-returns
func restore(data: Dictionary, definition: IslandLayout) -> OperationResult:
	var map_size := definition.map_size
	var invalid := OperationResult.failure(&"invalid_expedition")
	if (
		not data.get("tower") is bool
		or not data.get("frequency") is bool
		or not data.get("battery") is bool
		or not data.get("repaired") is bool
		or not SurvivalState.finite_nonnegative(data.get("retry_at"))
	):
		return invalid
	var surveyed: Variant = data.get("surveyed_landmarks", [])
	var survey_valid: bool = surveyed is Array
	var eligible: Dictionary[String, bool] = {}
	for entry: Dictionary in definition.entities:
		if is_survey_landmark(entry):
			eligible[entry.id] = true
	if survey_valid:
		for id: Variant in surveyed:
			if not id is String or not eligible.has(id) or surveyed.count(id) != 1:
				survey_valid = false
				break
	if not _valid_records(data) or not data.get("regions", []) is Array or not survey_valid:
		return invalid
	var sites: Variant = data.get("pois", [])
	if not sites is Array:
		return invalid
	for id: Variant in sites:
		if (
			not id is String
			or definition.point_of_interest(StringName(id)).is_empty()
			or sites.count(id) != 1
		):
			return invalid
	var known: Dictionary[Vector2i, bool] = {}
	for entry: Variant in data.explored:
		var point := SnapshotCodec.decode_position(entry)
		if (
			not point.ok
			or point.position != point.position.floor()
			or not Rect2(Vector2.ZERO, Vector2(map_size) / 16.0).has_point(point.position)
		):
			return invalid
		known[Vector2i(point.position)] = true
	var marker := SnapshotCodec.decode_position(data.get("pin"))
	if (
		not marker.ok
		or marker.position != marker.position.floor()
		or (
			marker.position != Vector2(-1, -1)
			and not Rect2(Vector2.ZERO, map_size).has_point(marker.position)
		)
	):
		return invalid
	var restored_caves: Dictionary[StringName, Dictionary] = {}
	var restored_pins: Dictionary[StringName, Vector2i] = {}
	if not data.get("caves") is Dictionary:
		return invalid
	for id: Variant in data.caves:
		if not id is String:
			return invalid
		var cave: Dictionary = {}
		for candidate: Dictionary in definition.caves:
			if candidate.id == id:
				cave = candidate
		var row: Variant = data.caves[id]
		if cave.is_empty() or not row is Dictionary or not row.get("explored") is Array:
			return invalid
		var local_cells: Dictionary[Vector2i, bool] = {}
		for encoded: Variant in row.explored:
			var decoded := SnapshotCodec.decode_position(encoded)
			if not decoded.ok or decoded.position != decoded.position.floor():
				return invalid
			var cell := Vector2i(decoded.position)
			var world_cell: Vector2i = cell + cave.bounds.position
			if (
				local_cells.has(cell)
				or not cave.floors.any(
					func(area: Rect2i) -> bool: return area.has_point(world_cell)
				)
			):
				return invalid
			local_cells[cell] = true
		var local_pin := SnapshotCodec.decode_position(row.get("pin"))
		if (
			not local_pin.ok
			or local_pin.position != local_pin.position.floor()
			or (
				local_pin.position != Vector2(-1, -1)
				and not local_cells.has(Vector2i(local_pin.position))
			)
		):
			return invalid
		restored_caves[StringName(id)] = local_cells
		restored_pins[StringName(id)] = Vector2i(local_pin.position)
	visited_regions.clear()
	if data.has("regions"):
		for region: Variant in data.regions:
			if (
				not region is String
				or not definition.region_centers.has(region)
				or region in visited_regions
			):
				return invalid
			visited_regions.append(region)
	else:
		for block: Vector2i in known:
			var region := definition.region_at(block * 16 + Vector2i(8, 8))
			if region not in visited_regions:
				visited_regions.append(region)
	visited_pois.assign(sites)
	discovered.assign(data.found)
	read_notes.assign(data.read)
	explored = known
	surveyed_landmarks.assign(surveyed)
	pin = Vector2i(marker.position)
	tower_seen = data.tower
	frequency_known = data.frequency
	battery_made = data.battery
	repaired = data.repaired
	retry_at = data.retry_at
	layout = definition
	cave_explored = restored_caves
	cave_pins = restored_pins
	return OperationResult.success()

# gdlint: enable=max-returns

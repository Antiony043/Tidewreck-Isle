class_name RescueEventService
extends RefCounted

signal hud_changed(line: String)
signal alert(line: String)

const DAY := 1440
const DAWN := 360
const HORIZON := 3 * DAY
const BAY_LABEL := "接应海湾（410东，248南）"

var start := -1
var attempt := 0
var stayed := 0
var status: StringName = &"none"
var reminded := false


func available_windows(now: float, weather: WeatherSystem) -> Array[int]:
	var starts: Array[int] = []
	var today := floori(now / DAY)
	for day: int in range(today, today + 4):
		var dawn := day * DAY + DAWN
		if dawn < now or dawn > now + HORIZON:
			continue
		# A weather slot lasts four hours. The boat needs both sides of the 08:00 change.
		if weather.weather_at(dawn) == &"clear" and weather.weather_at(dawn + 120) == &"clear":
			starts.append(dawn)
	return starts


func reserve(dawn: int, now: float, weather: WeatherSystem) -> OperationResult:
	if status in [&"signaling", &"arrived"]:
		return OperationResult.failure(&"rescue_in_progress")
	if status == &"booked" and start == dawn:
		return OperationResult.success()
	if dawn not in available_windows(now, weather):
		return OperationResult.failure(&"window_unavailable")
	start = dawn
	attempt += 1
	status = &"booked"
	reminded = false
	if now >= start - 240:
		advance(now)
	else:
		hud_changed.emit(hud_line())
	return OperationResult.success()


func cancel() -> void:
	if status == &"booked":
		status = &"cancelled"
		reminded = false
		hud_changed.emit("")


func advance(now: float) -> void:
	if status != &"booked":
		return
	if now >= start + 60:
		status = &"missed"
		reminded = false
		hud_changed.emit("")
		alert.emit("已错过第%d天的发信时段。原有营地和设备仍可用，回塔台或收听台重约。" % day_number())
	elif not reminded and now >= start - 240:
		reminded = true
		hud_changed.emit(hud_line())
		alert.emit(
			(
				"船台提醒：接应潮窗将在 4 小时内开启，请到%s准备。" % BAY_LABEL
				if now < start
				else "接应潮窗已经开启，请在 07:00 前到海湾火盆发信。"
			)
		)


func day_number() -> int:
	return floori(float(start) / DAY) + 1


func hud_line() -> String:
	if status == &"arrived":
		return "救援艇等在红白浮标旁　·　410东，248南"
	if status != &"booked":
		return ""
	var prefix := "船台提醒" if reminded else "已预约"
	return "%s　·　第%d天 06:00–09:00　%s" % [prefix, day_number(), BAY_LABEL]


func journal_line() -> String:
	match status:
		&"booked":
			return "%s\n06:00 至 07:00 前须在火盆发信。" % hud_line()
		&"arrived":
			return hud_line()
		&"cancelled":
			return "已取消第%d天的预约。可以另选晴窗，也可以继续留岛。" % day_number()
		&"missed":
			return "已错过第%d天的发信时段。设备和物资保留，可免费重约。" % day_number()
	return (
		{
			&"signaling": "信号正在燃烧。守住火盆，留在浮标 48 米内。",
			&"failed": "这次信号已中断。备好燃料后可再约。",
			&"departed": "小艇已离去。可以继续生活，也可预约下一次接应。"
		}
		. get(status, "海湾已标定。尚未预约接应。")
	)


func to_snapshot() -> Dictionary:
	return {
		"start": start,
		"attempt": attempt,
		"stayed": stayed,
		"status": String(status),
		"reminded": reminded
	}


func restore(
	data: Variant, now: float, weather: WeatherSystem, bay_marked: bool
) -> OperationResult:
	var invalid := OperationResult.failure(&"invalid_rescue_window")
	if (
		not data is Dictionary
		or (
			data.get("status")
			not in [
				"none",
				"booked",
				"cancelled",
				"missed",
				"signaling",
				"arrived",
				"failed",
				"departed"
			]
		)
		or not data.get("reminded") is bool
		or typeof(data.get("start")) not in [TYPE_INT, TYPE_FLOAT]
		or not is_finite(data.start)
		or floor(data.start) != data.start
		or not SurvivalState.finite_nonnegative(data.get("attempt"))
		or floor(data.attempt) != data.attempt
		or not SurvivalState.finite_nonnegative(data.get("stayed", 0))
		or floor(data.get("stayed", 0)) != data.get("stayed", 0)
		or data.get("stayed", 0) > data.attempt
	):
		return invalid
	var dawn := int(data.start)
	if data.status == "none":
		if dawn != -1 or data.attempt != 0 or data.reminded:
			return invalid
	else:
		var day := floori(float(dawn) / DAY)
		if (
			not bay_marked
			or data.attempt < 1
			or dawn < 0
			or dawn % DAY != DAWN
			or dawn > now + HORIZON
			or day >= weather._plans.size()
			or weather.weather_at(dawn) != &"clear"
			or weather.weather_at(dawn + 120) != &"clear"
		):
			return invalid
		if data.status == "booked":
			if now >= dawn + 60 or data.reminded != (now >= dawn - 240):
				return invalid
		elif (
			data.reminded
			or (data.status == "missed" and now < dawn + 60)
			or (data.status in ["signaling", "arrived", "failed", "departed"] and now < dawn)
		):
			return invalid
	start = dawn
	stayed = int(data.get("stayed", 0))
	attempt = int(data.attempt)
	status = StringName(data.status)
	reminded = data.reminded
	hud_changed.emit(hud_line())
	return OperationResult.success()

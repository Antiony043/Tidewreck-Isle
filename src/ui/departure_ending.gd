extends Control

const RECORDS_ART := preload("res://assets/ui/ending_records.svg")
const RESCUE_ART := preload("res://assets/ui/ending_rescue.svg")
const HORN := preload("res://assets/audio/skiff_horn.wav")
var elapsed := 0.0


func _ready() -> void:
	$Horn.stream = HORN


func present(records: bool, day: int, regions: int, camps: int) -> void:
	%Title.text = "带回完整监测记录" if records else "只带回求救信息"
	%Story.text = (
		"船员伸手接过湿透的记录夹。“这两行时间……它们是听见机器才上来的？”\n你把封存库的曲线摊在甲板上。岸灯缩成一点时，船台已经开始抄报。"
		if records
		else "“还有人在海湾等船吗？”你摇摇头，把最后一次呼叫的频段写进航海日志。\n船员递来一杯淡水。你回过头，直到再也分不清哪一点是营地的火。"
	)
	%Stats.text = "第 %d 天离岛　　　已发现区域　%d / 8　　　营地设施　%d 座" % [day, regions, camps]
	($Backdrop as TextureRect).texture = RECORDS_ART if records else RESCUE_ART
	$Horn.play()
	%Return.grab_focus()


func _process(delta: float) -> void:
	elapsed += delta
	$Text.modulate.a = clampf(elapsed * 1.5, 0.0, 1.0)
	queue_redraw()


func _draw() -> void:
	# The authored backdrop carries the panorama; these sparse moving crests keep the
	# ending alive without competing with the readable text bed.
	var scale_factor := size.x / 640.0
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * scale_factor)
	for i: int in 30:
		var x := fposmod(i * 61.0 - elapsed * (5.0 + i % 4), 656.0) - 8.0
		var y := 136.0 + (i * 29) % 194
		var length := 3 + i % 9
		var color := Color("#4d7d7b") if i % 3 else Color("#71988f")
		draw_rect(Rect2(floorf(x), y, length, 1), color)
	for i: int in 10:
		var x := fposmod(i * 83.0 - elapsed * (2.0 + i % 2), 640.0)
		draw_rect(Rect2(floorf(x), 171.0 + (i * 17) % 150, 2 + i % 5, 1), Color("#647f77"))

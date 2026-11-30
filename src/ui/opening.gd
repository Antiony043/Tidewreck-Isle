class_name Opening
extends Control

signal finished

const CONTEXT := "昨夜，调查船在暴潮中偏离航线。\n你最后记得的，是海水涌进舱门。\n\n醒来时，潮白湾只剩船骸和散落的救生物资。\n先让自己活过今晚，再寻找回去的路。"
var _seconds := 0.0


func _ready() -> void:
	%Context.text = CONTEXT
	%Continue.pressed.connect(dismiss)
	hide()
	set_process(false)


func present() -> void:
	_seconds = 0.0
	show()
	set_process(true)
	%Continue.grab_focus()


func dismiss() -> void:
	if not visible:
		return
	hide()
	set_process(false)
	finished.emit()


func _process(delta: float) -> void:
	_seconds += delta
	%Countdown.text = "%.0f 秒后苏醒 · 可随时跳过 · 前情可在日记回顾" % maxf(0.0, 12.0 - _seconds)
	if _seconds >= 12.0:
		dismiss()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"pause") and not event.is_echo():
		dismiss()
		get_viewport().set_input_as_handled()

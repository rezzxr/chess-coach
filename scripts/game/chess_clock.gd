class_name ChessClock
extends RefCounted
## Шахматные часы: остаток каждой стороны, добавка за ход и падение флажка. Время в миллисекундах.

const LOW_TIME_MS: float = 20_000.0

var increment: float = 0.0
var remaining: PackedFloat64Array = PackedFloat64Array([0.0, 0.0])
## Остатки перед ходом с этим номером: нужны, чтобы вернуть время при переигровке.
var _history: Dictionary[int, PackedFloat64Array] = {}


func _init(base_ms: int, increment_ms: int = 0) -> void:
	increment = float(increment_ms)
	remaining = PackedFloat64Array([float(base_ms), float(base_ms)])


## Списывает время. true — флажок упал.
func tick(side: int, elapsed_ms: float) -> bool:
	remaining[side] = maxf(remaining[side] - elapsed_ms, 0.0)
	return remaining[side] <= 0.0


## Сторона сделала ход номер at_ply (с нуля) и получает добавку.
func press(side: int, at_ply: int) -> void:
	remaining[side] += increment
	_history[at_ply + 1] = remaining.duplicate()


## Позиция перед ходом at_ply: время на неё ещё не потрачено.
func rewind(at_ply: int) -> void:
	if _history.has(at_ply):
		remaining = _history[at_ply].duplicate()
	for key: int in _history.keys():
		if key > at_ply:
			_history.erase(key)


func remember_start() -> void:
	_history[0] = remaining.duplicate()


## «4:05», а в последние 20 секунд — «0:09.4».
static func format(milliseconds: float) -> String:
	if milliseconds < LOW_TIME_MS:
		var tenths: int = ceili(milliseconds / 100.0)
		return "%d:%02d.%d" % [tenths / 600, (tenths / 10) % 60, tenths % 10]
	var seconds: int = ceili(milliseconds / 1000.0)
	return "%d:%02d" % [seconds / 60, seconds % 60]

class_name GameSnapshot
extends RefCounted
## Полное состояние партии перед одним ходом. Стек таких снимков ведёт GameSession,
## поэтому «Отменить ход» возвращает ровно то, что было, до самого начала.
## Карточки тренера хранятся там же по номерам ходов: после отмены снова видна прежняя.

## Копия позиции целиком: доска, очередь хода, рокировки, поле взятия на проходе,
## счётчик 50 ходов, история повторений и журнал ходов.
var rules: ChessRules
## Взятые фигуры обеих сторон по порядку.
var captured: PackedInt32Array = PackedInt32Array()
var resigned: bool = false
var flagged: int = -1


static func take(game: GameSession) -> GameSnapshot:
	var shot: GameSnapshot = GameSnapshot.new()
	shot.rules = game.position.clone()
	shot.captured = game.captured.duplicate()
	shot.resigned = game.resigned
	shot.flagged = game.flagged
	return shot


func fen() -> String:
	return rules.to_fen()

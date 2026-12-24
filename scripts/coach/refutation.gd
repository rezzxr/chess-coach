class_name Refutation
extends RefCounted
## Ответ на «Почему не мой ход?»: наказание за ход, разложенное по кадрам.
## Кадр — позиция и стрелка следующего хода. Экран листает кадры, тренер только собирает их.

class Frame:
	extends RefCounted
	var rules: ChessRules
	## Ход, который привёл к позиции (0 — его подсвечивать не нужно), и ход, который будет показан стрелкой.
	var played: int = 0
	var next: int = 0
	var next_is_hero: bool = false


## Сколько полуходов наказания показываем.
const DEPTH: int = 3

var frames: Array[Frame] = []
## Слова к каждому полуходу наказания: у первого кадра (позиция до ошибки) слов нет.
var steps: PackedStringArray = PackedStringArray()
## Что именно отдано: фигура, поле, время или ничья.
var verdict: String = ""
## Клетка потери, или -1.
var lost_square: int = -1
var better: String = ""
var better_move: int = 0


func add_frame(rules: ChessRules, played: int) -> Frame:
	var frame: Frame = Frame.new()
	frame.rules = rules.clone()
	frame.played = played
	frames.append(frame)
	return frame


func last_index() -> int:
	return frames.size() - 1


## Слова, которые уже прозвучали к этому кадру.
func steps_until(index: int) -> PackedStringArray:
	return steps.slice(0, clampi(index, 0, steps.size()))

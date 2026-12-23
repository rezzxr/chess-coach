class_name EngineResult
extends RefCounted
## Результат одного задания движку: линии анализа и выбранный ход.

var job_id: int = 0
var kind: int = 0
var lines: Array[EngineLine] = []
var best_move: String = ""
var depth: int = 0
var finished: bool = false
var from_stockfish: bool = false


func top_score() -> int:
	return lines[0].score() if not lines.is_empty() else 0


func has_lines() -> bool:
	return not lines.is_empty() and not lines[0].pv.is_empty()


## Линия, начинающаяся с этого хода, или null.
func line_for(uci: String) -> EngineLine:
	for line: EngineLine in lines:
		if line.best_move() == uci:
			return line
	return null


## Насколько первая линия лучше второй в процентах шансов на победу. 0, если линия одна.
func gap() -> float:
	if lines.size() < 2:
		return 0.0
	return lines[0].win_percent() - lines[1].win_percent()

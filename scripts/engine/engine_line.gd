class_name EngineLine
extends RefCounted
## Одна линия анализа. Оценка — с точки зрения стороны, чей ход в позиции анализа.

const MATE_SCORE: int = 30_000

var cp: int = 0
## Мат в N ходов: положительное — ставит делающий ход, отрицательное — получает. 0 — мата нет.
var mate: int = 0
var depth: int = 0
var pv: PackedStringArray = PackedStringArray()


static func create(p_cp: int, p_mate: int, p_depth: int, p_pv: PackedStringArray) -> EngineLine:
	var line: EngineLine = EngineLine.new()
	line.cp = p_cp
	line.mate = p_mate
	line.depth = p_depth
	line.pv = p_pv
	return line


## Единая шкала: мат переводится в очень большое число сантипешек.
func score() -> int:
	if mate > 0:
		return MATE_SCORE - mate * 10
	if mate < 0:
		return -MATE_SCORE - mate * 10
	return cp


func best_move() -> String:
	return pv[0] if not pv.is_empty() else ""


func win_percent() -> float:
	return score_to_win_percent(score())


## Логистическая кривая «сантипешки -> шансы на победу» (та же форма, что у Lichess).
static func score_to_win_percent(score_cp: int) -> float:
	if absi(score_cp) > MATE_SCORE - 5000:
		return 100.0 if score_cp > 0 else 0.0
	return 50.0 + 50.0 * (2.0 / (1.0 + exp(-0.00368208 * float(score_cp))) - 1.0)


## «+1.3», «−0.4», «мат в 3» — для показа на экране.
static func format_score(score_cp: int) -> String:
	if absi(score_cp) > MATE_SCORE - 5000:
		var moves: int = (MATE_SCORE - absi(score_cp)) / 10
		if moves == 0:
			return "мат"
		return ("мат в %d" if score_cp > 0 else "−мат в %d") % moves
	var pawns: float = float(score_cp) / 100.0
	if absf(pawns) < 0.05:
		return "0.0"
	return ("+%.1f" if pawns > 0.0 else "−%.1f") % absf(pawns)

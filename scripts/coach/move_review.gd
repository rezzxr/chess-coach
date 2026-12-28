class_name MoveReview
extends RefCounted
## Полный разбор одного хода. Оценки — с точки зрения того, кто ходил.

var ply: int = 0
var move: int = 0
var uci: String = ""
## Ход словами: «твой слон вышел с f1 на c4».
var spoken: String = ""
var is_hero: bool = true
var category: RezzxrCoach.Category = RezzxrCoach.Category.GOOD
var score_before: int = 0
var score_after: int = 0
var win_before: float = 50.0
var win_after: float = 50.0
## Потеря шансов на победу в процентах.
var loss: float = 0.0
## Потеря в сантипешках против лучшей линии — по ней тренер ставит категорию.
var cp_loss: int = 0
## Сколько сантипешек материала ход отдаёт.
var sacrifice: int = 0
var depth: int = 0
var from_stockfish: bool = false

var before_fen: String = ""
var after_fen: String = ""
var best_uci: String = ""
var best_line: PackedStringArray = PackedStringArray()
var reply_line: PackedStringArray = PackedStringArray()
## Ходы, которые засчитываются при повторном решении.
var accepted: PackedStringArray = PackedStringArray()
## Три лучшие линии из разбора позиции до хода — основа для «Сравнить 3 линии».
var lines_before: Array[EngineLine] = []
## Четыре блока после хода ученика: куда лучше, почему, что будет дальше, что проверить.
var better_text: String = ""
var facts_text: String = ""
var next_text: String = ""
var check_text: String = ""

var insights: Array[Insight] = []
## Что давал лучший ход и чем наказан сыгранный.
var missed: Array[Insight] = []
var punished: Array[Insight] = []

var explanation: String = ""
var threat_text: String = ""
var hint: String = ""
var why: String = ""
var threat_arrows: Array[Vector2i] = []
var best_arrows: Array[Vector2i] = []


func is_bad() -> bool:
	return category in [RezzxrCoach.Category.INACCURACY, RezzxrCoach.Category.MISTAKE,
			RezzxrCoach.Category.BLUNDER, RezzxrCoach.Category.MISSED_WIN]


## Настолько плохо, что стоит остановиться до ответа соперника.
func is_serious() -> bool:
	return category in [RezzxrCoach.Category.MISTAKE, RezzxrCoach.Category.BLUNDER, RezzxrCoach.Category.MISSED_WIN]


func score_change_text() -> String:
	return "%s → %s" % [EngineLine.format_score(score_before), EngineLine.format_score(score_after)]


## Номер хода в партии — последнее поле FEN.
func move_number() -> int:
	return before_fen.get_slice(" ", 5).to_int()

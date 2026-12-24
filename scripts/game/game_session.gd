class_name GameSession
extends RefCounted
## Одна партия: ходы, анализ позиций и разборы. Без интерфейса и движка, поэтому легко проверяется тестами.

var base_fen: String = ChessRules.START_FEN
var hero: int = ChessRules.WHITE
var position: ChessRules
var moves: PackedInt32Array = PackedInt32Array()
var uci_moves: PackedStringArray = PackedStringArray()
## Снимок состояния перед каждым ходом: на них держится «Отменить ход».
var snapshots: Array[GameSnapshot] = []
## Взятые фигуры обеих сторон по порядку.
var captured: PackedInt32Array = PackedInt32Array()
## Анализ позиции перед ходом с этим номером (полуходы с нуля).
var analyses: Dictionary[int, EngineResult] = {}
## Что сделал бы соперник, если бы ученик перед этим ходом пропустил очередь.
var dangers: Dictionary[int, EngineResult] = {}
var reviews: Dictionary[int, MoveReview] = {}
## Все разборы ходов ученика, включая взятые назад: уроки строятся и по ним.
var hero_history: Array[MoveReview] = []
var resigned: bool = false
## Чей флажок упал: 0 — белых, 1 — чёрных, -1 — время не вышло.
var flagged: int = -1
var reviewed: bool = false
## Самый дальний ход ученика, за который уже начислен опыт. Отмена хода не даёт заработать дважды.
var paid_ply: int = -1
## Полуход последней спокойной позиции, отложенной для тренировки.
var quiet_ply: int = -99
## Позиции, исправление которых уже оплачено.
var fixed_fens: Dictionary[String, bool] = {}


func _init(fen: String = ChessRules.START_FEN, hero_color: int = ChessRules.WHITE) -> void:
	base_fen = fen
	hero = hero_color
	position = ChessRules.new(fen)


func ply() -> int:
	return moves.size()


func is_hero_turn() -> bool:
	return position.turn == hero


func is_hero_ply(at_ply: int) -> bool:
	return (start_turn() + at_ply) % 2 == hero


func start_turn() -> int:
	return (position.turn + moves.size()) % 2


func push(move: int) -> void:
	snapshots.append(GameSnapshot.take(self))
	moves.append(move)
	uci_moves.append(ChessRules.move_to_uci(move))
	position.make_move(move)
	if position.last_captured() != 0:
		captured.append(position.last_captured())


## Возвращает партию к состоянию перед ходом at_ply. at_ply == ply() только снимает сдачу и флажок.
func rewind(at_ply: int) -> void:
	resigned = false
	flagged = -1
	if at_ply < moves.size():
		var shot: GameSnapshot = snapshots[at_ply]
		position = shot.rules
		captured = shot.captured
		resigned = shot.resigned
		flagged = shot.flagged
		moves.resize(at_ply)
		uci_moves.resize(at_ply)
		snapshots.resize(at_ply)
	for key: int in reviews.keys():
		if key >= at_ply:
			reviews.erase(key)
	for key: int in analyses.keys():
		if key > at_ply:
			analyses.erase(key)
	for key: int in dangers.keys():
		if key > at_ply:
			dangers.erase(key)


## Куда вернёт «Отменить ход»: перед последним ходом ученика. -1 — отменять нечего.
## Если партия кончилась сдачей или флажком на ходу ученика, сначала отменяется только это.
func undo_ply() -> int:
	if (resigned or flagged >= 0) and is_hero_turn():
		return ply()
	for at: int in range(ply() - 1, -1, -1):
		if is_hero_ply(at):
			return at
	return -1


## С какого полухода началось окончание: ферзи разменяны или фигур осталось мало. -1 — его не было.
func ending_ply() -> int:
	var pos: ChessRules = ChessRules.new(base_fen)
	for at: int in ply() + 1:
		var no_queens: bool = pos.pieces_of(ChessRules.WHITE, ChessRules.QUEEN).is_empty() \
				and pos.pieces_of(ChessRules.BLACK, ChessRules.QUEEN).is_empty()
		if (no_queens or PositionFeatures.phase_of(pos) == PositionFeatures.Phase.ENDGAME) \
				and pos.outcome() == ChessRules.Outcome.ONGOING:
			return at
		if at < ply():
			pos.make_move(moves[at])
	return -1


## Позиция после count полуходов, вместе с историей повторений.
func position_at(count: int) -> ChessRules:
	var pos: ChessRules = ChessRules.new(base_fen)
	for i: int in mini(count, moves.size()):
		pos.make_move(moves[i])
	return pos


func add_review(at_ply: int, review: MoveReview) -> void:
	review.ply = at_ply
	reviews[at_ply] = review
	if review.is_hero:
		hero_history.append(review)


func last_hero_review() -> MoveReview:
	for at_ply: int in range(moves.size() - 1, -1, -1):
		if reviews.has(at_ply) and reviews[at_ply].is_hero:
			return reviews[at_ply]
	return null


func is_over() -> bool:
	return resigned or flagged >= 0 or position.outcome() != ChessRules.Outcome.ONGOING


func result_text() -> String:
	if resigned:
		return "Партия сдана"
	if flagged >= 0:
		if not _can_win(1 - flagged):
			return "Время вышло, но матовать нечем. Ничья"
		return "Твоё время вышло. Победа за rezzxr" if flagged == hero else "Время rezzxr вышло. Победа за тобой"
	match position.outcome():
		ChessRules.Outcome.CHECKMATE:
			return "Мат. Победа за тобой" if position.turn != hero else "Мат. Победа за rezzxr"
		ChessRules.Outcome.STALEMATE:
			return "Пат. Ничья"
		ChessRules.Outcome.THREEFOLD:
			return "Троекратное повторение. Ничья"
		ChessRules.Outcome.FIFTY_MOVES:
			return "50 ходов без взятий и ходов пешками. Ничья"
		ChessRules.Outcome.INSUFFICIENT:
			return "Матовать нечем. Ничья"
	return ""


func result_code() -> String:
	if resigned:
		return "0-1" if hero == ChessRules.WHITE else "1-0"
	if flagged >= 0:
		if not _can_win(1 - flagged):
			return "1/2-1/2"
		return "0-1" if flagged == ChessRules.WHITE else "1-0"
	match position.outcome():
		ChessRules.Outcome.ONGOING:
			return "*"
		ChessRules.Outcome.CHECKMATE:
			return "1-0" if position.turn == ChessRules.BLACK else "0-1"
	return "1/2-1/2"


## Одинокий король не ставит мат: соперник, у которого упал флажок, получает ничью.
func _can_win(color: int) -> bool:
	return position.material(color) > 0


## Кто проиграл: цвет или -1, если партия идёт либо закончилась вничью.
func loser() -> int:
	match result_code():
		"1-0":
			return ChessRules.BLACK
		"0-1":
			return ChessRules.WHITE
	return -1


func pgn() -> String:
	var white: String = "Ученик" if hero == ChessRules.WHITE else "rezzxr"
	var black: String = "rezzxr" if hero == ChessRules.WHITE else "Ученик"
	var text: String = "[Event \"Партия с тренером rezzxr\"]\n[Date \"%s\"]\n[White \"%s\"]\n[Black \"%s\"]\n[Result \"%s\"]\n" % [
			Time.get_date_string_from_system().replace("-", "."), white, black, result_code()]
	if base_fen != ChessRules.START_FEN:
		text += "[SetUp \"1\"]\n[FEN \"%s\"]\n" % base_fen
	var pos: ChessRules = ChessRules.new(base_fen)
	var body: PackedStringArray = PackedStringArray()
	for i: int in moves.size():
		if pos.turn == ChessRules.WHITE:
			body.append("%d." % pos.fullmove)
		elif i == 0:
			body.append("%d..." % pos.fullmove)
		body.append(pos.move_to_san(moves[i]))
		pos.make_move(moves[i])
	body.append(result_code())
	return text + "\n" + " ".join(body) + "\n"


## Сколько ходов ученика каждой категории в итоговой партии.
func category_counts() -> Dictionary[int, int]:
	var counts: Dictionary[int, int] = {}
	for at_ply: int in reviews:
		if reviews[at_ply].is_hero:
			var category: int = reviews[at_ply].category
			counts[category] = counts.get(category, 0) + 1
	return counts

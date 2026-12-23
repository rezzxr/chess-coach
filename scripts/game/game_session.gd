class_name GameSession
extends RefCounted
## Одна партия: ходы, анализ позиций и разборы. Без интерфейса и движка, поэтому легко проверяется тестами.

var base_fen: String = ChessRules.START_FEN
var hero: int = ChessRules.WHITE
var position: ChessRules
var moves: PackedInt32Array = PackedInt32Array()
var uci_moves: PackedStringArray = PackedStringArray()
## Анализ позиции перед ходом с этим номером (полуходы с нуля).
var analyses: Dictionary[int, EngineResult] = {}
var reviews: Dictionary[int, MoveReview] = {}
## Все разборы ходов ученика, включая взятые назад: уроки строятся и по ним.
var hero_history: Array[MoveReview] = []
var resigned: bool = false
## Чей флажок упал: 0 — белых, 1 — чёрных, -1 — время не вышло.
var flagged: int = -1
var reviewed: bool = false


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
	moves.append(move)
	uci_moves.append(ChessRules.move_to_uci(move))
	position.make_move(move)


## Возвращает партию к состоянию перед ходом at_ply.
func rewind(at_ply: int) -> void:
	while moves.size() > at_ply:
		position.undo_move()
		moves.resize(moves.size() - 1)
		uci_moves.resize(uci_moves.size() - 1)
	for key: int in reviews.keys():
		if key >= at_ply:
			reviews.erase(key)
	for key: int in analyses.keys():
		if key > at_ply:
			analyses.erase(key)
	resigned = false
	flagged = -1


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

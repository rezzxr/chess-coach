class_name BlunderHunt
extends RefCounted
## «Охота на зевок»: rezzxr нарочно ошибается так, как ошибаются люди, и даёт 15 секунд на наказание.
## Здесь только выбор ошибки и отсчёт. Кто и когда ходит, решает GameController.

enum Phase { OFF, ARMED, ACTIVE, LATE }

const SECONDS: float = 15.0
## До этого полухода охоты нет: в дебюте ошибка почти всегда видна по книге.
const FIRST_PLY: int = 9
## Насколько ход должен быть хуже лучшего, в процентах шансов на победу.
const MIN_LOSS: float = 14.0
const MAX_LOSS: float = 55.0
const MAX_CENTIPAWNS: int = 700

var phase: Phase = Phase.OFF
var time_left: float = 0.0
## Номер полухода с подставленной ошибкой.
var ply: int = -1


func arm() -> void:
	phase = Phase.ARMED
	ply = -1


func disarm() -> void:
	phase = Phase.OFF
	ply = -1


func start(at_ply: int) -> void:
	phase = Phase.ACTIVE
	time_left = SECONDS
	ply = at_ply


func is_running() -> bool:
	return phase == Phase.ACTIVE or phase == Phase.LATE


## true — время только что вышло.
func tick(delta: float) -> bool:
	if phase != Phase.ACTIVE:
		return false
	time_left = maxf(time_left - delta, 0.0)
	if time_left > 0.0:
		return false
	phase = Phase.LATE
	return true


## Можно ли ошибаться здесь: партия ещё не решена и ход не вынужденный.
static func is_suitable(pos: ChessRules, at_ply: int) -> bool:
	return at_ply >= FIRST_PLY and not pos.in_check(pos.turn) and pos.legal_moves().size() >= 8


## Выбирает ошибку из линий движка. null — правдоподобной ошибки нет, лучше сыграть обычный ход.
static func pick(pos: ChessRules, lines: Array[EngineLine], roll: float) -> EngineLine:
	if lines.size() < 3:
		return null
	var best: EngineLine = lines[0]
	# В проигранной или уже выигранной позиции подстава ничему не учит.
	if absi(best.score()) > 350:
		return null
	var options: Array[EngineLine] = []
	var weights: PackedFloat32Array = PackedFloat32Array()
	var total: float = 0.0
	for line: EngineLine in lines.slice(1):
		var loss: float = best.win_percent() - line.win_percent()
		if loss < MIN_LOSS or loss > MAX_LOSS or line.pv.size() < 2 or best.score() - line.score() > MAX_CENTIPAWNS:
			continue
		var weight: float = human_appeal(pos, pos.move_from_uci(line.best_move())) * _punishment(pos, line)
		if weight <= 0.0:
			continue
		options.append(line)
		weights.append(weight)
		total += weight
	var target: float = clampf(roll, 0.0, 0.999) * total
	for i: int in options.size():
		target -= weights[i]
		if target <= 0.0:
			return options[i]
	return null


## Насколько ход похож на человеческий: жадное взятие, шах, нападение, выход к центру. Бессмысленные ходы отсеяны.
static func human_appeal(pos: ChessRules, move: int) -> float:
	if move == 0:
		return 0.0
	var to: int = ChessRules.move_to(move)
	var kind: int = pos.board[ChessRules.move_from(move)] & 7
	var appeal: float = 0.4
	if pos.board[to] != 0:
		appeal += 2.0
	var after: ChessRules = pos.clone()
	after.make_move(move)
	if after.in_check(after.turn):
		appeal += 1.5
	for sq: int in after.attacks_from(to):
		var piece: int = after.board[sq]
		if piece != 0 and (piece >> 3) == after.turn and ChessRules.PIECE_VALUES[piece & 7] > ChessRules.PIECE_VALUES[kind]:
			appeal += 1.0
			break
	if PositionFeatures.center_distance(to) < PositionFeatures.center_distance(ChessRules.move_from(move)):
		appeal += 0.6
	if kind == ChessRules.KING:
		appeal *= 0.3
	# Просто подставить ферзя или ладью под пешку живой соперник не станет.
	if after.capture_gain(to, after.turn) - (ChessRules.PIECE_VALUES[pos.board[to] & 7]) >= 400:
		appeal *= 0.15
	return appeal


## Ошибку должно быть чем наказать: лучше всего взятием или шахом, тихий ответ ценится ниже.
static func _punishment(pos: ChessRules, line: EngineLine) -> float:
	var after: ChessRules = pos.clone()
	after.make_move(after.move_from_uci(line.pv[0]))
	var reply: int = after.move_from_uci(line.pv[1])
	if reply == 0:
		return 0.0
	if after.board[ChessRules.move_to(reply)] != 0:
		return 1.0
	after.make_move(reply)
	return 1.0 if after.in_check(after.turn) else 0.45

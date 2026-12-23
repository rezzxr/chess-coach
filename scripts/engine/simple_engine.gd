class_name SimpleEngine
extends RefCounted
## Резервный движок на GDScript: альфа-бета перебор, форсированное доигрывание взятий,
## таблицы ценности полей. Работает без внешних файлов и заметно слабее Stockfish.

const MATE: int = 30_000
const INFINITY_SCORE: int = 32_000
const MAX_PLY: int = 32
const TT_LIMIT: int = 120_000
const NODES_PER_CHECK: int = 128

const VALUE_MG: Array[int] = [0, 88, 325, 340, 480, 980, 0]
const VALUE_EG: Array[int] = [0, 110, 290, 315, 520, 950, 0]

## Таблицы записаны с точки зрения белых, первая строка — восьмая горизонталь.
const PST_PAWN: Array[int] = [
	0, 0, 0, 0, 0, 0, 0, 0,
	60, 60, 60, 60, 60, 60, 60, 60,
	18, 20, 26, 34, 34, 26, 20, 18,
	6, 8, 14, 28, 28, 12, 8, 6,
	0, 2, 10, 26, 26, 4, 0, 0,
	4, -2, -2, 6, 6, -10, -2, 4,
	4, 8, 8, -22, -22, 10, 8, 4,
	0, 0, 0, 0, 0, 0, 0, 0]
const PST_PAWN_EG: Array[int] = [
	0, 0, 0, 0, 0, 0, 0, 0,
	130, 125, 120, 115, 115, 120, 125, 130,
	72, 70, 64, 58, 58, 64, 70, 72,
	36, 32, 26, 22, 22, 26, 32, 36,
	16, 14, 8, 6, 6, 8, 14, 16,
	6, 6, 2, 2, 2, 2, 6, 6,
	8, 8, 6, 4, 4, 6, 8, 8,
	0, 0, 0, 0, 0, 0, 0, 0]
const PST_KNIGHT: Array[int] = [
	-50, -38, -28, -24, -24, -28, -38, -50,
	-36, -16, 4, 6, 6, 4, -16, -36,
	-26, 6, 16, 22, 22, 16, 6, -26,
	-22, 6, 18, 26, 26, 18, 6, -22,
	-22, 2, 16, 22, 22, 16, 2, -22,
	-26, 4, 14, 14, 14, 14, 4, -26,
	-36, -18, 0, 4, 4, 0, -18, -36,
	-50, -34, -28, -24, -24, -28, -34, -50]
const PST_BISHOP: Array[int] = [
	-18, -10, -10, -10, -10, -10, -10, -18,
	-10, 2, 2, 2, 2, 2, 2, -10,
	-8, 4, 8, 10, 10, 8, 4, -8,
	-6, 10, 10, 16, 16, 10, 10, -6,
	-6, 6, 14, 16, 16, 14, 6, -6,
	-6, 12, 12, 10, 10, 12, 12, -6,
	-8, 12, 4, 6, 6, 4, 12, -8,
	-18, -10, -14, -10, -10, -14, -10, -18]
const PST_ROOK: Array[int] = [
	6, 6, 8, 10, 10, 8, 6, 6,
	14, 18, 18, 20, 20, 18, 18, 14,
	-2, 2, 4, 6, 6, 4, 2, -2,
	-4, 0, 2, 4, 4, 2, 0, -4,
	-6, -2, 0, 4, 4, 0, -2, -6,
	-8, -2, 0, 4, 4, 0, -2, -8,
	-10, -4, 2, 6, 6, 2, -4, -10,
	-4, -2, 6, 12, 12, 8, -2, -4]
const PST_QUEEN: Array[int] = [
	-14, -6, -2, 0, 0, -2, -6, -14,
	-6, 0, 2, 4, 4, 2, 0, -6,
	-4, 2, 6, 6, 6, 6, 2, -4,
	-2, 2, 6, 8, 8, 6, 2, -2,
	-2, 2, 6, 8, 8, 6, 2, -2,
	-4, 4, 4, 4, 4, 4, 2, -4,
	-8, 0, 4, 4, 4, 2, 0, -8,
	-14, -10, -6, 2, -2, -8, -10, -14]
const PST_KING: Array[int] = [
	-50, -50, -50, -50, -50, -50, -50, -50,
	-45, -45, -45, -45, -45, -45, -45, -45,
	-40, -42, -44, -48, -48, -44, -42, -40,
	-32, -36, -40, -46, -46, -40, -36, -32,
	-24, -28, -34, -42, -42, -34, -28, -24,
	-12, -16, -24, -30, -30, -24, -16, -12,
	12, 10, -8, -18, -18, -8, 12, 14,
	18, 32, 14, -8, 0, -4, 36, 22]
const PST_KING_EG: Array[int] = [
	-50, -34, -26, -20, -20, -26, -34, -50,
	-28, -10, 2, 8, 8, 2, -10, -28,
	-20, 4, 20, 28, 28, 20, 4, -20,
	-16, 8, 28, 38, 38, 28, 8, -16,
	-18, 4, 26, 36, 36, 26, 4, -18,
	-22, -2, 14, 22, 22, 14, -2, -22,
	-32, -14, 0, 4, 4, 0, -14, -32,
	-52, -36, -28, -24, -24, -28, -36, -52]

## Вызывается раз в NODES_PER_CHECK узлов; true — немедленно закончить перебор.
var should_stop: Callable = Callable()
var nodes: int = 0

var _pos: ChessRules
var _table: PackedInt32Array = PackedInt32Array()
var _stopped: bool = false
var _deadline_ms: int = 0
var _tt_score: Dictionary[int, int] = {}
var _tt_move: Dictionary[int, int] = {}
var _killers: PackedInt32Array = PackedInt32Array()
var _path: PackedInt64Array = PackedInt64Array()
var _pv: Array[PackedInt32Array] = []


## Углубляется, пока не выйдет время или глубина. on_depth(Array[EngineLine], depth) — после каждой итерации.
func search(position: ChessRules, max_depth: int, time_ms: int, multipv: int, on_depth: Callable = Callable()) -> Array[EngineLine]:
	_pos = position
	_stopped = false
	_deadline_ms = Time.get_ticks_msec() + time_ms
	nodes = 0
	_tt_score.clear()
	_tt_move.clear()
	_killers.resize(MAX_PLY * 2 + 4)
	_killers.fill(0)
	_pv.clear()
	for i: int in MAX_PLY + 2:
		_pv.append(PackedInt32Array())
	_path = position.key_history.duplicate()
	_build_table()

	var root_moves: PackedInt32Array = position.legal_moves()
	var lines: Array[EngineLine] = []
	if root_moves.is_empty():
		return lines
	var order: PackedInt32Array = _ordered(root_moves, 0, 0)
	var base: int = _static_score()
	for depth: int in range(1, max_depth + 1):
		var found: Array[EngineLine] = _search_root(order, depth, base, mini(multipv, order.size()))
		if _stopped and not lines.is_empty():
			break
		lines = found
		if lines.is_empty():
			break
		var front: PackedInt32Array = PackedInt32Array()
		for line: EngineLine in lines:
			front.append(position.move_from_uci(line.best_move()))
		for move: int in order:
			if not front.has(move):
				front.append(move)
		order = front
		if on_depth.is_valid():
			on_depth.call(lines, depth)
		if _stopped or lines[0].mate != 0 and absi(lines[0].mate) * 2 <= depth:
			break
	return lines


func _search_root(order: PackedInt32Array, depth: int, base: int, wanted: int) -> Array[EngineLine]:
	var scores: PackedInt32Array = PackedInt32Array()
	var lines: Array[EngineLine] = []
	for move: int in order:
		var alpha: int = scores[wanted - 1] if scores.size() >= wanted else -INFINITY_SCORE
		var delta: int = _delta(move)
		_pos.apply(move)
		_path.append(_pos.key)
		var score: int = -_negamax(depth - 1, -INFINITY_SCORE, -alpha, 1, -(base + delta))
		_path.resize(_path.size() - 1)
		_pos.unapply()
		if _stopped:
			break
		if score <= alpha:
			continue
		var at: int = 0
		while at < scores.size() and scores[at] >= score:
			at += 1
		scores.insert(at, score)
		var pv: PackedStringArray = PackedStringArray([ChessRules.move_to_uci(move)])
		for step: int in _pv[1]:
			pv.append(ChessRules.move_to_uci(step))
		lines.insert(at, _make_line(score, depth, pv))
		if lines.size() > wanted:
			scores.resize(wanted)
			lines.resize(wanted)
	return lines


func _make_line(score: int, depth: int, pv: PackedStringArray) -> EngineLine:
	var mate: int = 0
	if absi(score) > MATE - 200:
		mate = (MATE - absi(score) + 1) / 2 * signi(score)
	return EngineLine.create(score, mate, depth, pv)


func _negamax(depth: int, alpha: int, beta: int, ply: int, stand: int) -> int:
	_pv[ply].clear()
	nodes += 1
	if nodes % NODES_PER_CHECK == 0:
		_poll()
	if _stopped:
		return 0
	if _pos.halfmove >= 100 or _path.count(_pos.key) > 1:
		return 0
	var checked: bool = _pos.in_check(_pos.turn)
	if checked and ply < MAX_PLY - 4:
		depth += 1
	if depth <= 0 or ply >= MAX_PLY:
		return _quiesce(alpha, beta, ply, stand)

	var original_alpha: int = alpha
	var tt_key: int = _pos.key
	var stored: int = _tt_score.get(tt_key, 0)
	if stored != 0 and ply > 0:
		# score + 40000 | глубина << 17 | тип границы << 24
		var tt_depth: int = (stored >> 17) & 127
		if tt_depth >= depth:
			var tt_value: int = (stored & 0x1FFFF) - 40_000
			var bound: int = stored >> 24
			if absi(tt_value) < MATE - 200:
				if bound == 1 or bound == 2 and tt_value >= beta or bound == 3 and tt_value <= alpha:
					return tt_value

	var moves: PackedInt32Array = _ordered(_pos.pseudo_moves(), _tt_move.get(tt_key, 0), ply)
	var color: int = _pos.turn
	var best: int = -INFINITY_SCORE
	var best_move: int = 0
	var legal: int = 0
	for move: int in moves:
		var quiet: bool = _pos.board[(move >> 6) & 63] == 0 and move >> 12 == 0
		var delta: int = _delta(move)
		_pos.apply(move)
		if _pos.is_attacked(_pos.king_sq[color], 1 - color):
			_pos.unapply()
			continue
		legal += 1
		_path.append(_pos.key)
		var score: int = 0
		var next: int = -(stand + delta)
		if legal > 4 and depth >= 3 and quiet and not checked:
			score = -_negamax(depth - 2, -alpha - 1, -alpha, ply + 1, next)
			if score > alpha:
				score = -_negamax(depth - 1, -beta, -alpha, ply + 1, next)
		elif legal > 1:
			score = -_negamax(depth - 1, -alpha - 1, -alpha, ply + 1, next)
			if score > alpha and score < beta:
				score = -_negamax(depth - 1, -beta, -alpha, ply + 1, next)
		else:
			score = -_negamax(depth - 1, -beta, -alpha, ply + 1, next)
		_path.resize(_path.size() - 1)
		_pos.unapply()
		if _stopped:
			return 0
		if score > best:
			best = score
			best_move = move
			if score > alpha:
				alpha = score
				var line: PackedInt32Array = PackedInt32Array([move])
				line.append_array(_pv[ply + 1])
				_pv[ply] = line
				if alpha >= beta:
					if quiet and _killers[ply * 2] != move:
						_killers[ply * 2 + 1] = _killers[ply * 2]
						_killers[ply * 2] = move
					break
	if legal == 0:
		return -MATE + ply if checked else 0
	if _tt_score.size() > TT_LIMIT:
		_tt_score.clear()
		_tt_move.clear()
	var kind: int = 1
	if best >= beta:
		kind = 2
	elif best <= original_alpha:
		kind = 3
	_tt_score[tt_key] = (best + 40_000) | (clampi(depth, 0, 127) << 17) | (kind << 24)
	_tt_move[tt_key] = best_move
	return best


func _quiesce(alpha: int, beta: int, ply: int, stand: int) -> int:
	nodes += 1
	if nodes % NODES_PER_CHECK == 0:
		_poll()
	if _stopped or stand >= beta or ply >= MAX_PLY:
		return stand
	alpha = maxi(alpha, stand)
	var best: int = stand
	var color: int = _pos.turn
	for move: int in _ordered(_pos.pseudo_moves(true), 0, ply):
		var delta: int = _delta(move)
		if stand + delta + 150 < alpha:
			continue
		if (_pos.board[move & 63] & 7) > (_pos.board[(move >> 6) & 63] & 7) and _pos.see(move) < 0:
			continue
		_pos.apply(move)
		if _pos.is_attacked(_pos.king_sq[color], 1 - color):
			_pos.unapply()
			continue
		var score: int = -_quiesce(-beta, -alpha, ply + 1, -(stand + delta))
		_pos.unapply()
		if _stopped:
			return best
		if score > best:
			best = score
			alpha = maxi(alpha, score)
			if alpha >= beta:
				break
	return best


func _poll() -> void:
	if Time.get_ticks_msec() >= _deadline_ms or should_stop.is_valid() and should_stop.call() == true:
		_stopped = true


## Сортировка: ход из таблицы, взятия «дешёвой берёт дорогую», убийцы, остальное.
func _ordered(moves: PackedInt32Array, tt_move: int, ply: int) -> PackedInt32Array:
	var keyed: PackedInt64Array = PackedInt64Array()
	var killer_a: int = _killers[ply * 2]
	var killer_b: int = _killers[ply * 2 + 1]
	for move: int in moves:
		var victim: int = _pos.board[(move >> 6) & 63] & 7
		var rank: int = 500
		if move == tt_move:
			rank = 0
		elif victim != 0:
			rank = 100 - victim * 10 + (_pos.board[move & 63] & 7)
		elif ((move >> 12) & 7) == ChessRules.QUEEN:
			rank = 45
		elif move == killer_a:
			rank = 150
		elif move == killer_b:
			rank = 151
		else:
			rank = 500 - _delta(move)
		keyed.append((rank << 20) | move)
	keyed.sort()
	var sorted: PackedInt32Array = PackedInt32Array()
	for value: int in keyed:
		sorted.append(value & 0xFFFFF)
	return sorted


## Изменение оценки от хода с точки зрения того, кто ходит.
func _delta(move: int) -> int:
	var from: int = move & 63
	var to: int = (move >> 6) & 63
	var piece: int = _pos.board[from]
	var captured: int = _pos.board[to]
	var promo: int = (move >> 12) & 7
	var flag: int = (move >> 15) & 3
	var placed: int = piece if promo == 0 else promo + (piece & 8)
	var change: int = _table[placed * 64 + to] - _table[piece * 64 + from]
	if captured != 0:
		change += _table[captured * 64 + to]
	elif flag == ChessRules.FLAG_EN_PASSANT:
		change += VALUE_MG[ChessRules.PAWN]
	elif flag == ChessRules.FLAG_CASTLE:
		change += 25
	return change


func _static_score() -> int:
	var total: int = 0
	for sq: int in 64:
		var piece: int = _pos.board[sq]
		if piece != 0:
			var value: int = _table[piece * 64 + sq]
			total += value if (piece >> 3) == _pos.turn else -value
	return total


## Таблица «фигура на поле» для всей глубины перебора, смешанная по стадии партии в корне.
func _build_table() -> void:
	var phase: int = 0
	for piece: int in _pos.board:
		match piece & 7:
			ChessRules.KNIGHT, ChessRules.BISHOP:
				phase += 1
			ChessRules.ROOK:
				phase += 2
			ChessRules.QUEEN:
				phase += 4
	var mg: float = clampf(float(phase) / 24.0, 0.0, 1.0)
	var middle: Array[Array] = [[], PST_PAWN, PST_KNIGHT, PST_BISHOP, PST_ROOK, PST_QUEEN, PST_KING]
	var late: Array[Array] = [[], PST_PAWN_EG, PST_KNIGHT, PST_BISHOP, PST_ROOK, PST_QUEEN, PST_KING_EG]
	_table.resize(16 * 64)
	_table.fill(0)
	for kind: int in range(1, 7):
		for sq: int in 64:
			var row: int = sq ^ 56
			var early_value: int = middle[kind][row]
			var late_value: int = late[kind][row]
			var value: int = roundi(lerpf(float(VALUE_EG[kind] + late_value), float(VALUE_MG[kind] + early_value), mg))
			_table[kind * 64 + sq] = value
			_table[(kind + 8) * 64 + (sq ^ 56)] = value

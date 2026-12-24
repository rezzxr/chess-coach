class_name ChessRules
extends RefCounted
## Полные правила FIDE: ходы, рокировка, взятие на проходе, превращение,
## шах, мат, пат, троекратное повторение, правило 50 ходов, недостаток материала, FEN и SAN.
##
## Поля нумеруются 0..63: a1 = 0, h1 = 7, a8 = 56, h8 = 63.
## Фигура = тип (1..6) + 8 для чёрных. Ход упакован в int:
## from | to << 6 | превращение << 12 | флаг << 15.

enum Outcome { ONGOING, CHECKMATE, STALEMATE, THREEFOLD, FIFTY_MOVES, INSUFFICIENT }

const WHITE: int = 0
const BLACK: int = 1

const NONE: int = 0
const PAWN: int = 1
const KNIGHT: int = 2
const BISHOP: int = 3
const ROOK: int = 4
const QUEEN: int = 5
const KING: int = 6
const BLACK_BIT: int = 8

const FLAG_NORMAL: int = 0
const FLAG_EN_PASSANT: int = 1
const FLAG_CASTLE: int = 2
const FLAG_DOUBLE: int = 3

const CASTLE_WK: int = 1
const CASTLE_WQ: int = 2
const CASTLE_BK: int = 4
const CASTLE_BQ: int = 8

const START_FEN: String = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
const PIECE_LETTERS: String = ".PNBRQK"
const PIECE_VALUES: Array[int] = [0, 100, 320, 330, 500, 900, 20000]

## Направления: 0..3 — ладейные (вверх, вниз, вправо, влево), 4..7 — слоновые.
const DIR_FILE: Array[int] = [0, 0, 1, -1, 1, -1, 1, -1]
const DIR_RANK: Array[int] = [1, -1, 0, 0, 1, 1, -1, -1]

const UNDO_STRIDE: int = 6

static var rays: Array[PackedInt32Array] = []
static var knight_targets: Array[PackedInt32Array] = []
static var king_targets: Array[PackedInt32Array] = []
## Индекс: цвет * 64 + поле. Поля, которые бьёт пешка этого цвета.
static var pawn_attacks: Array[PackedInt32Array] = []
static var _zobrist: PackedInt64Array = PackedInt64Array()
static var _z_castling: PackedInt64Array = PackedInt64Array()
static var _z_ep: PackedInt64Array = PackedInt64Array()
static var _z_turn: int = 0

var board: PackedInt32Array = PackedInt32Array()
var turn: int = WHITE
var castling: int = 0
var ep_square: int = -1
var halfmove: int = 0
var fullmove: int = 1
var king_sq: PackedInt32Array = PackedInt32Array([-1, -1])
var key: int = 0
## Ключи всех позиций партии, последняя — текущая. Нужны для повторения.
var key_history: PackedInt64Array = PackedInt64Array()
var last_error: String = ""

var _undo: PackedInt64Array = PackedInt64Array()


static func _static_init() -> void:
	_build_tables()


static func _build_tables() -> void:
	if not rays.is_empty():
		return
	for sq: int in 64:
		var file: int = sq & 7
		var rank: int = sq >> 3
		for d: int in 8:
			var ray: PackedInt32Array = PackedInt32Array()
			var f: int = file + DIR_FILE[d]
			var r: int = rank + DIR_RANK[d]
			while f >= 0 and f < 8 and r >= 0 and r < 8:
				ray.append(r * 8 + f)
				f += DIR_FILE[d]
				r += DIR_RANK[d]
			rays.append(ray)
		var jumps: PackedInt32Array = PackedInt32Array()
		for delta: Vector2i in [Vector2i(1, 2), Vector2i(2, 1), Vector2i(2, -1), Vector2i(1, -2),
				Vector2i(-1, -2), Vector2i(-2, -1), Vector2i(-2, 1), Vector2i(-1, 2)] as Array[Vector2i]:
			if _on_board(file + delta.x, rank + delta.y):
				jumps.append((rank + delta.y) * 8 + file + delta.x)
		knight_targets.append(jumps)
		var steps: PackedInt32Array = PackedInt32Array()
		for d: int in 8:
			if _on_board(file + DIR_FILE[d], rank + DIR_RANK[d]):
				steps.append((rank + DIR_RANK[d]) * 8 + file + DIR_FILE[d])
		king_targets.append(steps)
	for color: int in 2:
		var up: int = 1 if color == WHITE else -1
		for sq: int in 64:
			var hits: PackedInt32Array = PackedInt32Array()
			for df: int in [-1, 1] as Array[int]:
				if _on_board((sq & 7) + df, (sq >> 3) + up):
					hits.append(((sq >> 3) + up) * 8 + (sq & 7) + df)
			pawn_attacks.append(hits)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20_240_617
	for i: int in 16 * 64:
		_zobrist.append(_rand64(rng))
	for i: int in 16:
		_z_castling.append(_rand64(rng))
	for i: int in 8:
		_z_ep.append(_rand64(rng))
	_z_turn = _rand64(rng)


static func _rand64(rng: RandomNumberGenerator) -> int:
	return (rng.randi() << 32) ^ rng.randi()


static func _on_board(file: int, rank: int) -> bool:
	return file >= 0 and file < 8 and rank >= 0 and rank < 8


func _init(fen: String = START_FEN) -> void:
	board.resize(64)
	if not load_fen(fen):
		push_error("ChessRules: %s" % last_error)
		load_fen(START_FEN)


# --- Кодирование -----------------------------------------------------------

static func encode_move(from: int, to: int, promo: int = NONE, flag: int = FLAG_NORMAL) -> int:
	return from | (to << 6) | (promo << 12) | (flag << 15)


static func move_from(move: int) -> int:
	return move & 63


static func move_to(move: int) -> int:
	return (move >> 6) & 63


static func move_promo(move: int) -> int:
	return (move >> 12) & 7


static func move_flag(move: int) -> int:
	return (move >> 15) & 3


static func piece_type(piece: int) -> int:
	return piece & 7


static func piece_color(piece: int) -> int:
	return piece >> 3


static func square_name(sq: int) -> String:
	return "abcdefgh"[sq & 7] + str((sq >> 3) + 1)


static func square_index(text: String) -> int:
	if text.length() != 2:
		return -1
	var file: int = "abcdefgh".find(text[0])
	var rank: int = "12345678".find(text[1])
	return -1 if file < 0 or rank < 0 else rank * 8 + file


static func move_to_uci(move: int) -> String:
	var text: String = square_name(move_from(move)) + square_name(move_to(move))
	var promo: int = move_promo(move)
	return text + PIECE_LETTERS[promo].to_lower() if promo != NONE else text


func move_from_uci(text: String) -> int:
	if text.length() < 4:
		return 0
	var from: int = square_index(text.substr(0, 2))
	var to: int = square_index(text.substr(2, 2))
	if from < 0 or to < 0:
		return 0
	var promo: int = NONE
	if text.length() >= 5:
		promo = PIECE_LETTERS.find(text[4].to_upper())
	for move: int in legal_moves_from(from):
		if move_to(move) == to and move_promo(move) == promo:
			return move
	return 0


# --- FEN -------------------------------------------------------------------

## Возвращает false и заполняет last_error, если строка не описывает допустимую позицию.
func load_fen(fen: String) -> bool:
	last_error = ""
	var parts: PackedStringArray = fen.strip_edges().split(" ", false)
	if parts.size() < 2:
		return _fail("в FEN должно быть хотя бы расположение фигур и очередь хода")
	var rows: PackedStringArray = parts[0].split("/")
	if rows.size() != 8:
		return _fail("в FEN должно быть 8 горизонталей")
	var cells: PackedInt32Array = PackedInt32Array()
	cells.resize(64)
	var kings: PackedInt32Array = PackedInt32Array([-1, -1])
	for row: int in 8:
		var rank: int = 7 - row
		var file: int = 0
		for ch: String in rows[row]:
			if ch >= "1" and ch <= "8":
				file += ch.to_int()
				continue
			var kind: int = PIECE_LETTERS.find(ch.to_upper())
			if kind <= 0 or file > 7:
				return _fail("ошибка в горизонтали %d" % (rank + 1))
			var color: int = WHITE if ch == ch.to_upper() else BLACK
			var sq: int = rank * 8 + file
			if kind == PAWN and (rank == 0 or rank == 7):
				return _fail("пешка не может стоять на крайней горизонтали")
			if kind == KING:
				if kings[color] >= 0:
					return _fail("два короля одного цвета")
				kings[color] = sq
			cells[sq] = kind + color * BLACK_BIT
			file += 1
		if file != 8:
			return _fail("в горизонтали %d не 8 полей" % (rank + 1))
	if kings[WHITE] < 0 or kings[BLACK] < 0:
		return _fail("на доске нужны оба короля")
	if parts[1] != "w" and parts[1] != "b":
		return _fail("очередь хода — только w или b")

	board = cells
	king_sq = kings
	turn = WHITE if parts[1] == "w" else BLACK
	castling = 0
	if parts.size() > 2:
		castling |= CASTLE_WK if parts[2].contains("K") and _can_castle_from(4, 7, WHITE) else 0
		castling |= CASTLE_WQ if parts[2].contains("Q") and _can_castle_from(4, 0, WHITE) else 0
		castling |= CASTLE_BK if parts[2].contains("k") and _can_castle_from(60, 63, BLACK) else 0
		castling |= CASTLE_BQ if parts[2].contains("q") and _can_castle_from(60, 56, BLACK) else 0
	ep_square = square_index(parts[3]) if parts.size() > 3 else -1
	if ep_square >= 0:
		var want_rank: int = 5 if turn == WHITE else 2
		var pawn_at: int = ep_square + (-8 if turn == WHITE else 8)
		if (ep_square >> 3) != want_rank or board[ep_square] != 0 \
				or board[pawn_at] != PAWN + (1 - turn) * BLACK_BIT:
			ep_square = -1
	halfmove = maxi(parts[4].to_int(), 0) if parts.size() > 4 else 0
	fullmove = maxi(parts[5].to_int(), 1) if parts.size() > 5 else 1
	_undo.clear()
	key = _full_key()
	key_history = PackedInt64Array([repetition_key()])
	if is_attacked(king_sq[1 - turn], turn):
		return _fail("король соперника стоит под шахом не в свою очередь хода")
	return true


func _fail(message: String) -> bool:
	last_error = message
	return false


func _can_castle_from(king_from: int, rook_from: int, color: int) -> bool:
	return board[king_from] == KING + color * BLACK_BIT and board[rook_from] == ROOK + color * BLACK_BIT


func to_fen() -> String:
	var text: String = ""
	for rank: int in range(7, -1, -1):
		var gap: int = 0
		for file: int in 8:
			var piece: int = board[rank * 8 + file]
			if piece == 0:
				gap += 1
				continue
			if gap > 0:
				text += str(gap)
				gap = 0
			var letter: String = PIECE_LETTERS[piece & 7]
			text += letter if piece < BLACK_BIT else letter.to_lower()
		if gap > 0:
			text += str(gap)
		if rank > 0:
			text += "/"
	var rights: String = ""
	rights += "K" if castling & CASTLE_WK else ""
	rights += "Q" if castling & CASTLE_WQ else ""
	rights += "k" if castling & CASTLE_BK else ""
	rights += "q" if castling & CASTLE_BQ else ""
	return "%s %s %s %s %d %d" % [text, "w" if turn == WHITE else "b", rights if rights != "" else "-",
			square_name(ep_square) if ep_square >= 0 else "-", halfmove, fullmove]


func clone() -> ChessRules:
	var copy: ChessRules = ChessRules.new()
	copy.board = board.duplicate()
	copy.turn = turn
	copy.castling = castling
	copy.ep_square = ep_square
	copy.halfmove = halfmove
	copy.fullmove = fullmove
	copy.king_sq = king_sq.duplicate()
	copy.key = key
	copy.key_history = key_history.duplicate()
	copy._undo = _undo.duplicate()
	return copy


## Та же расстановка, но ход передан сопернику. null, если это невозможно (стоит шах).
func null_move_clone() -> ChessRules:
	if in_check(turn):
		return null
	var copy: ChessRules = clone()
	copy.turn = 1 - turn
	copy.ep_square = -1
	copy.key = copy._full_key()
	copy.key_history = PackedInt64Array([copy.key])
	copy._undo.clear()
	return copy


func _full_key() -> int:
	var value: int = 0
	for sq: int in 64:
		if board[sq] != 0:
			value ^= _zobrist[board[sq] * 64 + sq]
	value ^= _z_castling[castling]
	if turn == BLACK:
		value ^= _z_turn
	return value


## Ключ для правила повторения: поле «на проходе» учитывается, только если взятие реально возможно.
func repetition_key() -> int:
	if ep_square >= 0 and _ep_capture_is_legal():
		return key ^ _z_ep[ep_square & 7]
	return key


func _ep_capture_is_legal() -> bool:
	for from: int in pawn_attacks[(1 - turn) * 64 + ep_square]:
		if board[from] == PAWN + turn * BLACK_BIT:
			if is_legal(encode_move(from, ep_square, NONE, FLAG_EN_PASSANT)):
				return true
	return false


# --- Атаки -----------------------------------------------------------------

func is_attacked(sq: int, by: int) -> bool:
	var bit: int = by * BLACK_BIT
	for from: int in knight_targets[sq]:
		if board[from] == KNIGHT + bit:
			return true
	for from: int in pawn_attacks[(1 - by) * 64 + sq]:
		if board[from] == PAWN + bit:
			return true
	var rook: int = ROOK + bit
	var bishop: int = BISHOP + bit
	var queen: int = QUEEN + bit
	var base: int = sq * 8
	for d: int in 8:
		for from: int in rays[base + d]:
			var piece: int = board[from]
			if piece == 0:
				continue
			if piece == queen or piece == (rook if d < 4 else bishop):
				return true
			break
	for from: int in king_targets[sq]:
		if board[from] == KING + bit:
			return true
	return false


## Все поля, с которых фигуры цвета by бьют поле sq (без учёта связок).
func attackers_of(sq: int, by: int) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	var bit: int = by * BLACK_BIT
	for from: int in pawn_attacks[(1 - by) * 64 + sq]:
		if board[from] == PAWN + bit:
			found.append(from)
	for from: int in knight_targets[sq]:
		if board[from] == KNIGHT + bit:
			found.append(from)
	for d: int in 8:
		for from: int in rays[sq * 8 + d]:
			var piece: int = board[from]
			if piece == 0:
				continue
			if piece == QUEEN + bit or piece == (ROOK if d < 4 else BISHOP) + bit:
				found.append(from)
			break
	for from: int in king_targets[sq]:
		if board[from] == KING + bit:
			found.append(from)
	return found


## Все поля, которые бьёт фигура, стоящая на sq.
func attacks_from(sq: int) -> PackedInt32Array:
	var piece: int = board[sq]
	match piece & 7:
		PAWN:
			return pawn_attacks[(piece >> 3) * 64 + sq]
		KNIGHT:
			return knight_targets[sq]
		KING:
			return king_targets[sq]
		BISHOP, ROOK, QUEEN:
			var kind: int = piece & 7
			var hits: PackedInt32Array = PackedInt32Array()
			for d: int in range(4 if kind == BISHOP else 0, 4 if kind == ROOK else 8):
				for to: int in rays[sq * 8 + d]:
					hits.append(to)
					if board[to] != 0:
						break
			return hits
	return PackedInt32Array()


func in_check(color: int) -> bool:
	return is_attacked(king_sq[color], 1 - color)


# --- Генерация ходов -------------------------------------------------------

func pseudo_moves(captures_only: bool = false, only_from: int = -1) -> PackedInt32Array:
	var moves: PackedInt32Array = PackedInt32Array()
	var own_bit: int = turn * BLACK_BIT
	var first: int = 0 if only_from < 0 else only_from
	var last: int = 64 if only_from < 0 else only_from + 1
	for sq: int in range(first, last):
		var piece: int = board[sq]
		if piece == 0 or (piece & BLACK_BIT) != own_bit:
			continue
		var kind: int = piece & 7
		if kind == PAWN:
			_pawn_moves(sq, captures_only, moves)
		elif kind == KNIGHT or kind == KING:
			for to: int in (knight_targets[sq] if kind == KNIGHT else king_targets[sq]):
				var target: int = board[to]
				if target == 0:
					if not captures_only:
						moves.append(sq | (to << 6))
				elif (target & BLACK_BIT) != own_bit:
					moves.append(sq | (to << 6))
			if kind == KING and not captures_only and castling != 0:
				_castle_moves(sq, moves)
		else:
			for d: int in range(4 if kind == BISHOP else 0, 4 if kind == ROOK else 8):
				for to: int in rays[sq * 8 + d]:
					var target: int = board[to]
					if target == 0:
						if not captures_only:
							moves.append(sq | (to << 6))
						continue
					if (target & BLACK_BIT) != own_bit:
						moves.append(sq | (to << 6))
					break
	return moves


func _pawn_moves(sq: int, captures_only: bool, moves: PackedInt32Array) -> void:
	var step: int = 8 if turn == WHITE else -8
	var start_rank: int = 1 if turn == WHITE else 6
	var last_rank: int = 7 if turn == WHITE else 0
	var one: int = sq + step
	if board[one] == 0:
		if (one >> 3) == last_rank:
			_append_promotions(sq, one, moves)
		elif not captures_only:
			moves.append(sq | (one << 6))
			if (sq >> 3) == start_rank and board[one + step] == 0:
				moves.append(encode_move(sq, one + step, NONE, FLAG_DOUBLE))
	for to: int in pawn_attacks[turn * 64 + sq]:
		var target: int = board[to]
		if target != 0:
			if (target >> 3) != turn:
				if (to >> 3) == last_rank:
					_append_promotions(sq, to, moves)
				else:
					moves.append(sq | (to << 6))
		elif to == ep_square:
			moves.append(encode_move(sq, to, NONE, FLAG_EN_PASSANT))


func _append_promotions(from: int, to: int, moves: PackedInt32Array) -> void:
	for promo: int in [QUEEN, ROOK, BISHOP, KNIGHT] as Array[int]:
		moves.append(encode_move(from, to, promo))


func _castle_moves(sq: int, moves: PackedInt32Array) -> void:
	var enemy: int = 1 - turn
	var home: int = 4 if turn == WHITE else 60
	if sq != home:
		return
	var short_right: int = CASTLE_WK if turn == WHITE else CASTLE_BK
	var long_right: int = CASTLE_WQ if turn == WHITE else CASTLE_BQ
	if not (castling & (short_right | long_right)) or is_attacked(home, enemy):
		return
	if castling & short_right and board[home + 1] == 0 and board[home + 2] == 0 \
			and not is_attacked(home + 1, enemy) and not is_attacked(home + 2, enemy):
		moves.append(encode_move(home, home + 2, NONE, FLAG_CASTLE))
	if castling & long_right and board[home - 1] == 0 and board[home - 2] == 0 and board[home - 3] == 0 \
			and not is_attacked(home - 1, enemy) and not is_attacked(home - 2, enemy):
		moves.append(encode_move(home, home - 2, NONE, FLAG_CASTLE))


func is_legal(move: int) -> bool:
	var color: int = turn
	_apply(move)
	var ok: bool = not is_attacked(king_sq[color], 1 - color)
	_revert()
	return ok


func legal_moves() -> PackedInt32Array:
	return _filter_legal(pseudo_moves())


func legal_moves_from(sq: int) -> PackedInt32Array:
	return _filter_legal(pseudo_moves(false, sq))


func _filter_legal(candidates: PackedInt32Array) -> PackedInt32Array:
	var moves: PackedInt32Array = PackedInt32Array()
	for move: int in candidates:
		if is_legal(move):
			moves.append(move)
	return moves


func has_legal_move() -> bool:
	for move: int in pseudo_moves():
		if is_legal(move):
			return true
	return false


# --- Выполнение хода -------------------------------------------------------

## Делает ход и записывает позицию в историю повторений.
func make_move(move: int) -> void:
	_apply(move)
	key_history.append(repetition_key())


func undo_move() -> void:
	if _undo.is_empty():
		return
	_revert()
	key_history.resize(key_history.size() - 1)


## Быстрый ход без истории повторений (для перебора). Парный вызов — unapply().
func apply(move: int) -> void:
	_apply(move)


func unapply() -> void:
	_revert()


func _apply(move: int) -> void:
	var from: int = move & 63
	var to: int = (move >> 6) & 63
	var promo: int = (move >> 12) & 7
	var flag: int = (move >> 15) & 3
	var piece: int = board[from]
	var captured: int = board[to]
	var color_bit: int = turn * BLACK_BIT
	if flag == FLAG_EN_PASSANT:
		captured = PAWN + (BLACK_BIT - color_bit)

	_undo.append(move)
	_undo.append(captured)
	_undo.append(castling)
	_undo.append(ep_square)
	_undo.append(halfmove)
	_undo.append(key)

	var new_key: int = key ^ _z_turn ^ _zobrist[piece * 64 + from]
	if captured != 0:
		var victim_sq: int = to
		if flag == FLAG_EN_PASSANT:
			victim_sq = to - 8 if turn == WHITE else to + 8
			board[victim_sq] = 0
		new_key ^= _zobrist[captured * 64 + victim_sq]
	var placed: int = piece if promo == NONE else promo + color_bit
	board[from] = 0
	board[to] = placed
	new_key ^= _zobrist[placed * 64 + to]

	if flag == FLAG_CASTLE:
		var rook_from: int = to + 1 if to > from else to - 2
		var rook_to: int = to - 1 if to > from else to + 1
		var rook: int = board[rook_from]
		board[rook_from] = 0
		board[rook_to] = rook
		new_key ^= _zobrist[rook * 64 + rook_from] ^ _zobrist[rook * 64 + rook_to]

	if (piece & 7) == KING:
		king_sq[turn] = to
	if castling != 0:
		var rights: int = castling & _rights_mask(from) & _rights_mask(to)
		if rights != castling:
			new_key ^= _z_castling[castling] ^ _z_castling[rights]
			castling = rights
	ep_square = (from + to) >> 1 if flag == FLAG_DOUBLE else -1
	halfmove = 0 if captured != 0 or (piece & 7) == PAWN else halfmove + 1
	if turn == BLACK:
		fullmove += 1
	turn = 1 - turn
	key = new_key


static func _rights_mask(sq: int) -> int:
	match sq:
		0:
			return 15 ^ CASTLE_WQ
		4:
			return 15 ^ (CASTLE_WK | CASTLE_WQ)
		7:
			return 15 ^ CASTLE_WK
		56:
			return 15 ^ CASTLE_BQ
		60:
			return 15 ^ (CASTLE_BK | CASTLE_BQ)
		63:
			return 15 ^ CASTLE_BK
	return 15


func _revert() -> void:
	var base: int = _undo.size() - UNDO_STRIDE
	var move: int = _undo[base]
	var captured: int = _undo[base + 1]
	castling = _undo[base + 2]
	ep_square = _undo[base + 3]
	halfmove = _undo[base + 4]
	key = _undo[base + 5]
	_undo.resize(base)

	turn = 1 - turn
	if turn == BLACK:
		fullmove -= 1
	var from: int = move & 63
	var to: int = (move >> 6) & 63
	var flag: int = (move >> 15) & 3
	var piece: int = board[to]
	if ((move >> 12) & 7) != NONE:
		piece = PAWN + turn * BLACK_BIT
	board[from] = piece
	board[to] = captured
	if flag == FLAG_EN_PASSANT:
		board[to] = 0
		board[to - 8 if turn == WHITE else to + 8] = captured
	elif flag == FLAG_CASTLE:
		var rook_from: int = to + 1 if to > from else to - 2
		var rook_to: int = to - 1 if to > from else to + 1
		board[rook_from] = board[rook_to]
		board[rook_to] = 0
	if (piece & 7) == KING:
		king_sq[turn] = from


## Ход пустым: только для перебора. Парный вызов — unapply_null().
func apply_null() -> void:
	_undo.append(0)
	_undo.append(0)
	_undo.append(castling)
	_undo.append(ep_square)
	_undo.append(halfmove)
	_undo.append(key)
	ep_square = -1
	key ^= _z_turn
	turn = 1 - turn


func unapply_null() -> void:
	var base: int = _undo.size() - UNDO_STRIDE
	ep_square = _undo[base + 3]
	halfmove = _undo[base + 4]
	key = _undo[base + 5]
	_undo.resize(base)
	turn = 1 - turn


func ply_count() -> int:
	return _undo.size() / UNDO_STRIDE


func last_move() -> int:
	return _undo[_undo.size() - UNDO_STRIDE] if not _undo.is_empty() else 0


func last_move_was_capture() -> bool:
	return last_captured() != 0


## Фигура, взятая последним ходом, или 0.
func last_captured() -> int:
	return _undo[_undo.size() - UNDO_STRIDE + 1] if not _undo.is_empty() else 0


# --- Завершение партии -----------------------------------------------------

func outcome() -> Outcome:
	if not has_legal_move():
		return Outcome.CHECKMATE if in_check(turn) else Outcome.STALEMATE
	if is_insufficient_material():
		return Outcome.INSUFFICIENT
	if halfmove >= 100:
		return Outcome.FIFTY_MOVES
	if repetition_count() >= 3:
		return Outcome.THREEFOLD
	return Outcome.ONGOING


func repetition_count() -> int:
	if key_history.is_empty():
		return 0
	return key_history.count(key_history[key_history.size() - 1])


## Мёртвая позиция: король против короля, лишняя лёгкая фигура
## или только слоны, стоящие на полях одного цвета.
func is_insufficient_material() -> bool:
	var knights: int = 0
	var bishops_light: int = 0
	var bishops_dark: int = 0
	for sq: int in 64:
		match board[sq] & 7:
			PAWN, ROOK, QUEEN:
				return false
			KNIGHT:
				knights += 1
			BISHOP:
				if is_light_square(sq):
					bishops_light += 1
				else:
					bishops_dark += 1
	if knights == 0:
		return bishops_light == 0 or bishops_dark == 0
	return knights == 1 and bishops_light + bishops_dark == 0


static func is_light_square(sq: int) -> bool:
	return (((sq & 7) + (sq >> 3)) & 1) == 1


# --- Размены (статическая оценка) ------------------------------------------

## Что получает делающий ход после всех разменов на поле назначения, в сантипешках.
func see(move: int) -> int:
	var from: int = move_from(move)
	var to: int = move_to(move)
	var mover: int = board[from]
	var gain: int = PIECE_VALUES[board[to] & 7]
	if move_flag(move) == FLAG_EN_PASSANT:
		gain = PIECE_VALUES[PAWN]
	var on_square: int = PIECE_VALUES[mover & 7]
	var promo: int = move_promo(move)
	if promo != NONE:
		gain += PIECE_VALUES[promo] - PIECE_VALUES[PAWN]
		on_square = PIECE_VALUES[promo]
	var saved: PackedInt32Array = board.duplicate()
	board[from] = 0
	board[to] = mover
	if move_flag(move) == FLAG_EN_PASSANT:
		board[to - 8 if (mover >> 3) == WHITE else to + 8] = 0
	var result: int = gain - _swap(to, 1 - (mover >> 3), on_square)
	board = saved
	return result


func _swap(sq: int, side: int, on_square: int) -> int:
	var best_from: int = -1
	var best_value: int = 1_000_000
	for from: int in attackers_of(sq, side):
		var value: int = PIECE_VALUES[board[from] & 7]
		if value < best_value:
			best_value = value
			best_from = from
	if best_from < 0:
		return 0
	var piece: int = board[best_from]
	if (piece & 7) == KING and not attackers_of(sq, 1 - side).is_empty():
		return 0
	board[best_from] = 0
	board[sq] = piece
	return maxi(0, on_square - _swap(sq, 1 - side, best_value))


## Сколько сантипешек выигрывает сторона by, если первой побьёт фигуру на sq. 0 — фигура в порядке.
func capture_gain(sq: int, by: int) -> int:
	var target: int = board[sq]
	if target == 0 or (target >> 3) == by or (target & 7) == KING:
		return 0
	var best: int = 0
	for from: int in attackers_of(sq, by):
		if not _piece_may_reach(from, sq, by):
			continue
		var move: int = encode_move(from, sq)
		if (board[from] & 7) == PAWN and ((sq >> 3) == 7 or (sq >> 3) == 0):
			move = encode_move(from, sq, QUEEN)
		best = maxi(best, see(move))
	return best


## Не открывает ли взятие с from на to своего короля (учёт связок независимо от очереди хода).
func _piece_may_reach(from: int, to: int, color: int) -> bool:
	var moved: int = board[from]
	var taken: int = board[to]
	board[from] = 0
	board[to] = moved
	var king: int = to if (moved & 7) == KING else king_sq[color]
	var safe: bool = not is_attacked(king, 1 - color)
	board[from] = moved
	board[to] = taken
	return safe


## Фигуры цвета color, которые соперник может выиграть: поле -> выигрыш в сантипешках.
func hanging_pieces(color: int) -> Dictionary[int, int]:
	var found: Dictionary[int, int] = {}
	for sq: int in 64:
		var piece: int = board[sq]
		if piece == 0 or (piece >> 3) != color:
			continue
		var gain: int = capture_gain(sq, 1 - color)
		if gain > 0:
			found[sq] = gain
	return found


func material(color: int) -> int:
	var total: int = 0
	for piece: int in board:
		if piece != 0 and (piece >> 3) == color and (piece & 7) != KING:
			total += PIECE_VALUES[piece & 7]
	return total


func pieces_of(color: int, kind: int) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	var wanted: int = kind + color * BLACK_BIT
	for sq: int in 64:
		if board[sq] == wanted:
			found.append(sq)
	return found


# --- SAN -------------------------------------------------------------------

func move_to_san(move: int) -> String:
	var from: int = move_from(move)
	var to: int = move_to(move)
	var kind: int = board[from] & 7
	var text: String = ""
	if move_flag(move) == FLAG_CASTLE:
		text = "O-O" if to > from else "O-O-O"
	else:
		var takes: bool = board[to] != 0 or move_flag(move) == FLAG_EN_PASSANT
		if kind == PAWN:
			text = "abcdefgh"[from & 7] if takes else ""
		else:
			text = PIECE_LETTERS[kind] + _disambiguation(move, kind)
		text += ("x" if takes else "") + square_name(to)
		if move_promo(move) != NONE:
			text += "=" + PIECE_LETTERS[move_promo(move)]
	_apply(move)
	if in_check(turn):
		text += "+" if has_legal_move() else "#"
	_revert()
	return text


func _disambiguation(move: int, kind: int) -> String:
	var from: int = move_from(move)
	var same_file: bool = false
	var same_rank: bool = false
	var rivals: bool = false
	for other: int in legal_moves():
		var other_from: int = move_from(other)
		if other_from == from or move_to(other) != move_to(move) or (board[other_from] & 7) != kind:
			continue
		rivals = true
		same_file = same_file or (other_from & 7) == (from & 7)
		same_rank = same_rank or (other_from >> 3) == (from >> 3)
	if not rivals:
		return ""
	if not same_file:
		return "abcdefgh"[from & 7]
	if not same_rank:
		return str((from >> 3) + 1)
	return square_name(from)


## Ищет легальный ход по записи SAN (Nf3, exd5, O-O, e8=Q+). 0, если такого хода нет.
func move_from_san(san: String) -> int:
	var clean: String = san.replace("+", "").replace("#", "").replace("!", "").replace("?", "")
	for move: int in legal_moves():
		var text: String = move_to_san(move).replace("+", "").replace("#", "")
		if text == clean:
			return move
	return 0


## Число листьев дерева ходов: эталонная проверка генератора.
func perft(depth: int) -> int:
	if depth == 0:
		return 1
	var nodes: int = 0
	var color: int = turn
	for move: int in pseudo_moves():
		_apply(move)
		if not is_attacked(king_sq[color], 1 - color):
			nodes += perft(depth - 1)
		_revert()
	return nodes

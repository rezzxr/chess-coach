class_name PremoveQueue
extends RefCounted
## Очередь предварительных ходов. Пока соперник думает, ход проверяется только по тому, как ходит фигура:
## поля могут освободиться. По полным правилам он проверяется в свой черёд, в take_next().

const LIMIT: int = 3

## Элемент: x — откуда, y — куда, z — фигура превращения или 0.
var items: Array[Vector3i] = []


func is_empty() -> bool:
	return items.is_empty()


func is_full() -> bool:
	return items.size() >= LIMIT


func clear() -> void:
	items.clear()


func add(from: int, to: int, promo: int = ChessRules.NONE) -> bool:
	if is_full():
		return false
	items.append(Vector3i(from, to, promo))
	return true


## Все поля очереди — для подсветки.
func squares() -> PackedInt32Array:
	var list: PackedInt32Array = PackedInt32Array()
	for item: Vector3i in items:
		list.append(item.x)
		list.append(item.y)
	return list


## Расстановка, какой она станет, если все премувы очереди сыграют.
func planned_board(rules: ChessRules, color: int) -> PackedInt32Array:
	var board: PackedInt32Array = rules.board.duplicate()
	for item: Vector3i in items:
		var piece: int = board[item.x]
		if piece == 0 or (piece >> 3) != color:
			continue
		board[item.x] = 0
		board[item.y] = item.z + color * ChessRules.BLACK_BIT if item.z != 0 else piece
		if (piece & 7) == ChessRules.KING and absi(item.x - item.y) == 2:
			var corner: int = item.y + 1 if item.y > item.x else item.y - 2
			var beside: int = (item.x + item.y) / 2
			if board[corner] == ChessRules.ROOK + color * ChessRules.BLACK_BIT:
				board[corner] = 0
				board[beside] = ChessRules.ROOK + color * ChessRules.BLACK_BIT
	return board


## Нужна ли фигура превращения: пешка идёт на последнюю горизонталь.
static func promotes(board: PackedInt32Array, from: int, to: int) -> bool:
	return (board[from] & 7) == ChessRules.PAWN and (to >> 3) in [0, 7]


## Куда фигура может пойти по своей геометрии. Своя фигура на поле — тоже цель: её могут съесть, и ход станет взятием.
static func targets(rules: ChessRules, board: PackedInt32Array, from: int, color: int) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	var piece: int = board[from]
	if piece == 0 or (piece >> 3) != color:
		return found
	var kind: int = piece & 7
	for to: int in 64:
		var files: int = absi((to & 7) - (from & 7))
		var ranks: int = absi((to >> 3) - (from >> 3))
		if to == from:
			continue
		var fits: bool = false
		match kind:
			ChessRules.PAWN:
				var forward: int = ((to >> 3) - (from >> 3)) * (1 if color == ChessRules.WHITE else -1)
				var home: int = 1 if color == ChessRules.WHITE else 6
				fits = forward == 1 and files <= 1 or forward == 2 and files == 0 and (from >> 3) == home
			ChessRules.KNIGHT:
				fits = files * ranks == 2
			ChessRules.BISHOP:
				fits = files == ranks
			ChessRules.ROOK:
				fits = files == 0 or ranks == 0
			ChessRules.QUEEN:
				fits = files == ranks or files == 0 or ranks == 0
			ChessRules.KING:
				fits = maxi(files, ranks) == 1 or ranks == 0 and files == 2 and _may_castle(rules, from, to, color)
		if fits:
			found.append(to)
	return found


static func _may_castle(rules: ChessRules, from: int, to: int, color: int) -> bool:
	if from != (4 if color == ChessRules.WHITE else 60):
		return false
	var right: int = ChessRules.CASTLE_WK if to > from else ChessRules.CASTLE_WQ
	return (rules.castling & (right << (0 if color == ChessRules.WHITE else 2))) != 0


## Достаёт первый премув, если он законен в этой позиции. Иначе очередь сбрасывается и возвращается 0.
func take_next(rules: ChessRules) -> int:
	if items.is_empty():
		return 0
	var item: Vector3i = items.pop_front()
	for move: int in rules.legal_moves_from(item.x):
		if ChessRules.move_to(move) != item.y:
			continue
		var promo: int = ChessRules.move_promo(move)
		if promo == 0 or promo == (item.z if item.z != 0 else ChessRules.QUEEN):
			return move
	items.clear()
	return 0

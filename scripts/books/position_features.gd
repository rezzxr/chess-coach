class_name PositionFeatures
extends RefCounted
## Измеримые признаки позиции: пешки, линии, форпосты, подвижность, король, развитие.
## Только факты, без текста: слова подбирает BookKnowledge.

enum Phase { OPENING, MIDDLEGAME, ENDGAME }

const CENTER: Array[int] = [27, 28, 35, 36]
const ENDGAME_MATERIAL: int = 2600
const MINOR_HOMES: Array[int] = [1, 2, 5, 6]


static func rel_rank(sq: int, color: int) -> int:
	return sq >> 3 if color == ChessRules.WHITE else 7 - (sq >> 3)


static func distance(a: int, b: int) -> int:
	return maxi(absi((a & 7) - (b & 7)), absi((a >> 3) - (b >> 3)))


static func forward(color: int) -> int:
	return 8 if color == ChessRules.WHITE else -8


static func piece_material(pos: ChessRules, color: int) -> int:
	var total: int = 0
	for piece: int in pos.board:
		var kind: int = piece & 7
		if kind > ChessRules.PAWN and kind < ChessRules.KING and (piece >> 3) == color:
			total += ChessRules.PIECE_VALUES[kind]
	return total


static func phase_of(pos: ChessRules) -> Phase:
	if piece_material(pos, 0) + piece_material(pos, 1) <= ENDGAME_MATERIAL:
		return Phase.ENDGAME
	if pos.fullmove <= 8 or pos.fullmove <= 13 and undeveloped_minors(pos, 0).size() + undeveloped_minors(pos, 1).size() >= 2:
		return Phase.OPENING
	return Phase.MIDDLEGAME


static func undeveloped_minors(pos: ChessRules, color: int) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	for file: int in MINOR_HOMES:
		var sq: int = file if color == ChessRules.WHITE else 56 + file
		var expected: int = ChessRules.KNIGHT if file == 1 or file == 6 else ChessRules.BISHOP
		if pos.board[sq] == expected + color * ChessRules.BLACK_BIT:
			found.append(sq)
	return found


# --- Пешки -----------------------------------------------------------------

static func pawns_per_file(pos: ChessRules, color: int) -> PackedInt32Array:
	var files: PackedInt32Array = PackedInt32Array()
	files.resize(8)
	for sq: int in pos.pieces_of(color, ChessRules.PAWN):
		files[sq & 7] += 1
	return files


static func isolated_pawns(pos: ChessRules, color: int) -> PackedInt32Array:
	var files: PackedInt32Array = pawns_per_file(pos, color)
	var found: PackedInt32Array = PackedInt32Array()
	for sq: int in pos.pieces_of(color, ChessRules.PAWN):
		var file: int = sq & 7
		if (file == 0 or files[file - 1] == 0) and (file == 7 or files[file + 1] == 0):
			found.append(sq)
	return found


static func doubled_files(pos: ChessRules, color: int) -> PackedInt32Array:
	var files: PackedInt32Array = pawns_per_file(pos, color)
	var found: PackedInt32Array = PackedInt32Array()
	for file: int in 8:
		if files[file] >= 2:
			found.append(file)
	return found


static func is_passed(pos: ChessRules, sq: int, color: int) -> bool:
	var rank: int = rel_rank(sq, color)
	for enemy: int in pos.pieces_of(1 - color, ChessRules.PAWN):
		if absi((enemy & 7) - (sq & 7)) <= 1 and rel_rank(enemy, color) > rank:
			return false
	var ahead: int = sq + forward(color)
	while ahead >= 0 and ahead < 64:
		if pos.board[ahead] == ChessRules.PAWN + color * ChessRules.BLACK_BIT:
			return false
		ahead += forward(color)
	return true


static func passed_pawns(pos: ChessRules, color: int) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	for sq: int in pos.pieces_of(color, ChessRules.PAWN):
		if is_passed(pos, sq, color):
			found.append(sq)
	return found


## Отсталая: соседние пешки ушли вперёд, поле перед ней бьёт пешка соперника, линия полуоткрыта.
static func backward_pawns(pos: ChessRules, color: int) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	var own: PackedInt32Array = pos.pieces_of(color, ChessRules.PAWN)
	var enemy_files: PackedInt32Array = pawns_per_file(pos, 1 - color)
	for sq: int in own:
		if enemy_files[sq & 7] > 0 or rel_rank(sq, color) > 3:
			continue
		var has_neighbour: bool = false
		var can_be_supported: bool = false
		for other: int in own:
			if absi((other & 7) - (sq & 7)) == 1:
				has_neighbour = true
				if rel_rank(other, color) <= rel_rank(sq, color):
					can_be_supported = true
		if not has_neighbour or can_be_supported:
			continue
		var stop: int = sq + forward(color)
		for from: int in ChessRules.pawn_attacks[color * 64 + stop]:
			if pos.board[from] == ChessRules.PAWN + (1 - color) * ChessRules.BLACK_BIT:
				found.append(sq)
				break
	return found


## Больше ли пешек на фланге: возвращает "ферзевом", "королевском" или "".
static func majority_side(pos: ChessRules, color: int) -> String:
	var own: PackedInt32Array = pawns_per_file(pos, color)
	var enemy: PackedInt32Array = pawns_per_file(pos, 1 - color)
	var queen_side: int = own[0] + own[1] + own[2] - enemy[0] - enemy[1] - enemy[2]
	var king_side: int = own[5] + own[6] + own[7] - enemy[5] - enemy[6] - enemy[7]
	if queen_side > 0 and queen_side >= king_side:
		return "ферзевом"
	return "королевском" if king_side > 0 else ""


# --- Линии, форпосты, подвижность ------------------------------------------

static func is_open_file(pos: ChessRules, file: int) -> bool:
	return pawns_per_file(pos, 0)[file] == 0 and pawns_per_file(pos, 1)[file] == 0


static func is_half_open_file(pos: ChessRules, file: int, color: int) -> bool:
	return pawns_per_file(pos, color)[file] == 0 and pawns_per_file(pos, 1 - color)[file] > 0


## Поле, откуда пешки соперника уже не прогонят фигуру.
static func is_hole_for(pos: ChessRules, sq: int, color: int) -> bool:
	for enemy: int in pos.pieces_of(1 - color, ChessRules.PAWN):
		if absi((enemy & 7) - (sq & 7)) == 1 and rel_rank(enemy, color) > rel_rank(sq, color):
			return false
	return true


static func pawn_guards(pos: ChessRules, sq: int, color: int) -> bool:
	for from: int in ChessRules.pawn_attacks[(1 - color) * 64 + sq]:
		if pos.board[from] == ChessRules.PAWN + color * ChessRules.BLACK_BIT:
			return true
	return false


static func is_outpost(pos: ChessRules, sq: int, color: int) -> bool:
	var rank: int = rel_rank(sq, color)
	return rank >= 3 and rank <= 5 and (sq & 7) >= 1 and (sq & 7) <= 6 \
			and is_hole_for(pos, sq, color) and pawn_guards(pos, sq, color)


## Поля, куда фигура может пойти, не попав под пешку и на свою фигуру.
static func safe_mobility(pos: ChessRules, sq: int) -> int:
	var color: int = pos.board[sq] >> 3
	var count: int = 0
	for to: int in pos.attacks_from(sq):
		var target: int = pos.board[to]
		if target != 0 and (target >> 3) == color:
			continue
		if not pawn_guards(pos, to, 1 - color):
			count += 1
	return count


static func total_mobility(pos: ChessRules, color: int) -> int:
	var total: int = 0
	for sq: int in 64:
		var piece: int = pos.board[sq]
		var kind: int = piece & 7
		if piece != 0 and (piece >> 3) == color and kind >= ChessRules.KNIGHT and kind <= ChessRules.QUEEN:
			total += safe_mobility(pos, sq)
	return total


## Плохой слон: свои пешки в центре и рядом стоят на полях его цвета и закрывают диагонали.
static func is_bad_bishop(pos: ChessRules, sq: int) -> bool:
	var color: int = pos.board[sq] >> 3
	var blockers: int = 0
	for pawn: int in pos.pieces_of(color, ChessRules.PAWN):
		if ChessRules.is_light_square(pawn) == ChessRules.is_light_square(sq):
			blockers += 2 if (pawn & 7) >= 2 and (pawn & 7) <= 5 and rel_rank(pawn, color) >= 2 else 1
	return blockers >= 6 and safe_mobility(pos, sq) <= 4


static func rooks_connected(pos: ChessRules, color: int) -> bool:
	var rooks: PackedInt32Array = pos.pieces_of(color, ChessRules.ROOK)
	if rooks.size() < 2 or rel_rank(rooks[0], color) != 0 or rel_rank(rooks[1], color) != 0:
		return false
	for sq: int in range(rooks[0] + 1, rooks[1]):
		if pos.board[sq] != 0:
			return false
	return true


## Сколько полей на половине соперника контролируют пешки и фигуры.
static func space(pos: ChessRules, color: int) -> int:
	var count: int = 0
	for sq: int in 64:
		if rel_rank(sq, color) >= 4 and pos.is_attacked(sq, color):
			count += 1
	return count


# --- Король ----------------------------------------------------------------

static func has_castled_shape(pos: ChessRules, color: int) -> bool:
	var king: int = pos.king_sq[color]
	return rel_rank(king, color) == 0 and ((king & 7) >= 6 or (king & 7) <= 2)


static func pawn_shield(pos: ChessRules, color: int) -> int:
	var king: int = pos.king_sq[color]
	var count: int = 0
	for pawn: int in pos.pieces_of(color, ChessRules.PAWN):
		var ahead: int = rel_rank(pawn, color) - rel_rank(king, color)
		if absi((pawn & 7) - (king & 7)) <= 1 and ahead >= 1 and ahead <= 2:
			count += 1
	return count


## Король заперт на последней горизонтали своими пешками, а у соперника есть ладья или ферзь.
static func back_rank_weak(pos: ChessRules, color: int) -> bool:
	var king: int = pos.king_sq[color]
	if rel_rank(king, color) != 0:
		return false
	if pos.pieces_of(1 - color, ChessRules.ROOK).is_empty() and pos.pieces_of(1 - color, ChessRules.QUEEN).is_empty():
		return false
	for to: int in ChessRules.king_targets[king]:
		if rel_rank(to, color) == 1:
			var piece: int = pos.board[to]
			if (piece == 0 or (piece >> 3) != color) and not pos.is_attacked(to, 1 - color):
				return false
	for sq: int in pos.pieces_of(color, ChessRules.ROOK):
		if rel_rank(sq, color) == 0:
			return false
	return true


static func center_distance(sq: int) -> int:
	var best: int = 9
	for center: int in CENTER:
		best = mini(best, distance(sq, center))
	return best


# --- Эндшпиль --------------------------------------------------------------

static func only_pawns_left(pos: ChessRules) -> bool:
	return piece_material(pos, 0) == 0 and piece_material(pos, 1) == 0


static func promotion_square(sq: int, color: int) -> int:
	return (56 if color == ChessRules.WHITE else 0) + (sq & 7)


## Правило квадрата: успевает ли король соперника догнать проходную.
static func king_catches_pawn(pos: ChessRules, pawn: int, color: int) -> bool:
	var steps: int = 7 - rel_rank(pawn, color)
	if rel_rank(pawn, color) == 1:
		steps -= 1
	var king_steps: int = distance(pos.king_sq[1 - color], promotion_square(pawn, color))
	if pos.turn == 1 - color:
		king_steps -= 1
	return king_steps <= steps


## Кто владеет оппозицией: 0, 1 или -1, если короли не противостоят.
static func opposition_owner(pos: ChessRules) -> int:
	var white: int = pos.king_sq[0]
	var black: int = pos.king_sq[1]
	var df: int = absi((white & 7) - (black & 7))
	var dr: int = absi((white >> 3) - (black >> 3))
	if df == 0 and dr == 2 or dr == 0 and df == 2 or df == 2 and dr == 2:
		return 1 - pos.turn
	return -1


## Ключевые поля пешки: король на любом из них проводит её при любой игре соперника.
static func key_squares(pawn: int, color: int) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	var file: int = pawn & 7
	var rank: int = rel_rank(pawn, color)
	if file == 0 or file == 7:
		var near: int = 1 if file == 0 else 6
		for r: int in [6, 7] as Array[int]:
			found.append((r if color == 0 else 7 - r) * 8 + near)
		return found
	var ranks: PackedInt32Array = PackedInt32Array([rank + 2]) if rank <= 3 else PackedInt32Array([rank + 1, rank + 2])
	for r: int in ranks:
		if r > 7:
			continue
		for f: int in range(maxi(file - 1, 0), mini(file + 1, 7) + 1):
			found.append((r if color == 0 else 7 - r) * 8 + f)
	return found


## Один слон не того цвета и крайняя пешка: король соперника в углу держит ничью.
static func is_wrong_bishop(pos: ChessRules, color: int) -> bool:
	var pawns: PackedInt32Array = pos.pieces_of(color, ChessRules.PAWN)
	var bishops: PackedInt32Array = pos.pieces_of(color, ChessRules.BISHOP)
	if pawns.is_empty() or bishops.size() != 1 or piece_material(pos, color) != ChessRules.PIECE_VALUES[ChessRules.BISHOP]:
		return false
	var file: int = pawns[0] & 7
	if file != 0 and file != 7:
		return false
	for pawn: int in pawns:
		if (pawn & 7) != file:
			return false
	var corner: int = promotion_square(pawns[0], color)
	return ChessRules.is_light_square(corner) != ChessRules.is_light_square(bishops[0]) \
			and distance(pos.king_sq[1 - color], corner) <= 1


static func opposite_bishops(pos: ChessRules) -> bool:
	var white: PackedInt32Array = pos.pieces_of(0, ChessRules.BISHOP)
	var black: PackedInt32Array = pos.pieces_of(1, ChessRules.BISHOP)
	return white.size() == 1 and black.size() == 1 \
			and ChessRules.is_light_square(white[0]) != ChessRules.is_light_square(black[0]) \
			and piece_material(pos, 0) == 330 and piece_material(pos, 1) == 330


## Ладейный эндшпиль с пешкой: защитник держит шестую горизонталь ладьёй, король перед пешкой.
static func is_third_rank_defence(pos: ChessRules, defender: int) -> bool:
	var attacker: int = 1 - defender
	var pawns: PackedInt32Array = pos.pieces_of(attacker, ChessRules.PAWN)
	if pawns.size() != 1 or not pos.pieces_of(defender, ChessRules.PAWN).is_empty() \
			or piece_material(pos, 0) != 500 or piece_material(pos, 1) != 500:
		return false
	var rook: int = pos.pieces_of(defender, ChessRules.ROOK)[0]
	var king: int = pos.king_sq[defender]
	return rel_rank(pawns[0], attacker) <= 4 and rel_rank(rook, attacker) == 5 \
			and rel_rank(king, attacker) >= 6 and absi((king & 7) - (pawns[0] & 7)) <= 1 \
			and rel_rank(pos.king_sq[attacker], attacker) <= 4

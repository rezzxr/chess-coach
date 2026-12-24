class_name RuText
extends RefCounted
## Русские слова для фигур и ходов: падежи, род, «твой» и «мой».
## Тренер rezzxr сам играет за соперника, поэтому его фигуры — «мои», фигуры ученика — «твои».

enum Case { NOM, ACC, GEN, INS, DAT }

## Индекс: тип фигуры, затем падеж.
const PIECES: Array[Array] = [
	["", "", "", "", ""],
	["пешка", "пешку", "пешки", "пешкой", "пешке"],
	["конь", "коня", "коня", "конём", "коню"],
	["слон", "слона", "слона", "слоном", "слону"],
	["ладья", "ладью", "ладьи", "ладьёй", "ладье"],
	["ферзь", "ферзя", "ферзя", "ферзём", "ферзю"],
	["король", "короля", "короля", "королём", "королю"],
]
const YOURS_M: Array[String] = ["твой", "твоего", "твоего", "твоим", "твоему"]
const YOURS_F: Array[String] = ["твоя", "твою", "твоей", "твоей", "твоей"]
const MINE_M: Array[String] = ["мой", "моего", "моего", "моим", "моему"]
const MINE_F: Array[String] = ["моя", "мою", "моей", "моей", "моей"]


static func feminine(kind: int) -> bool:
	return kind == ChessRules.PAWN or kind == ChessRules.ROOK


static func piece(kind: int, form: Case = Case.NOM) -> String:
	return PIECES[kind][form]


## «коня f3»
static func piece_at(pos: ChessRules, sq: int, form: Case = Case.NOM) -> String:
	return "%s %s" % [piece(pos.board[sq] & 7, form), ChessRules.square_name(sq)]


static func whose(kind: int, is_hero: bool, form: Case = Case.NOM) -> String:
	if is_hero:
		return YOURS_F[form] if feminine(kind) else YOURS_M[form]
	return MINE_F[form] if feminine(kind) else MINE_M[form]


## «твоего коня f3»
static func owned_at(pos: ChessRules, sq: int, hero: int, form: Case = Case.NOM) -> String:
	var kind: int = pos.board[sq] & 7
	return "%s %s" % [whose(kind, (pos.board[sq] >> 3) == hero, form), piece_at(pos, sq, form)]


## «твоего коня на c6»
static func owned_on(kind: int, sq: int, is_hero: bool, form: Case = Case.NOM) -> String:
	return "%s %s на %s" % [whose(kind, is_hero, form), piece(kind, form), ChessRules.square_name(sq)]


## Ход соперника без «мой»: «слон с b5 берёт твоего коня c6».
static func rival_move(before: ChessRules, move: int) -> String:
	return describe_move(before, move, 1 - before.turn, false).trim_prefix("мой ").trim_prefix("моя ")


static func join(items: PackedStringArray) -> String:
	if items.size() <= 1:
		return items[0] if items.size() == 1 else ""
	return ", ".join(items.slice(0, items.size() - 1)) + " и " + items[items.size() - 1]


static func plural(count: int, one: String, few: String, many: String) -> String:
	var tail: int = absi(count) % 100
	if tail >= 11 and tail <= 14:
		return many
	match tail % 10:
		1:
			return one
		2, 3, 4:
			return few
	return many


static func capitalize_first(text: String) -> String:
	return text[0].to_upper() + text.substr(1) if text != "" else text


static func file_name(sq: int) -> String:
	return "abcdefgh"[sq & 7]


## «конь прыгнул с g1 на f3». past=false — «конь прыгает с g1 на f3».
static func describe_move(before: ChessRules, move: int, hero: int, past: bool = true) -> String:
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var kind: int = before.board[from] & 7
	var is_hero: bool = (before.board[from] >> 3) == hero
	var subject: String = "%s %s" % [whose(kind, is_hero), piece(kind)]
	var from_name: String = ChessRules.square_name(from)
	var to_name: String = ChessRules.square_name(to)
	if ChessRules.move_flag(move) == ChessRules.FLAG_CASTLE:
		var side: String = "короткую" if to > from else "длинную"
		if not past:
			return "%s рокирует в %s сторону" % [subject, side]
		return "%s рокировал в %s сторону: теперь он на %s, а ладья на %s" % [subject, side, to_name,
				ChessRules.square_name(to - 1 if to > from else to + 1)]

	var text: String = ""
	var promo: int = ChessRules.move_promo(move)
	if ChessRules.move_flag(move) == ChessRules.FLAG_EN_PASSANT:
		var victim: int = to - 8 if before.turn == ChessRules.WHITE else to + 8
		text = "%s с %s %s на проходе %s и %s на %s" % [subject, from_name, "взяла" if past else "берёт",
				owned_at(before, victim, hero, Case.ACC), "встала" if past else "встаёт", to_name]
	elif before.board[to] != 0:
		var takes: String = ("взяла" if feminine(kind) else "взял") if past else "берёт"
		text = "%s с %s %s %s" % [subject, from_name, takes, owned_at(before, to, hero, Case.ACC)]
	else:
		text = "%s %s с %s на %s" % [subject, _step_verb(before, from, to, kind, past), from_name, to_name]
	if promo != ChessRules.NONE:
		text += " и %s в %s" % ["превратилась" if past else "превращается", piece(promo, Case.ACC)]
	return text


static func _step_verb(before: ChessRules, from: int, to: int, kind: int, past: bool) -> String:
	var home_rank: int = 0 if before.turn == ChessRules.WHITE else 7
	var leaves_home: bool = (from >> 3) == home_rank
	match kind:
		ChessRules.PAWN:
			return ("прошла" if absi(from - to) == 16 else "шагнула") if past else "идёт"
		ChessRules.KNIGHT:
			return "прыгнул" if past else "прыгает"
		ChessRules.BISHOP, ChessRules.QUEEN:
			if leaves_home:
				return "вышел" if past else "выходит"
			return "перешёл" if past else "переходит"
		ChessRules.ROOK:
			return "перешла" if past else "переходит"
	return "шагнул" if past else "шагает"


## Описывает до limit полуходов линии движка в настоящем времени.
static func describe_line(position: ChessRules, pv: PackedStringArray, hero: int, limit: int) -> String:
	var pos: ChessRules = position.clone()
	var parts: PackedStringArray = PackedStringArray()
	for i: int in mini(limit, pv.size()):
		var move: int = pos.move_from_uci(pv[i])
		if move == 0:
			break
		var text: String = describe_move(pos, move, hero, false)
		pos.make_move(move)
		if pos.in_check(pos.turn):
			text += " — мат" if not pos.has_legal_move() else " с шахом"
		parts.append(text)
	if parts.is_empty():
		return ""
	return "; затем ".join(parts)


## Короткая запись для списка ходов: «Конь g1–f3», «e2–e4», «Ферзь d1×h5+».
static func move_label(before: ChessRules, move: int) -> String:
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var kind: int = before.board[from] & 7
	var text: String = ""
	if ChessRules.move_flag(move) == ChessRules.FLAG_CASTLE:
		text = "Рокировка 0–0" if to > from else "Рокировка 0–0–0"
	else:
		var takes: bool = before.board[to] != 0 or ChessRules.move_flag(move) == ChessRules.FLAG_EN_PASSANT
		text = "%s%s%s" % [ChessRules.square_name(from), "×" if takes else "–", ChessRules.square_name(to)]
		if kind != ChessRules.PAWN:
			text = capitalize_first(piece(kind)) + " " + text
		if ChessRules.move_promo(move) != ChessRules.NONE:
			text += " → " + piece(ChessRules.move_promo(move))
	before.apply(move)
	if before.in_check(before.turn):
		text += "+" if before.has_legal_move() else " мат"
	before.unapply()
	return text


## «примерно пешка», «лёгкая фигура», «ладья», «ферзь» — вместо голых цифр.
static func material_words(centipawns: int) -> String:
	var value: int = absi(centipawns)
	if value < 60:
		return "меньше пешки"
	if value < 150:
		return "примерно пешка"
	if value < 260:
		return "примерно две пешки"
	if value < 430:
		return "примерно лёгкая фигура"
	if value < 700:
		return "примерно ладья"
	return "ферзь или больше"

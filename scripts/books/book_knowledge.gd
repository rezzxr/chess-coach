class_name BookKnowledge
extends RefCounted
## Локальная книжная база: дебютное дерево и детектор принципов из классических учебников.
## Здесь нет цитат: проверяются сами идеи — центр, развитие, форпосты, проходные, оппозиция.
##
## Главный вход — compare(): позиция до и после хода -> список сработавших и нарушенных принципов.

const OPENINGS_PATH: String = "res://data/openings.json"

class OpeningNode:
	extends RefCounted
	var title: String = ""
	var idea: String = ""
	## Насколько длинная именованная линия дала название: длиннее — точнее.
	var title_length: int = -1
	var next: PackedStringArray = PackedStringArray()


var hero: int = ChessRules.WHITE:
	set(value):
		hero = value
		tactics.hero = value
var tactics: TacticsDetector = TacticsDetector.new()

var _tree: Dictionary[int, OpeningNode] = {}


func _init() -> void:
	_load_openings()


# --- Дебютное дерево -------------------------------------------------------

func _load_openings() -> void:
	var resource: JSON = load(OPENINGS_PATH) as JSON
	if resource == null:
		push_error("Не найдена дебютная база %s" % OPENINGS_PATH)
		return
	var rows: Array = resource.data
	var lengths: Dictionary[String, int] = {}
	var titles: Dictionary[String, String] = {}
	var ideas: Dictionary[String, String] = {}
	for row: Dictionary in rows:
		var line: String = row["moves"]
		lengths[line] = line.split(" ").size()
		titles[line] = row["name"]
		ideas[line] = row["idea"]
	for line: String in lengths:
		var pos: ChessRules = ChessRules.new()
		var walked: String = ""
		var current: String = ""
		for uci: String in line.split(" "):
			_node(pos.repetition_key()).next.append(uci)
			pos.make_move(pos.move_from_uci(uci))
			walked = uci if walked == "" else walked + " " + uci
			if lengths.has(walked):
				current = walked
			var node: OpeningNode = _node(pos.repetition_key())
			# Участок, который принадлежит только этой линии, получает её имя сразу.
			var label: String = current
			if _count_lines_with_prefix(lengths, walked) == 1:
				label = line
			if label != "" and lengths[label] > node.title_length:
				node.title = titles[label]
				node.idea = ideas[label]
				node.title_length = lengths[label]


static func _count_lines_with_prefix(lengths: Dictionary[String, int], prefix: String) -> int:
	var count: int = 0
	for line: String in lengths:
		if line == prefix or line.begins_with(prefix + " "):
			count += 1
	return count


func _node(position_key: int) -> OpeningNode:
	if not _tree.has(position_key):
		_tree[position_key] = OpeningNode.new()
	return _tree[position_key]


func size() -> int:
	return _tree.size()


func is_book_move(before: ChessRules, move: int) -> bool:
	var node: OpeningNode = _tree.get(before.repetition_key())
	if node != null and node.next.has(ChessRules.move_to_uci(move)):
		return true
	if node == null:
		return false
	# Перестановка ходов: сам ход не записан, но позиция после него известна.
	before.apply(move)
	var known: bool = _tree.has(before.repetition_key())
	before.unapply()
	return known


## Есть ли в базе ход из этой позиции. Нет — дебют кончился.
func has_continuation(pos: ChessRules) -> bool:
	var node: OpeningNode = _tree.get(pos.repetition_key())
	return node != null and not node.next.is_empty()


func opening_title(pos: ChessRules) -> String:
	var node: OpeningNode = _tree.get(pos.repetition_key())
	return node.title if node != null else ""


func opening_idea(pos: ChessRules) -> String:
	var node: OpeningNode = _tree.get(pos.repetition_key())
	return node.idea if node != null else ""


# --- Сравнение «до» и «после» ----------------------------------------------

## Все принципы, которые сработали или нарушены этим ходом. Самые важные — первыми.
func compare(before: ChessRules, move: int, after: ChessRules, reply_pv: PackedStringArray) -> Array[Insight]:
	var found: Array[Insight] = tactics.detect(before, move, after, reply_pv)
	if after.outcome() == ChessRules.Outcome.CHECKMATE:
		return found
	var phase: PositionFeatures.Phase = PositionFeatures.phase_of(before)
	if phase == PositionFeatures.Phase.OPENING:
		_opening(before, move, after, found)
	if phase == PositionFeatures.Phase.ENDGAME:
		_endgame(before, move, after, found)
	else:
		_king_safety(before, move, after, found)
		if PositionFeatures.rooks_connected(after, before.turn) and not PositionFeatures.rooks_connected(before, before.turn):
			_add(found, &"rooks_connected", "Связь ладей",
					"ладьи увидели друг друга — развитие закончено, пора искать открытую линию", Insight.OPENING, true, 3.4)
	_back_rank(before, move, after, found)
	_pawn_structure(before, move, after, found)
	_files_and_outposts(before, move, after, found, phase)
	_activity(before, move, after, found, phase)
	_defence(before, move, after, found)
	found.sort_custom(func(a: Insight, b: Insight) -> bool: return a.weight > b.weight)
	return found


func _owned(pos: ChessRules, sq: int, form: RuText.Case = RuText.Case.NOM) -> String:
	return RuText.owned_at(pos, sq, hero, form)


func _whose_king(color: int, form: RuText.Case = RuText.Case.NOM) -> String:
	return "%s %s" % [RuText.whose(ChessRules.KING, color == hero, form), RuText.piece(ChessRules.KING, form)]


static func _add(found: Array[Insight], id: StringName, title: String, text: String, skill: StringName,
		good: bool, weight: float, squares: PackedInt32Array = PackedInt32Array()) -> void:
	found.append(Insight.create(id, title, text, skill, good, weight, squares))


# --- Дебют -----------------------------------------------------------------

func _opening(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var kind: int = before.board[from] & 7
	var takes: bool = before.board[to] != 0
	var file: int = to & 7
	var home: PackedInt32Array = PositionFeatures.undeveloped_minors(before, us)

	if ChessRules.move_flag(move) == ChessRules.FLAG_CASTLE:
		_add(found, &"castling", "Безопасность короля",
				"король ушёл из центра в укрытие, а ладья сразу подключилась к игре", Insight.OPENING, true, 5.0,
				PackedInt32Array([to]))
	elif kind == ChessRules.KING and not takes:
		var had_right: int = before.castling & (3 if us == ChessRules.WHITE else 12)
		if had_right != 0:
			_add(found, &"lost_castling", "Безопасность короля",
					"король сдвинулся и больше не сможет рокировать, он застрял в центре", Insight.OPENING, false, 5.0,
					PackedInt32Array([to]))

	if kind == ChessRules.PAWN and not takes:
		if PositionFeatures.CENTER.has(to):
			_add(found, &"center", "Борьба за центр",
					"пешка встала в центр и держит поля %s" % _attacked_names(after, to), Insight.OPENING, true, 3.2,
					after.attacks_from(to))
		elif (file == 0 or file == 7) and home.size() >= 3 and not _pawn_move_has_point(before, after, to, us):
			_add(found, &"flank_pawn", "Развитие важнее крайних пешек",
					"ход крайней пешкой не развивает фигуры, а %d %s ещё дома" % [home.size(),
						"лёгкие фигуры" if home.size() < 5 else "лёгких фигур"], Insight.OPENING, false, 2.6, home)

	if home.has(from):
		var on_rim: bool = kind == ChessRules.KNIGHT and (file == 0 or file == 7)
		if on_rim:
			_add(found, &"rim_knight", "Конь на краю",
					"конь на краю доски бьёт всего %d %s, в центре у него было бы до восьми" % [
						ChessRules.knight_targets[to].size(),
						RuText.plural(ChessRules.knight_targets[to].size(), "поле", "поля", "полей")],
					Insight.OPENING, false, 2.4, PackedInt32Array([to]))
		elif not takes or before.see(move) >= 0:
			var center_hits: PackedStringArray = PackedStringArray()
			for sq: int in after.attacks_from(to):
				if PositionFeatures.CENTER.has(sq):
					center_hits.append(ChessRules.square_name(sq))
			var tail: String = " и давит на центр: %s" % RuText.join(center_hits) if not center_hits.is_empty() else ""
			_add(found, &"development", "Развитие фигур",
					"%s в игре%s" % [RuText.piece(kind), tail], Insight.OPENING, true, 3.0, PackedInt32Array([to]))
		_check_blocked_pawn(after, to, us, found)
	elif (kind == ChessRules.KNIGHT or kind == ChessRules.BISHOP) and not takes and home.size() >= 2 \
			and before.capture_gain(from, 1 - us) == 0 and not after.in_check(1 - us) \
			and tactics._count_real_threats(after, us) <= tactics._count_real_threats(before, us) \
			and not PositionFeatures.pawn_guards(before, from, 1 - us):
		_add(found, &"same_piece_twice", "Одна фигура ходит дважды",
				"%s уже был%s в игре, а %d %s ещё не сделали ни хода" % [RuText.piece(kind),
					"а" if RuText.feminine(kind) else "", home.size(),
					RuText.plural(home.size(), "лёгкая фигура", "лёгкие фигуры", "лёгких фигур")],
				Insight.OPENING, false, 3.4, home)

	if kind == ChessRules.QUEEN and home.size() >= 3 and before.fullmove <= 9 and not takes:
		var chaser: int = _tempo_attacker(after, to, us)
		if chaser >= 0:
			_add(found, &"early_queen", "Ранний выход ферзя",
					"ферзь вышел слишком рано: ходом на %s его атакуют, и время уйдёт на отступление"
							% ChessRules.square_name(chaser),
					Insight.OPENING, false, 3.8, PackedInt32Array([to, chaser]))


static func _attacked_names(pos: ChessRules, sq: int) -> String:
	var names: PackedStringArray = PackedStringArray()
	for hit: int in pos.attacks_from(sq):
		names.append(ChessRules.square_name(hit))
	return RuText.join(names)


## Крайняя пешка ходит по делу, если прогоняет фигуру или закрывает ей поле.
static func _pawn_move_has_point(before: ChessRules, after: ChessRules, to: int, us: int) -> bool:
	for hit: int in after.attacks_from(to):
		var piece: int = before.board[hit]
		if piece != 0 and (piece >> 3) != us:
			return true
		if not before.attackers_of(hit, 1 - us).is_empty():
			return true
	return false


func _check_blocked_pawn(after: ChessRules, to: int, us: int, found: Array[Insight]) -> void:
	var behind: int = to - PositionFeatures.forward(us)
	if behind < 0 or behind > 63 or PositionFeatures.rel_rank(behind, us) != 1:
		return
	var file: int = to & 7
	if (file == 3 or file == 4) and after.board[behind] == ChessRules.PAWN + us * ChessRules.BLACK_BIT:
		_add(found, &"blocked_center_pawn", "Закрытая центральная пешка",
				"фигура встала прямо перед пешкой %s и мешает ей идти в центр" % ChessRules.square_name(behind),
				Insight.OPENING, false, 2.8, PackedInt32Array([to, behind]))


## Поле, откуда соперник следующим ходом безопасно нападёт на ферзя, или -1.
static func _tempo_attacker(pos: ChessRules, queen: int, us: int) -> int:
	for move: int in pos.legal_moves():
		var to: int = ChessRules.move_to(move)
		var kind: int = pos.board[ChessRules.move_from(move)] & 7
		if kind != ChessRules.KNIGHT and kind != ChessRules.BISHOP and kind != ChessRules.PAWN or pos.board[to] != 0:
			continue
		pos.apply(move)
		var hits: bool = pos.attacks_from(to).has(queen) and pos.capture_gain(to, us) == 0
		pos.unapply()
		if hits:
			return to
	return -1


# --- Король ----------------------------------------------------------------

func _king_safety(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var from: int = ChessRules.move_from(move)
	var kind: int = before.board[from] & 7
	var king: int = before.king_sq[us]
	var enemy_queen: bool = not after.pieces_of(1 - us, ChessRules.QUEEN).is_empty()
	if kind == ChessRules.PAWN and enemy_queen and absi((from & 7) - (king & 7)) <= 1 \
			and PositionFeatures.has_castled_shape(before, us) \
			and PositionFeatures.pawn_shield(after, us) < PositionFeatures.pawn_shield(before, us):
		_add(found, &"king_shield", "Пешечное прикрытие",
				"пешка ушла от %s, и прикрытие стало тоньше" % _whose_king(us, RuText.Case.GEN),
				Insight.POSITION, false, 3.6, PackedInt32Array([king]))
	if kind == ChessRules.PAWN and (from & 7) == 5 and PositionFeatures.rel_rank(from, us) == 1 \
			and (king & 7) == 4 and enemy_queen and before.fullmove <= 10:
		_add(found, &"f_pawn", "Слабое поле у короля",
				"пешка f открыла диагональ к королю, который ещё стоит в центре", Insight.OPENING, false, 3.0,
				PackedInt32Array([king]))
	if PositionFeatures.pawn_shield(after, 1 - us) < PositionFeatures.pawn_shield(before, 1 - us) \
			and PositionFeatures.has_castled_shape(before, 1 - us):
		_add(found, &"open_enemy_king", "Атака на короля",
				"%s потерял часть пешечного прикрытия" % _whose_king(1 - us), Insight.POSITION, true, 4.2,
				PackedInt32Array([after.king_sq[1 - us]]))


## Мат по последней горизонтали грозит и в ладейном эндшпиле, поэтому проверка идёт всегда.
func _back_rank(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var kind: int = before.board[ChessRules.move_from(move)] & 7
	var king: int = after.king_sq[us]
	if kind == ChessRules.PAWN and PositionFeatures.back_rank_weak(before, us) and not PositionFeatures.back_rank_weak(after, us):
		_add(found, &"luft", "Форточка для короля",
				"у короля появилось поле для отхода, мат по последней горизонтали больше не грозит",
				Insight.POSITION, true, 3.6, PackedInt32Array([ChessRules.move_to(move)]))
	if PositionFeatures.back_rank_weak(after, us) and not PositionFeatures.back_rank_weak(before, us):
		_add(found, &"back_rank_weakness", "Слабость последней горизонтали",
				"последняя горизонталь осталась без защиты, а у короля нет форточки", Insight.TACTICS, false, 4.6,
				PackedInt32Array([king]))


# --- Пешечная структура ----------------------------------------------------

func _pawn_structure(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var kind: int = before.board[ChessRules.move_from(move)] & 7
	var to: int = ChessRules.move_to(move)
	if kind != ChessRules.PAWN and before.board[to] == 0:
		return
	for color: int in [us, 1 - us] as Array[int]:
		var ours: bool = color == us
		var fresh: PackedInt32Array = _new_items(PositionFeatures.isolated_pawns(before, color), PositionFeatures.isolated_pawns(after, color), move, color == us)
		if not fresh.is_empty():
			_add(found, &"isolated", "Изолированная пешка",
					"%s осталась без соседок: другие пешки её уже не защитят" % _owned(after, fresh[0]),
					Insight.POSITION, not ours, 3.0, fresh)
		var backward: PackedInt32Array = _new_items(PositionFeatures.backward_pawns(before, color), PositionFeatures.backward_pawns(after, color), move, color == us)
		if not backward.is_empty():
			_add(found, &"backward", "Отсталая пешка",
					"%s отстала от соседних и стоит на полуоткрытой линии — её удобно атаковать" % _owned(after, backward[0]),
					Insight.POSITION, not ours, 3.0, backward)
		var doubled: PackedInt32Array = _new_items(PositionFeatures.doubled_files(before, color), PositionFeatures.doubled_files(after, color), 0, false)
		if not doubled.is_empty():
			_add(found, &"doubled", "Сдвоенные пешки",
					"%s пешки сдвоились на линии %s и мешают друг другу" % ["твои" if color == hero else "мои", "abcdefgh"[doubled[0]]],
					Insight.POSITION, not ours, 2.9)
		var passed: PackedInt32Array = _new_items(PositionFeatures.passed_pawns(before, color), PositionFeatures.passed_pawns(after, color), move, color == us)
		if not passed.is_empty() and PositionFeatures.phase_of(after) != PositionFeatures.Phase.OPENING:
			_add(found, &"passed", "Проходная пешка",
					"%s стала проходной: на пути к превращению нет пешек соперника" % _owned(after, passed[0]),
					Insight.POSITION, ours, 4.0, passed)
		var majority: String = PositionFeatures.majority_side(after, color)
		if majority != "" and majority != PositionFeatures.majority_side(before, color) \
				and PositionFeatures.phase_of(after) != PositionFeatures.Phase.OPENING:
			_add(found, &"majority", "Пешечное большинство",
					"%s на %s фланге теперь больше пешек: там можно создать проходную" % ["у тебя" if color == hero else "у меня", majority],
					Insight.POSITION, ours, 2.8)
	if kind != ChessRules.PAWN:
		return
	if before.board[to] == 0 and PositionFeatures.rel_rank(to, us) == 4 and (to & 7) >= 2 and (to & 7) <= 5 \
			and PositionFeatures.pawn_guards(after, to, us):
		_add(found, &"space", "Захват пространства",
				"пешка на %s отняла у %s фигур поля %s" % [ChessRules.square_name(to),
					"моих" if us == hero else "твоих", _attacked_names(after, to)],
				Insight.POSITION, true, 3.1, after.attacks_from(to))
	if PositionFeatures.is_passed(after, to, us) and PositionFeatures.is_passed(before, ChessRules.move_from(move), us) \
			and PositionFeatures.rel_rank(to, us) >= 4:
		var left: int = 7 - PositionFeatures.rel_rank(to, us)
		if left > 0:
			_add(found, &"push_passed", "Проходная идёт вперёд",
					"проходной пешке осталось %d %s до превращения" % [left, RuText.plural(left, "ход", "хода", "ходов")],
					Insight.ENDGAME, true, 3.8, PackedInt32Array([to]))
	_weak_squares(before, move, after, found)
	_bishop_quality(before, after, us, found)


## Что появилось в списке после хода. Пешка, которая просто передвинулась, новой не считается.
static func _new_items(old: PackedInt32Array, now: PackedInt32Array, move: int, mover_side: bool) -> PackedInt32Array:
	var fresh: PackedInt32Array = PackedInt32Array()
	for item: int in now:
		if old.has(item):
			continue
		if mover_side and move != 0 and item == ChessRules.move_to(move) and old.has(ChessRules.move_from(move)):
			continue
		fresh.append(item)
	return fresh


## Поля в центре и у короля, которые пешки больше никогда не прикроют.
func _weak_squares(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var from: int = ChessRules.move_from(move)
	var weak: PackedInt32Array = PackedInt32Array()
	for df: int in [-1, 1] as Array[int]:
		var file: int = (from & 7) + df
		if file < 1 or file > 6:
			continue
		for rank: int in [2, 3] as Array[int]:
			var sq: int = (rank if us == ChessRules.WHITE else 7 - rank) * 8 + file
			var near_king: bool = PositionFeatures.distance(sq, after.king_sq[us]) <= 2
			if not near_king and (file < 2 or file > 5):
				continue
			if PositionFeatures.is_hole_for(after, sq, 1 - us) and not PositionFeatures.is_hole_for(before, sq, 1 - us):
				weak.append(sq)
	if weak.is_empty() or before.board[ChessRules.move_to(move)] != 0:
		return
	var names: PackedStringArray = PackedStringArray()
	for sq: int in weak:
		names.append(ChessRules.square_name(sq))
	_add(found, &"weak_squares", "Слабые поля",
			"%s %s больше не прикрыть пешками — туда может встать %s фигура" % ["поле" if weak.size() == 1 else "поля",
				RuText.join(names), "моя" if us == hero else "твоя"],
			Insight.POSITION, false, 2.5, weak)


func _bishop_quality(before: ChessRules, after: ChessRules, us: int, found: Array[Insight]) -> void:
	for sq: int in after.pieces_of(us, ChessRules.BISHOP):
		if before.board[sq] != after.board[sq]:
			continue
		var was_bad: bool = PositionFeatures.is_bad_bishop(before, sq)
		var is_bad: bool = PositionFeatures.is_bad_bishop(after, sq)
		if is_bad and not was_bad:
			_add(found, &"bad_bishop", "Плохой слон",
					"%s упёрся в свои же пешки на полях того же цвета" % _owned(after, sq), Insight.POSITION, false, 3.0,
					PackedInt32Array([sq]))
		elif was_bad and not is_bad or PositionFeatures.safe_mobility(after, sq) - PositionFeatures.safe_mobility(before, sq) >= 4:
			_add(found, &"good_bishop", "Слон ожил",
					"%s получил открытую диагональ" % _owned(after, sq), Insight.POSITION, true, 2.8, PackedInt32Array([sq]))


# --- Линии и форпосты ------------------------------------------------------

func _files_and_outposts(before: ChessRules, move: int, after: ChessRules, found: Array[Insight], phase: PositionFeatures.Phase) -> void:
	var us: int = before.turn
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var kind: int = before.board[from] & 7
	if kind == ChessRules.ROOK and before.board[to] == 0:
		if (from & 7) != (to & 7) and PositionFeatures.is_open_file(after, to & 7):
			var contested: bool = false
			for sq: int in range(to & 7, 64, 8):
				var other: int = after.board[sq]
				if other != 0 and (other >> 3) != us and ((other & 7) == ChessRules.ROOK or (other & 7) == ChessRules.QUEEN):
					contested = true
			_add(found, &"open_file", "Открытая линия",
					("ладья встала на открытую линию %s и спорит за неё" if contested
							else "ладья встала на открытую линию %s и держит её целиком") % RuText.file_name(to), Insight.POSITION, true, 3.6,
					PackedInt32Array([to]))
		elif (from & 7) != (to & 7) and PositionFeatures.is_half_open_file(after, to & 7, us):
			_add(found, &"half_open_file", "Полуоткрытая линия",
					"ладья давит по полуоткрытой линии %s на пешку соперника" % RuText.file_name(to), Insight.POSITION, true, 3.0,
					PackedInt32Array([to]))
		if PositionFeatures.rel_rank(to, us) == 6 and PositionFeatures.rel_rank(from, us) != 6:
			_add(found, &"seventh_rank", "Ладья на предпоследней горизонтали",
					"ладья ворвалась на %d-ю горизонталь: там пешки, которые некому защищать сбоку" % ((to >> 3) + 1),
					Insight.POSITION, true, 4.0, PackedInt32Array([to]))
	if (kind == ChessRules.KNIGHT or kind == ChessRules.BISHOP) and PositionFeatures.is_outpost(after, to, us) \
			and after.capture_gain(to, 1 - us) == 0:
		_add(found, &"outpost", "Форпост",
				"%s занял форпост %s: он под защитой пешки, а прогнать его пешкой нельзя" % [RuText.piece(kind), ChessRules.square_name(to)],
				Insight.POSITION, true, 4.4 if kind == ChessRules.KNIGHT else 3.0, PackedInt32Array([to]))
	if before.board[to] != 0 and phase != PositionFeatures.Phase.ENDGAME:
		var captured: int = before.board[to] & 7
		var had_pair: bool = before.pieces_of(us, ChessRules.BISHOP).size() == 2
		if kind == ChessRules.BISHOP and captured == ChessRules.KNIGHT and had_pair and before.see(move) >= -40 and before.see(move) <= 40:
			_add(found, &"gave_bishop_pair", "Два слона",
					"слон разменян на коня — преимущество двух слонов ушло", Insight.POSITION, false, 2.2)
	if before.board[to] != 0 and PositionFeatures.is_open_file(after, to & 7) and not PositionFeatures.is_open_file(before, to & 7):
		_add(found, &"file_opened", "Линия вскрыта",
				"линия %s открылась — первой её должна занять ладья" % RuText.file_name(to), Insight.POSITION, true, 2.0)


# --- Активность фигур ------------------------------------------------------

func _activity(before: ChessRules, move: int, after: ChessRules, found: Array[Insight], phase: PositionFeatures.Phase) -> void:
	var us: int = before.turn
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var kind: int = before.board[from] & 7
	if ChessRules.move_flag(move) == ChessRules.FLAG_CASTLE:
		return
	if kind >= ChessRules.KNIGHT and kind <= ChessRules.QUEEN and before.board[to] == 0 and phase != PositionFeatures.Phase.OPENING:
		var was: int = PositionFeatures.safe_mobility(before, from)
		var now: int = PositionFeatures.safe_mobility(after, to)
		if now - was >= 3 and after.capture_gain(to, 1 - us) == 0:
			_add(found, &"regroup", "Перегруппировка",
					"%s перешёл на лучшее место: было %d %s, стало %d".replace("перешёл", "перешла" if RuText.feminine(kind) else "перешёл") % [
						RuText.piece(kind), was, RuText.plural(was, "доступное поле", "доступных поля", "доступных полей"), now],
					Insight.POSITION, true, 2.6, PackedInt32Array([to]))
		elif was - now >= 4:
			_add(found, &"passive", "Пассивная фигура",
					"%s стоит теперь хуже: было %d %s, осталось %d" % [_owned(after, to), was,
						RuText.plural(was, "доступное поле", "доступных поля", "доступных полей"), now],
					Insight.POSITION, false, 2.6, PackedInt32Array([to]))
	if phase == PositionFeatures.Phase.ENDGAME:
		return
	for sq: int in 64:
		var piece: int = after.board[sq]
		var other: int = piece & 7
		if piece == 0 or (piece >> 3) == us or other < ChessRules.KNIGHT or other > ChessRules.QUEEN or before.board[sq] != piece:
			continue
		if PositionFeatures.rel_rank(sq, 1 - us) == 0:
			continue
		if PositionFeatures.safe_mobility(before, sq) >= 4 and PositionFeatures.safe_mobility(after, sq) <= 1:
			_add(found, &"restriction", "Ограничение фигуры",
					"%s почти без ходов" % _owned(after, sq), Insight.POSITION, true, 3.2, PackedInt32Array([sq]))
			break


# --- Защита и профилактика -------------------------------------------------

func _defence(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var to: int = ChessRules.move_to(move)
	var was_loose: Dictionary[int, int] = before.hanging_pieces(us)
	var now_loose: Dictionary[int, int] = after.hanging_pieces(us)
	var kind: int = before.board[ChessRules.move_from(move)] & 7
	var saved: int = -1
	for sq: int in was_loose:
		# Превращённая пешка ушла с доски, говорить о её защите незачем.
		if was_loose[sq] < 100 or (sq == ChessRules.move_from(move) and ChessRules.move_promo(move) != 0):
			continue
		var now_at: int = to if sq == ChessRules.move_from(move) else sq
		if not now_loose.has(now_at) and (saved < 0 or was_loose[sq] > was_loose[saved]):
			saved = sq
	if saved >= 0 and before.board[to] == 0 and not before.in_check(us):
		_add(found, &"defended", "Защита от угрозы",
				"%s стоял%s под боем, теперь всё в порядке" % [_owned(before, saved),
					"а" if RuText.feminine(before.board[saved] & 7) else ""],
				Insight.TACTICS, true, 3.3, PackedInt32Array([saved]))
	elif kind == ChessRules.PAWN and before.board[to] == 0 and saved < 0:
		# Пешка заранее закрывает поле, на которое целилась лёгкая фигура соперника.
		for hit: int in after.attacks_from(to):
			if PositionFeatures.rel_rank(hit, us) < 3 or before.board[hit] != 0 or PositionFeatures.pawn_guards(before, hit, us):
				continue
			for from: int in before.attackers_of(hit, 1 - us):
				var visitor: int = before.board[from] & 7
				if visitor == ChessRules.KNIGHT or visitor == ChessRules.BISHOP:
					_add(found, &"prophylaxis", "Профилактика",
							"пешка заранее закрыла поле %s от %s" % [ChessRules.square_name(hit), _owned(before, from, RuText.Case.GEN)],
							Insight.POSITION, true, 2.3, PackedInt32Array([hit, from]))
					return
	var dropped: int = -1
	# Взял и дал взять в ответ — это размен, под боем остаётся только разница.
	if now_loose.has(to):
		now_loose[to] -= ChessRules.PIECE_VALUES[before.board[to] & 7]
	for sq: int in now_loose:
		if now_loose[sq] >= 100 and not was_loose.has(sq) and (dropped < 0 or now_loose[sq] > now_loose[dropped]):
			dropped = sq
	if dropped >= 0:
		var lost_kind: int = after.board[dropped] & 7
		var text: String = "%s осталась без защиты" if RuText.feminine(lost_kind) else "%s остался без защиты"
		if dropped == to:
			text = "%s встала под бой" if RuText.feminine(lost_kind) else "%s встал под бой"
		_add(found, &"left_hanging", "Фигура под боем", text % _owned(after, dropped),
				Insight.TACTICS, false, 5.0 + float(now_loose[dropped]) / 300.0, PackedInt32Array([dropped]))


# --- Эндшпиль --------------------------------------------------------------

func _endgame(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var kind: int = before.board[from] & 7
	if kind == ChessRules.KING:
		var closer: int = PositionFeatures.center_distance(from) - PositionFeatures.center_distance(to)
		if closer > 0:
			_add(found, &"active_king", "Активный король",
					"король идёт в центр: в эндшпиле это сильная фигура", Insight.ENDGAME, true, 3.4, PackedInt32Array([to]))
		elif closer < 0 and not before.in_check(us) and _nearest_pawn(after, to) > _nearest_pawn(before, from):
			_add(found, &"passive_king", "Пассивный король",
					"король уходит от центра и от пешек, а в эндшпиле он должен работать", Insight.ENDGAME, false, 3.2,
					PackedInt32Array([to]))

	if PositionFeatures.only_pawns_left(after):
		_pawn_endgame(before, after, us, found)
	_rook_endgame(before, move, after, found)

	if PositionFeatures.is_wrong_bishop(after, us) or PositionFeatures.is_wrong_bishop(after, 1 - us):
		_add(found, &"fortress", "Ничейная крепость",
				"слон не бьёт угловое поле превращения, а король защиты уже там — это ничья", Insight.ENDGAME,
				PositionFeatures.is_wrong_bishop(after, 1 - us), 5.0)
	elif PositionFeatures.is_third_rank_defence(after, us) and not PositionFeatures.is_third_rank_defence(before, us):
		_add(found, &"fortress", "Защита по шестой горизонтали",
				"ладья не пускает короля вперёд — это известная ничейная расстановка", Insight.ENDGAME, true, 5.0,
				PackedInt32Array([to]))
	elif PositionFeatures.opposite_bishops(after) and not PositionFeatures.opposite_bishops(before):
		_add(found, &"opposite_bishops", "Разноцветные слоны",
				"остались разноцветные слоны: даже лишняя пешка часто не выигрывает", Insight.ENDGAME, true, 3.0)
	_basic_mate(after, us, found)


static func _nearest_pawn(pos: ChessRules, king: int) -> int:
	var best: int = 9
	for sq: int in 64:
		if (pos.board[sq] & 7) == ChessRules.PAWN:
			best = mini(best, PositionFeatures.distance(king, sq))
	return best


func _pawn_endgame(before: ChessRules, after: ChessRules, us: int, found: Array[Insight]) -> void:
	for color: int in [us, 1 - us] as Array[int]:
		for pawn: int in PositionFeatures.passed_pawns(after, color):
			if not PositionFeatures.king_catches_pawn(after, pawn, color):
				_add(found, &"square_rule", "Правило квадрата",
						"%s уже не успевает в квадрат пешки %s — она превратится" % [_whose_king(1 - color), ChessRules.square_name(pawn)],
						Insight.ENDGAME, color == us, 5.5, PackedInt32Array([pawn, PositionFeatures.promotion_square(pawn, color)]))
				return
	var owner: int = PositionFeatures.opposition_owner(after)
	if owner == us:
		_add(found, &"opposition", "Оппозиция",
				"короли встали друг против друга, и уступать дорогу должен %s" % _whose_king(1 - us), Insight.ENDGAME, true, 4.6,
				PackedInt32Array([after.king_sq[0], after.king_sq[1]]))
	var own_pawns: PackedInt32Array = after.pieces_of(us, ChessRules.PAWN)
	if own_pawns.size() == 1 and after.pieces_of(1 - us, ChessRules.PAWN).is_empty():
		var keys: PackedInt32Array = PositionFeatures.key_squares(own_pawns[0], us)
		if keys.has(after.king_sq[us]) and not keys.has(before.king_sq[us]):
			_add(found, &"key_squares", "Ключевые поля",
					"король занял ключевое поле %s: теперь пешка проходит при любой защите" % ChessRules.square_name(after.king_sq[us]),
					Insight.ENDGAME, true, 5.2, keys)


func _rook_endgame(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	if (before.board[from] & 7) != ChessRules.ROOK:
		return
	for color: int in 2:
		for pawn: int in PositionFeatures.passed_pawns(after, color):
			if (pawn & 7) != (to & 7) or (from & 7) == (to & 7):
				continue
			var behind: bool = PositionFeatures.rel_rank(to, color) < PositionFeatures.rel_rank(pawn, color)
			if behind and after.attacks_from(to).has(pawn):
				_add(found, &"rook_behind", "Ладья позади проходной",
						"ладья встала позади проходной %s: с каждым шагом пешки она становится сильнее" % ChessRules.square_name(pawn),
						Insight.ENDGAME, true, 4.4, PackedInt32Array([to, pawn]))
				return
			if not behind and color == us:
				_add(found, &"rook_in_front", "Ладья впереди своей проходной",
						"ладья загородила дорогу своей пешке %s, её место — позади" % ChessRules.square_name(pawn),
						Insight.ENDGAME, false, 3.2, PackedInt32Array([to, pawn]))
				return
	var enemy_king: int = after.king_sq[1 - us]
	for pawn: int in PositionFeatures.passed_pawns(after, us):
		var file_cut: bool = (to & 7) != (from & 7) and signi((to & 7) - (pawn & 7)) != 0 \
				and signi((enemy_king & 7) - (to & 7)) == signi((to & 7) - (pawn & 7))
		if file_cut:
			_add(found, &"cut_off", "Король отрезан",
					"ладья держит линию %s, и %s не может подойти к пешке" % [RuText.file_name(to), _whose_king(1 - us)],
					Insight.ENDGAME, true, 4.2, PackedInt32Array([to, enemy_king]))
			return


func _basic_mate(after: ChessRules, us: int, found: Array[Insight]) -> void:
	var enemy: int = 1 - us
	if after.material(enemy) != 0 or not after.pieces_of(us, ChessRules.PAWN).is_empty():
		return
	var tip: String = ""
	if not after.pieces_of(us, ChessRules.QUEEN).is_empty():
		tip = "ферзь отнимает поля на расстоянии хода коня, король подходит вплотную — и следи, чтобы не вышел пат"
	elif not after.pieces_of(us, ChessRules.ROOK).is_empty():
		tip = "ладья отрезает короля по линии, свой король встаёт напротив — шах оттесняет его к краю"
	elif after.pieces_of(us, ChessRules.BISHOP).size() >= 2:
		tip = "два слона рядом закрывают соседние диагонали, король помогает загнать соперника в угол"
	elif after.material(us) == 650:
		tip = "слон и конь ставят мат только в углу цвета слона — сначала гони короля туда"
	if tip != "":
		_add(found, &"basic_mate", "Базовый мат", tip, Insight.ENDGAME, true, 2.4)

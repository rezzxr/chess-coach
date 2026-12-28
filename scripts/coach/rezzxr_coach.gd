class_name RezzxrCoach
extends RefCounted
## Тренер rezzxr: ставит ходу категорию по оценке движка и объясняет её простыми словами.

enum Category { BRILLIANT, EXCELLENT, GOOD, BOOK, INACCURACY, MISTAKE, BLUNDER, MISSED_WIN }

const TITLES: Array[String] = ["Бриллиантовый ход", "Отличный ход", "Хороший ход", "Книжный ход",
		"Неточность", "Ошибка", "Зевок", "Упущенная победа"]
const MARKS: Array[String] = ["!!", "!", "", "", "?!", "?", "??", "×"]

# Пороги — в сантипешках: сколько ход отдал лучшей линии Stockfish 2500.
# 0–15 отличный, 16–50 хороший, 51–110 неточность, 111–240 ошибка, больше — зевок.
const CP_EXCELLENT: int = 15
const CP_GOOD: int = 50
const CP_INACCURACY: int = 110
const CP_MISTAKE: int = 240
const BOOK_TOLERANCE_CP: int = 15
const MATE_EDGE: int = EngineLine.MATE_SCORE - 5000
const CRITICAL_GAP: float = 15.0

## Правило на будущее для каждой темы — из него складываются уроки после партии.
const RULES: Dictionary[StringName, String] = {
	&"left_hanging": "Прежде чем отпустить фигуру, спроси себя: кто её теперь защищает и кто на неё смотрит.",
	&"hanging": "Каждый ход начинай с обзора: что у соперника стоит без защиты.",
	&"recapture": "Когда соперник берёт, сначала проверь, чем можно взять в ответ.",
	&"defended": "После каждого хода соперника спроси себя, на что он напал.",
	&"fork": "Ищи поля, с которых одна фигура бьёт две цели, — у себя и у соперника.",
	&"double_attack": "Две угрозы сразу отбить трудно. Следи за ферзём и ладьями на открытых линиях.",
	&"pin": "Не ставь фигуру на одну линию с королём или ферзём, если по этой линии смотрит слон, ладья или ферзь соперника.",
	&"skewer": "Король и ферзь на одной линии с другой фигурой — приглашение к сквозному удару.",
	&"discovered_check": "Когда напротив короля стоит чужая фигура за своей же, любой её ход может стать вскрытым шахом.",
	&"discovered_attack": "Смотри не только на фигуру, которая ходит, но и на линию, которую она открывает.",
	&"remove_defender": "Найди, кто держит важную фигуру, и начни с него.",
	&"deflection": "Перегруженный защитник не может держать всё сразу. Заставь его выбирать.",
	&"decoy": "Иногда фигуру стоит отдать, чтобы затащить соперника на плохое поле.",
	&"interference": "Защита по линии рвётся, если поставить фигуру между защитником и целью.",
	&"intermediate": "Не спеши забирать назад: сначала проверь, нет ли шаха или более сильной угрозы.",
	&"trapped": "Перед выходом фигуры проверь, куда она уйдёт, если её атакуют.",
	&"mate": "Шахи проверяй первыми: мат важнее любого материала.",
	&"back_rank": "Сделай королю форточку, пока ладьи не ушли с последней горизонтали.",
	&"back_rank_weakness": "Сделай королю форточку, пока ладьи не ушли с последней горизонтали.",
	&"smothered_mate": "Король, зажатый своими фигурами, — цель для коня.",
	&"center": "В дебюте держи пешку в центре: от этого зависит свобода всех фигур.",
	&"development": "Пока лёгкие фигуры дома, каждый ход должен выводить новую.",
	&"castling": "Рокируй до того, как откроется центр.",
	&"lost_castling": "Король в центре при открытых линиях — главная причина быстрых поражений.",
	&"same_piece_twice": "В дебюте ходи новой фигурой, если старой ничего не грозит.",
	&"early_queen": "Ферзя выводи после лёгких фигур, иначе он кормит соперника темпами.",
	&"flank_pawn": "Крайние пешки подождут, сначала развитие.",
	&"rim_knight": "Конь сильнее ближе к центру.",
	&"king_shield": "Пешки перед своим королём двигай, только когда иначе нельзя.",
	&"weak_squares": "Пешки назад не ходят: каждая оставляет за собой поля, которые уже не прикрыть.",
	&"isolated": "Изолированную пешку придётся защищать фигурами до конца партии.",
	&"doubled": "Бери в сторону центра и не порти пешки без причины.",
	&"passive": "Если нет тактики, улучшай худшую фигуру.",
	&"passed": "Проходную пешку надо продвигать или блокировать, третьего не дано.",
	&"square_rule": "Считай квадрат пешки до размена последней фигуры, а не после.",
	&"active_king": "Как только ферзи ушли, веди короля в центр.",
	&"passive_king": "Как только ферзи ушли, веди короля в центр.",
	&"opposition": "В пешечном эндшпиле важно, чья очередь ходить: короли борются за оппозицию.",
	&"rook_behind": "Место ладьи — позади проходной пешки, своей или чужой.",
	&"rook_in_front": "Место ладьи — позади проходной пешки, своей или чужой.",
	&"majority": "Там, где у тебя больше пешек, двигай их вперёд и создавай проходную.",
	&"open_file": "Открылась линия — занимай её ладьёй первым.",
}

var book: BookKnowledge
var hero: int = ChessRules.WHITE:
	set(value):
		hero = value
		book.hero = value


func _init() -> void:
	book = BookKnowledge.new()


# --- Классификатор ---------------------------------------------------------

## Чистая функция: категория по потере в сантипешках и признакам хода.
## sacrifice — сколько сантипешек отдано, second_win — шансы второй линии, hidden — неочевидный тактический ресурс.
static func classify(score_before: int, score_after: int, is_best: bool, in_book: bool, sacrifice: int,
		second_win: float, hidden: bool, only_move: bool) -> Category:
	var cp_loss: int = 0 if is_best else maxi(0, score_before - score_after)
	var had_mate: bool = score_before > MATE_EDGE
	var keeps_mate: bool = score_after > MATE_EDGE
	if not is_best and had_mate and not keeps_mate:
		# Упущен форсированный мат — это зевок, чем бы ход ни был заменим.
		return Category.BLUNDER
	if in_book and cp_loss <= BOOK_TOLERANCE_CP:
		return Category.BOOK
	if cp_loss > CP_MISTAKE:
		return Category.BLUNDER
	if cp_loss > CP_INACCURACY:
		return Category.MISTAKE
	if cp_loss > CP_GOOD:
		return Category.INACCURACY
	if cp_loss > CP_EXCELLENT:
		return Category.GOOD
	if only_move:
		return Category.GOOD
	var decided: bool = second_win >= 95.0 and not keeps_mate
	if not decided:
		# Бриллиант — неочевидная жертва, которая держит перевес, или скрытый форсированный ресурс.
		if sacrifice >= 200 and score_after >= -100:
			return Category.BRILLIANT
		var win_after: float = EngineLine.score_to_win_percent(score_after)
		if hidden and win_after - second_win >= 25.0:
			return Category.BRILLIANT
	return Category.EXCELLENT


# --- Разбор хода -----------------------------------------------------------

## analysis_after может быть null, если партия закончилась этим ходом.
func review(before: ChessRules, move: int, analysis_before: EngineResult, analysis_after: EngineResult) -> MoveReview:
	var after: ChessRules = before.clone()
	after.make_move(move)
	var item: MoveReview = MoveReview.new()
	item.move = move
	item.uci = ChessRules.move_to_uci(move)
	item.spoken = RuText.describe_move(before, move, hero)
	item.is_hero = before.turn == hero
	item.before_fen = before.to_fen()
	item.after_fen = after.to_fen()
	item.score_before = analysis_before.top_score()
	item.depth = analysis_before.depth
	item.from_stockfish = analysis_before.from_stockfish
	if analysis_before.has_lines():
		item.best_uci = analysis_before.lines[0].best_move()
		item.best_line = analysis_before.lines[0].pv
		item.lines_before.assign(analysis_before.lines)
	item.score_after = _score_after(after, analysis_after)
	if analysis_after != null and analysis_after.has_lines():
		item.reply_line = analysis_after.lines[0].pv

	var is_best: bool = item.uci == item.best_uci
	if is_best and item.score_after < item.score_before and item.score_after > -MATE_EDGE:
		# Более глубокий счёт поправил оценку, но ход остаётся первым выбором движка.
		item.score_before = item.score_after
	item.win_before = EngineLine.score_to_win_percent(item.score_before)
	item.win_after = EngineLine.score_to_win_percent(item.score_after)
	item.loss = 0.0 if is_best else maxf(0.0, item.win_before - item.win_after)
	item.cp_loss = 0 if is_best else maxi(0, item.score_before - item.score_after)
	item.insights = book.compare(before, move, after, item.reply_line)

	var second_win: float = _second_win(analysis_before, item.uci)
	item.sacrifice = _sacrificed(before, move, after, item.reply_line)
	item.category = classify(item.score_before, item.score_after, is_best, book.is_book_move(before, move),
			item.sacrifice, second_win, not after.in_check(after.turn) and _is_hidden_resource(before, move, item.insights),
			before.legal_moves().size() == 1)
	_collect_accepted(item, analysis_before)
	if item.is_bad():
		item.missed = _insights_of_line(before, item.best_line)
		for insight: Insight in _insights_of_line(after, item.reply_line):
			# Соперник заодно убрал свою фигуру из-под боя — это не наказание за ход.
			if insight.id != &"defended":
				item.punished.append(insight)
	item.best_arrows = _line_arrows(item.best_line, 1)
	item.threat_arrows = _line_arrows(item.reply_line, 3)
	item.threat_text = _threat_text(after, item)
	item.explanation = _explain(before, after, item)
	item.hint = _hint(before, item)
	item.why = _why(before, item)
	if item.is_hero:
		item.better_text = _better_block(before, item)
		item.facts_text = _facts_block(before, after, item)
		item.next_text = _next_block(before, after, item)
		item.check_text = _check_block(after, item)
	return item


static func _score_after(after: ChessRules, analysis: EngineResult) -> int:
	match after.outcome():
		ChessRules.Outcome.CHECKMATE:
			return EngineLine.MATE_SCORE
		ChessRules.Outcome.ONGOING:
			return -analysis.top_score() if analysis != null else 0
	return 0


## Шансы лучшей альтернативы сыгранному ходу.
static func _second_win(analysis: EngineResult, uci: String) -> float:
	for line: EngineLine in analysis.lines:
		if line.best_move() != uci:
			return line.win_percent()
	return 0.0


static func _collect_accepted(item: MoveReview, analysis: EngineResult) -> void:
	for line: EngineLine in analysis.lines:
		if item.win_before - line.win_percent() <= 3.0 and (item.score_before < MATE_EDGE or line.mate > 0):
			item.accepted.append(line.best_move())


## Сколько материала ход реально ставит под бой сверх того, что забирает.
static func _sacrificed(before: ChessRules, move: int, after: ChessRules, reply_pv: PackedStringArray) -> int:
	if not after.has_legal_move():
		return 0
	var us: int = before.turn
	var to: int = ChessRules.move_to(move)
	var taken: int = ChessRules.PIECE_VALUES[before.board[to] & 7]
	var offered: int = after.capture_gain(to, 1 - us) - taken
	if offered >= 200 and (after.board[to] & 7) != ChessRules.PAWN:
		return offered
	if reply_pv.is_empty():
		return 0
	var reply_to: int = ChessRules.square_index(reply_pv[0].substr(2, 2))
	if reply_to != to and reply_to >= 0:
		return maxi(0, after.capture_gain(reply_to, 1 - us) - taken)
	return 0


static func _is_hidden_resource(before: ChessRules, move: int, insights: Array[Insight]) -> bool:
	if before.board[ChessRules.move_to(move)] != 0:
		return false
	for item: Insight in insights:
		if item.good and item.skill == Insight.TACTICS and item.weight >= 7.0:
			return true
	return false


func _insights_of_line(pos: ChessRules, pv: PackedStringArray) -> Array[Insight]:
	if pv.is_empty():
		return []
	var move: int = pos.move_from_uci(pv[0])
	if move == 0:
		return []
	var after: ChessRules = pos.clone()
	after.make_move(move)
	var useful: Array[Insight] = []
	for item: Insight in book.compare(pos, move, after, pv.slice(1)):
		if item.good:
			useful.append(item)
	return useful


static func _line_arrows(pv: PackedStringArray, count: int) -> Array[Vector2i]:
	var arrows: Array[Vector2i] = []
	for i: int in mini(count, pv.size()):
		arrows.append(Vector2i(ChessRules.square_index(pv[i].substr(0, 2)), ChessRules.square_index(pv[i].substr(2, 2))))
	return arrows


## Изменение материального баланса для side, если дальше играется линия (до первой тихой позиции).
static func material_swing(pos: ChessRules, pv: PackedStringArray, side: int) -> int:
	var work: ChessRules = pos.clone()
	var start: int = work.material(side) - work.material(1 - side)
	var settled: int = 0
	for i: int in mini(pv.size(), 8):
		var move: int = work.move_from_uci(pv[i])
		if move == 0:
			break
		var quiet: bool = work.board[ChessRules.move_to(move)] == 0 and ChessRules.move_promo(move) == 0
		if quiet and i > 0:
			settled = work.material(side) - work.material(1 - side) - start
			if i >= 4:
				return settled
		work.make_move(move)
	if pv.size() <= 8:
		settled = work.material(side) - work.material(1 - side) - start
	return settled


# --- Слова -----------------------------------------------------------------

static func _sentence(text: String) -> String:
	var clean: String = RuText.capitalize_first(text.strip_edges())
	return clean if clean == "" or clean.ends_with(".") or clean.ends_with("!") or clean.ends_with("?") else clean + "."


## Положение дел словами, с точки зрения ученика.
static func evaluation_words(score_for_hero: int) -> String:
	if score_for_hero > MATE_EDGE:
		return "у тебя форсированный мат"
	if score_for_hero < -MATE_EDGE:
		return "тебе грозит форсированный мат"
	var size: int = absi(score_for_hero)
	var better: bool = score_for_hero > 0
	if size < 40:
		return "позиция равная"
	if size < 120:
		return "у тебя чуть лучше" if better else "у тебя чуть хуже"
	if size < 300:
		return "у тебя явный перевес" if better else "у тебя явно хуже"
	return "у тебя выигранная позиция" if better else "у тебя проигранная позиция"


func _explain(before: ChessRules, after: ChessRules, item: MoveReview) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var first: String = item.spoken
	if after.in_check(after.turn):
		first += " и поставил%s" % (" мат" if not after.has_legal_move() else " шах")
		if RuText.feminine(before.board[ChessRules.move_from(item.move)] & 7):
			first = first.replace(" и поставил ", " и поставила ")
	else:
		first += _attack_tail(before, after, item)
	parts.append(_sentence(first))

	if item.category == Category.BOOK:
		var title: String = book.opening_title(after)
		if title != "" and title != book.opening_title(before):
			parts.append(_sentence("Это теория: %s" % title))
			parts.append(_sentence(book.opening_idea(after)))
		else:
			parts.append("Этот ход проверен практикой и записан в дебютной базе.")
	if item.is_bad():
		_explain_bad(before, after, item, parts)
	else:
		_explain_good(before, item, parts)
	return "\n".join(parts)


## « и напал на пешку e5» — только новые и настоящие цели. Если таких нет, но прицел лёг на пешку,
## которую держит один король, говорим и об этом.
func _attack_tail(before: ChessRules, after: ChessRules, item: MoveReview) -> String:
	var from: int = ChessRules.move_from(item.move)
	var to: int = ChessRules.move_to(item.move)
	if ChessRules.move_flag(item.move) == ChessRules.FLAG_CASTLE:
		return ""
	var known: PackedInt32Array = before.attacks_from(from)
	var names: PackedStringArray = PackedStringArray()
	var feminine: bool = RuText.feminine(after.board[to] & 7)
	var near_king: String = ""
	for sq: int in after.attacks_from(to):
		var piece: int = after.board[sq]
		if piece == 0 or (piece >> 3) == before.turn or known.has(sq):
			continue
		var guards: PackedInt32Array = after.attackers_of(sq, 1 - before.turn)
		var undefended: bool = guards.is_empty()
		if (piece & 7) == ChessRules.PAWN and guards.size() == 1 and guards[0] == after.king_sq[1 - before.turn]:
			near_king = " и %s на слабую пешку %s рядом с %s королём: её держит только он" % ["нацелилась" if feminine else "нацелился",
					ChessRules.square_name(sq), RuText.whose(ChessRules.KING, before.turn != hero, RuText.Case.INS)]
		if undefended or ChessRules.PIECE_VALUES[piece & 7] > ChessRules.PIECE_VALUES[after.board[to] & 7]:
			names.append(RuText.owned_at(after, sq, hero, RuText.Case.ACC))
	if after.capture_gain(to, 1 - before.turn) > 0:
		return ""
	if names.is_empty():
		return near_king
	return " и %s на %s" % ["напала" if feminine else "напал", RuText.join(names.slice(0, 2))]


func _explain_good(before: ChessRules, item: MoveReview, parts: PackedStringArray) -> void:
	var said: int = 0
	for insight: Insight in item.insights:
		if insight.id == &"hanging" and item.score_after < -60:
			parts.append("Жертва принята: материал %s, но взамен %s." % ["твой" if item.is_hero else "мой",
					evaluation_words(item.score_after if item.is_hero else -item.score_after)])
			said += 1
		elif insight.good and said < 2 and insight.weight >= 2.0:
			parts.append(_sentence("%s: %s" % [insight.title, insight.text]))
			said += 1
	if item.category == Category.BRILLIANT:
		if item.sacrifice >= 200:
			parts.append("Материал здесь отдан не зря: по расчёту движка, взять его мне невыгодно."
					if item.is_hero else "Я отдаю материал, но забирать его тебе невыгодно.")
		else:
			parts.append("Ход неочевидный, а всё остальное здесь заметно слабее.")
	if item.category != Category.BOOK and not before.in_check(before.turn):
		for insight: Insight in item.insights:
			if not insight.good and insight.weight >= 3.0 and insight.id != &"left_hanging":
				parts.append(_sentence("Обратная сторона: %s" % insight.text))
				break
	if said == 0 and item.category in [Category.GOOD, Category.EXCELLENT]:
		var hero_score: int = item.score_after if item.is_hero else -item.score_after
		parts.append(_sentence(_quiet_verdict(item, hero_score)))


## Вывод для хода без ярких мотивов: только то, что подтверждает оценка.
static func _quiet_verdict(item: MoveReview, hero_score: int) -> String:
	if absi(hero_score) > MATE_EDGE:
		var moves: int = (EngineLine.MATE_SCORE - absi(hero_score)) / 10
		return "%s мат в %d %s, и его уже не отменить" % ["У тебя" if hero_score > 0 else "У меня", moves,
				RuText.plural(moves, "ход", "хода", "ходов")]
	if item.score_after < -120:
		return "Лучше здесь ничего не было, но положение тяжёлое: %s" % evaluation_words(hero_score) \
				if item.category == Category.EXCELLENT else "Держаться можно, но %s" % evaluation_words(hero_score)
	return "Ход ничего не портит: сильного ответа против него нет, %s" % evaluation_words(hero_score)


func _explain_bad(before: ChessRules, after: ChessRules, item: MoveReview, parts: PackedStringArray) -> void:
	if item.score_after < -MATE_EDGE:
		var moves: int = (EngineLine.MATE_SCORE + item.score_after) / 10
		var whose_fate: String = "Твоему королю теперь не спастись: я ставлю мат в %d %s." if item.is_hero \
				else "Моему королю теперь не спастись: у тебя мат в %d %s."
		parts.append(whose_fate % [moves, RuText.plural(moves, "ход", "хода", "ходов")])
		if before.board[ChessRules.move_to(item.move)] != 0:
			parts.append("Взятие было ловушкой: лишний материал от мата не спасает.")
	elif not item.reply_line.is_empty() and item.category != Category.MISSED_WIN:
		var reply: String = RuText.describe_line(after, item.reply_line, hero, 1)
		var whole: PackedStringArray = PackedStringArray([item.uci])
		whole.append_array(item.reply_line)
		var swing: int = material_swing(before, whole, after.turn)
		var cost: String = " Потеря в материале — %s." % RuText.material_words(swing) if swing >= 90 else ""
		parts.append(_sentence("Сильнейший ответ: %s" % reply) + cost)
		if not item.punished.is_empty() and item.punished[0].weight >= 3.0:
			parts.append(_sentence("%s: %s" % [item.punished[0].title, item.punished[0].text]))

	for insight: Insight in item.insights:
		if not insight.good and insight.weight >= 2.4:
			parts.append(_sentence("Нарушен принцип «%s»: %s" % [insight.title.to_lower(), insight.text]))
			break
	if item.category == Category.MISSED_WIN and item.score_before > MATE_EDGE:
		var moves: int = (EngineLine.MATE_SCORE - item.score_before) / 10
		parts.append("Здесь был форсированный мат в %d %s." % [moves, RuText.plural(moves, "ход", "хода", "ходов")])
	elif not item.missed.is_empty() and item.missed[0].id == &"defended":
		parts.append("Сначала нужно было отбить угрозу: %s." % item.missed[0].text.trim_suffix(", теперь всё в порядке"))
	elif not item.missed.is_empty() and item.missed[0].weight >= 3.0:
		parts.append(_sentence("В позиции была идея сильнее — %s" % item.missed[0].title.to_lower()))
	if parts.size() < 3 and item.score_after >= -MATE_EDGE:
		parts.append(_sentence("Ход не проигрывает сразу, но отдаёт инициативу: теперь %s"
				% evaluation_words(item.score_after if item.is_hero else -item.score_after)))


func _threat_text(after: ChessRules, item: MoveReview) -> String:
	if item.reply_line.is_empty():
		return ""
	var text: String = _sentence("Ответ: %s" % RuText.describe_line(after, item.reply_line, hero, 3))
	if not item.punished.is_empty() and item.punished[0].weight >= 3.0 and item.punished[0].skill == Insight.TACTICS:
		text += " " + _sentence(item.punished[0].text)
	return text


## Подсказка без готового хода: тема и, если есть, какая фигура работает.
func _hint(before: ChessRules, item: MoveReview) -> String:
	var move: int = before.move_from_uci(item.best_uci)
	if move == 0:
		return "Проверь по порядку: шахи, взятия, угрозы."
	var kind: int = before.board[ChessRules.move_from(move)] & 7
	if item.score_before > MATE_EDGE:
		return "Здесь есть форсированный мат. Начни с шахов."
	if not item.missed.is_empty():
		var top: Insight = item.missed[0]
		if top.id == &"defended":
			return "Сначала отбей угрозу. Это умеет %s." % RuText.piece(kind)
		if top.skill == Insight.TACTICS:
			return "Тема — %s. Посмотри, что может %s." % [top.title.to_lower(), RuText.piece(kind)]
		return "Вспомни принцип «%s». Нужный ход делает %s." % [top.title.to_lower(), RuText.piece(kind)]
	return "Сильнее всего здесь ходит %s. Найди ей лучшее место." % RuText.piece(kind) if RuText.feminine(kind) \
			else "Сильнее всего здесь ходит %s. Найди ему лучшее место." % RuText.piece(kind)


## Ответ на «Почему не мой ход?»: сыгранный ход против лучшей линии.
func _why(before: ChessRules, item: MoveReview) -> String:
	if item.best_line.is_empty():
		return "Для этого хода нет линии сравнения."
	var parts: PackedStringArray = PackedStringArray()
	var source: String = "Stockfish"
	if item.uci == item.best_uci:
		parts.append("Это и есть первый выбор: %s ставит его выше остальных." % source)
		parts.append(_sentence("Дальше он ждёт: %s" % RuText.describe_line(before, item.best_line, hero, 3)))
		return "\n".join(parts)
	parts.append(_sentence("%s предпочитает так: %s" % [source, RuText.describe_line(before, item.best_line, hero, 3)]))
	var best: Array[Insight] = _insights_of_line(before, item.best_line)
	if not best.is_empty():
		parts.append(_sentence("Что это даёт: %s" % best[0].text))
	if not item.reply_line.is_empty():
		var after: ChessRules = ChessRules.new(item.after_fen)
		parts.append(_sentence("А после сыгранного хода так: %s" % RuText.describe_line(after, item.reply_line, hero, 2)))
	if item.score_before > MATE_EDGE or item.score_after < -MATE_EDGE:
		var side: int = 1 if item.is_hero else -1
		parts.append("После лучшего хода %s, после сыгранного %s." % [
				evaluation_words(item.score_before * side), evaluation_words(item.score_after * side)])
	else:
		var diff: int = item.score_before - item.score_after
		if diff < 30:
			parts.append("Разница почти незаметна: оба хода играбельны, выбор — дело вкуса.")
		else:
			parts.append("Вся разница между ними, вместе с позицией: %s." % RuText.material_words(diff))
	return "\n".join(parts)


# --- Почему не мой ход? ----------------------------------------------------

## Кто что забрал в линии: до первой тихой позиции, как и material_swing.
class Exchange:
	extends RefCounted
	## Пары «тип фигуры, поле». lost теряет сторона side, won — её соперник.
	var lost: Array[Vector2i] = []
	var won: Array[Vector2i] = []
	## Поле, где соперник стороны side провёл пешку, или -1.
	var promoted: int = -1

	func net() -> int:
		var total: int = 0
		for item: Vector2i in lost:
			total += ChessRules.PIECE_VALUES[item.x]
		for item: Vector2i in won:
			total -= ChessRules.PIECE_VALUES[item.x]
		return total

	## Равные размены взаимно убираются: остаётся то, что отдано по-настоящему.
	func settle() -> void:
		for item: Vector2i in won.duplicate():
			for other: Vector2i in lost:
				if absi(ChessRules.PIECE_VALUES[item.x] - ChessRules.PIECE_VALUES[other.x]) <= 10:
					lost.erase(other)
					won.erase(item)
					break
		var dearer: Callable = func(a: Vector2i, b: Vector2i) -> bool: return a.x > b.x
		lost.sort_custom(dearer)
		won.sort_custom(dearer)


# --- Четыре блока после хода ученика, линия и факты на доске ----------------

## Разница в пешках словами: «0.35 пешки», «1 пешку», а про мат — отдельно.
static func _diff_words(diff_cp: int, before_score: int, after_score: int) -> String:
	if before_score > MATE_EDGE and after_score <= MATE_EDGE:
		return "ты упустил форсированный мат"
	if after_score < -MATE_EDGE and before_score >= -MATE_EDGE:
		return "после твоего хода соперник получает форсированный мат"
	if diff_cp <= 0:
		return "упущенной выгоды нет"
	var word: String = "пешки"
	if diff_cp % 100 == 0:
		word = RuText.plural(diff_cp / 100, "пешку", "пешки", "пешек")
	return "%.2f %s" % [float(diff_cp) / 100.0, word]


## Сколько лёгких фигур и ферзь цвета color уже вышли со своих домашних клеток.
static func _developed(pos: ChessRules, color: int) -> int:
	var homes: Dictionary[int, Array] = {
		ChessRules.KNIGHT: [1, 6], ChessRules.BISHOP: [2, 5], ChessRules.QUEEN: [3]}
	var total: int = 0
	for kind: int in [ChessRules.KNIGHT, ChessRules.BISHOP, ChessRules.QUEEN]:
		var own_homes: Array = []
		own_homes.assign(homes[kind])
		for sq: int in pos.pieces_of(color, kind):
			if not own_homes.has(sq - color * 56):
				total += 1
	return total


static func _center_squares() -> Array[int]:
	return [ChessRules.square_index("d4"), ChessRules.square_index("e4"),
		ChessRules.square_index("d5"), ChessRules.square_index("e5")]


## Центральные клетки d4, e4, d5, e5, которые фигуры цвета color держат под ударом.
static func _center_control(pos: ChessRules, color: int) -> Array[int]:
	var held: Array[int] = []
	for sq: int in _center_squares():
		if pos.is_attacked(sq, color):
			held.append(sq)
	return held


## Блок 1: куда было лучше пойти и точная разница в пешках.
func _better_block(before: ChessRules, item: MoveReview) -> String:
	if item.best_uci == "" or item.best_line.is_empty():
		return "Линии сравнения по этому ходу нет: движок не успел досчитать позицию."
	var best_move: int = before.move_from_uci(item.best_uci)
	var best_text: String = RuText.describe_move(before, best_move, hero) if best_move != 0 else item.best_uci
	if item.uci == item.best_uci:
		var text: String = "Stockfish 2500 ставит первым именно твой ход: %s. Оценка после него — %s." % [
			item.spoken, EngineLine.format_score(item.score_after)]
		if item.lines_before.size() > 1:
			var gap: int = item.score_before - item.lines_before[1].score()
			text += " Запасной вариант хуже на %s." % _diff_words(gap, item.score_before, item.lines_before[1].score())
		return text
	return "Лучше было так: %s. Твой ход — %s. Разница в оценке — %s (%s вместо %s)." % [
		best_text, item.spoken, _diff_words(item.cp_loss, item.score_before, item.score_after),
		EngineLine.format_score(item.score_before), EngineLine.format_score(item.score_after)]


## Блок 2: факты на доске — фигуры в игре, центр и висящая фигура с нападающими и защитниками.
func _facts_block(before: ChessRules, after: ChessRules, item: MoveReview) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var foe: int = 1 - hero
	var best_move: int = before.move_from_uci(item.best_uci)
	var after_best: ChessRules = null
	if best_move != 0 and item.uci != item.best_uci:
		after_best = before.clone()
		after_best.make_move(best_move)
	if after_best != null:
		parts.append("Фигура в игре после лучшего хода: у тебя %d, у меня %d. После твоего хода: у тебя %d, у меня %d." % [
			_developed(after_best, hero), _developed(after_best, foe), _developed(after, hero), _developed(after, foe)])
	else:
		parts.append("Фигура в игре сейчас: у тебя %d, у меня %d." % [_developed(after, hero), _developed(after, foe)])
	var mine_best: Array[int] = _center_control(after_best if after_best != null else after, hero)
	var mine_played: Array[int] = _center_control(after, hero)
	var gained: PackedStringArray = PackedStringArray()
	for sq: int in mine_best:
		if not mine_played.has(sq):
			gained.append(ChessRules.square_name(sq))
	var lost: PackedStringArray = PackedStringArray()
	for sq: int in mine_played:
		if not mine_best.has(sq):
			lost.append(ChessRules.square_name(sq))
	if not gained.is_empty():
		parts.append("Лучший ход брал под контроль центр — %s, а твой ход эти клетки не держал." % RuText.join(gained))
	if not lost.is_empty():
		parts.append("Твой ход добавил контроль над %s — это хорошо." % RuText.join(lost))
	if gained.is_empty() and mine_best.size() > mine_played.size():
		parts.append("В центре после лучшего хода твои фигуры смотрели на %d %s, после твоего — на %d." % [
			mine_best.size(), RuText.plural(mine_best.size(), "клетку", "клетки", "клеток"), mine_played.size()])
	var hanging: Dictionary[int, int] = after.hanging_pieces(hero)
	if not hanging.is_empty():
		var worst_sq: int = -1
		var worst_gain: int = -1
		for sq: int in hanging.keys():
			if hanging[sq] > worst_gain:
				worst_gain = hanging[sq]
				worst_sq = sq
		parts.append("%s на %s теперь без защиты: нападающих %d, защитников %d, ход отдаёт около %s." % [
			RuText.owned_at(after, worst_sq, hero, RuText.Case.NOM), ChessRules.square_name(worst_sq),
			after.attackers_of(worst_sq, foe).size(), after.attackers_of(worst_sq, hero).size(),
			RuText.material_words(worst_gain)])
	elif after_best != null:
		var best_hanging: Dictionary[int, int] = after_best.hanging_pieces(foe)
		if not best_hanging.is_empty():
			var target_sq: int = int(best_hanging.keys()[0])
			parts.append("Лучший ход нападал на %s на %s без защиты: брать можно с выгодой." % [
				RuText.owned_at(after_best, target_sq, foe, RuText.Case.ACC), ChessRules.square_name(target_sq)])
	if parts.is_empty():
		parts.append("По фигурам и центру ход ничего не меняет: разница — в более тонком расчёте вариантов дальше.")
	return " ".join(parts)


## Блок 3: что будет дальше — ответ соперника на твой ход и линия после лучшего хода.
func _next_block(before: ChessRules, after: ChessRules, item: MoveReview) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if after.outcome() != ChessRules.Outcome.ONGOING:
		var how: String = "мат" if after.outcome() == ChessRules.Outcome.CHECKMATE else "ничья"
		parts.append("Партия этим ходом закончилась: %s." % how)
		return " ".join(parts)
	if not item.reply_line.is_empty():
		var reply: String = RuText.describe_line(after, item.reply_line, hero, 3)
		if reply != "":
			parts.append("После твоего хода соперник отвечает так: %s." % reply)
	if not item.best_line.is_empty() and item.uci != item.best_uci:
		var plan: String = RuText.describe_line(before, item.best_line, hero, 3)
		if plan != "":
			parts.append("После лучшего хода игра шла бы так: %s." % plan)
	if parts.is_empty():
		parts.append("Дальше всё зависит от твоего следующего хода: сначала проверь, что грозит.")
	return " ".join(parts)


## Блок 4: одно правило именно под эту позицию — что проверить перед следующим ходом.
func _check_block(after: ChessRules, item: MoveReview) -> String:
	var foe: int = 1 - hero
	var hanging: Dictionary[int, int] = after.hanging_pieces(hero)
	if not hanging.is_empty():
		var worst_sq: int = -1
		var worst_gain: int = -1
		for sq: int in hanging.keys():
			if hanging[sq] > worst_gain:
				worst_gain = hanging[sq]
				worst_sq = sq
		var guards: int = after.attackers_of(worst_sq, hero).size()
		var guard_text: String = "никто" if guards == 0 else "%d %s" % [
			guards, RuText.plural(guards, "фигура", "фигуры", "фигур")]
		return "Перед следующим ходом сначала выручай %s на %s: на неё смотрит соперник, а защищает её %s." % [
			RuText.owned_at(after, worst_sq, hero, RuText.Case.ACC), ChessRules.square_name(worst_sq), guard_text]
	if not item.punished.is_empty():
		return "Перед следующим ходом проверь угрозу соперника: %s" % _sentence(item.punished[0].text)
	var king_sq: int = after.king_sq[hero]
	var home_rank: int = 0 if hero == ChessRules.WHITE else 7
	if king_sq >> 3 == home_rank and (king_sq & 7) in [3, 4]:
		return "Король ещё стоит в центре. Прежде чем играть дальше, подумай, как увести его в безопасность или закрыть линии."
	var foe_hanging: Dictionary[int, int] = after.hanging_pieces(foe)
	if not foe_hanging.is_empty():
		var sq0: int = int(foe_hanging.keys()[0])
		return "Соперник оставил %s на %s без защиты. Проверь, можно ли взять её с выгодой, а не по привычке." % [
			RuText.owned_at(after, sq0, foe, RuText.Case.ACC), ChessRules.square_name(sq0)]
	return "Перед следующим ходом проверь по порядку: шахи соперника, его взятия и фигуры без защиты — сначала свои, потом его."


## Зачем нужна эта линия: атака, развитие, размен или защита — одним словом и предложением.
func line_intent(pos: ChessRules, uci: String) -> Insight:
	var move: int = pos.move_from_uci(uci)
	if move == 0:
		return Insight.create(&"improve", "Линия", "У этой линии нет первого хода, который можно показать.", Insight.POSITION, true, 1.0)
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var kind: int = pos.board[from] & 7
	var taken: int = pos.board[to] & 7
	if ChessRules.move_flag(move) == ChessRules.FLAG_EN_PASSANT:
		taken = ChessRules.PAWN
	var mover: int = pos.turn
	var after: ChessRules = pos.clone()
	after.make_move(move)
	var spoken: String = RuText.describe_move(pos, move, hero)
	var squares: PackedInt32Array = PackedInt32Array([from, to])
	var arrows: Array[Vector2i] = [Vector2i(from, to)]
	if taken != ChessRules.NONE and ChessRules.PIECE_VALUES[taken] >= ChessRules.PIECE_VALUES[kind] - 100:
		return Insight.create(&"trade", "Размен", "%s Материал меняется на равных или с выгодой, и фигуры становятся свободнее." % _sentence(spoken), Insight.TACTICS, true, 4.0, squares, arrows)
	if after.in_check(1 - mover):
		return Insight.create(&"attack", "Атака", "%s и ставит соперника под шах: королю придётся отвечать, а не нападать." % spoken, Insight.TACTICS, true, 5.0, squares, arrows)
	if ChessRules.move_flag(move) == ChessRules.FLAG_CASTLE:
		return Insight.create(&"defence", "Рокировка", "%s Король уходит за пешки, а ладья выходит ближе к центру." % _sentence(spoken), Insight.POSITION, true, 4.0, squares, arrows)
	if kind == ChessRules.KING:
		return Insight.create(&"defence", "Защита короля", "%s Король уходит с опасной линии." % _sentence(spoken), Insight.POSITION, true, 3.0, squares, arrows)
	if pos.is_attacked(from, 1 - mover) and not after.is_attacked(to, 1 - mover):
		return Insight.create(&"defence", "Защита фигуры", "%s Фигура уходила из-под боя, иначе её бы забрали." % _sentence(spoken), Insight.TACTICS, true, 4.0, squares, arrows)
	if taken != ChessRules.NONE:
		return Insight.create(&"attack", "Выигрыш материала", "%s Взятие выгодно: дальше соперник отыграть материал не успевает." % _sentence(spoken), Insight.TACTICS, true, 5.0, squares, arrows)
	var home_rank: int = 0 if mover == ChessRules.WHITE else 7
	if kind in [ChessRules.KNIGHT, ChessRules.BISHOP, ChessRules.QUEEN] and (from >> 3) == home_rank:
		return Insight.create(&"development", "Развитие", "%s Новая фигура в игре начинает смотреть на центр и слабые поля соперника." % _sentence(spoken), Insight.POSITION, true, 3.0, squares, arrows)
	return Insight.create(&"improve", "Усиление позиции", "%s Фигура встаёт лучше, а сопернику ответить легче не становится." % _sentence(spoken), Insight.POSITION, true, 2.0, squares, arrows)


static func _exchange(start: ChessRules, line: PackedStringArray, side: int) -> Exchange:
	var work: ChessRules = start.clone()
	var now: Exchange = Exchange.new()
	var settled: Exchange = Exchange.new()
	for i: int in mini(line.size(), 9):
		var move: int = work.move_from_uci(line[i])
		if move == 0:
			break
		var to: int = ChessRules.move_to(move)
		var victim: int = to
		if ChessRules.move_flag(move) == ChessRules.FLAG_EN_PASSANT:
			victim = to - 8 if work.turn == ChessRules.WHITE else to + 8
		var taken: int = work.board[victim] & 7 if ChessRules.move_flag(move) != ChessRules.FLAG_CASTLE else 0
		if taken == 0 and ChessRules.move_promo(move) == 0 and i > 0:
			settled.lost = now.lost.duplicate()
			settled.won = now.won.duplicate()
			settled.promoted = now.promoted
			if i >= 4:
				settled.settle()
				return settled
		if taken != 0 and work.turn == side:
			now.won.append(Vector2i(taken, victim))
		elif taken != 0:
			now.lost.append(Vector2i(taken, victim))
		if ChessRules.move_promo(move) != 0 and work.turn != side:
			now.promoted = to
		work.make_move(move)
	if line.size() <= 9:
		settled = now
	settled.settle()
	return settled


## Наказание за ход по кадрам: до ошибки, после неё и ещё до трёх полуходов по линии Stockfish.
func refute(before_fen: String, uci: String, reply_line: PackedStringArray, best_line: PackedStringArray, score_after: int) -> Refutation:
	var story: Refutation = Refutation.new()
	var pos: ChessRules = ChessRules.new(before_fen)
	var mover: int = pos.turn
	var before: ChessRules = pos.clone()
	if not best_line.is_empty() and best_line[0] != uci:
		story.better_move = pos.move_from_uci(best_line[0])
	if story.better_move != 0:
		story.better = _sentence("Сильнее было так: %s" % RuText.describe_line(before, best_line, hero, 1))
		var ideas: Array[Insight] = _insights_of_line(before, best_line)
		if not ideas.is_empty():
			story.better += " " + _sentence(ideas[0].text)
	var frame: Refutation.Frame = story.add_frame(pos, 0)
	var line: PackedStringArray = PackedStringArray([uci])
	line.append_array(reply_line)
	for i: int in mini(line.size(), Refutation.DEPTH + 1):
		var move: int = pos.move_from_uci(line[i])
		if move == 0:
			break
		frame.next = move
		frame.next_is_hero = pos.turn == hero
		if i > 0:
			story.steps.append(_sentence(RuText.describe_line(pos, PackedStringArray([line[i]]), hero, 1)))
		pos.make_move(move)
		frame = story.add_frame(pos, move)
	var gift: Insight = _gift(before, line, best_line, score_after, mover)
	story.verdict = gift.text
	story.lost_square = gift.squares[0] if not gift.squares.is_empty() else -1
	return story


## Что именно подарено ходом: король, фигура, проход пешки, упущенная добыча, ничья или поле.
func _gift(before: ChessRules, line: PackedStringArray, best_line: PackedStringArray, score_after: int, mover: int) -> Insight:
	var mine: bool = mover == hero
	var you: String = "Ты подарил" if mine else "Я подарил"
	var after: ChessRules = before.clone()
	after.make_move(after.move_from_uci(line[0]))
	match after.outcome():
		ChessRules.Outcome.STALEMATE:
			return _plan_item("%s ничью: у соперника нет ни одного хода, а шаха нет. Это пат" % you, 1.0, [after.king_sq[after.turn]])
		ChessRules.Outcome.THREEFOLD, ChessRules.Outcome.FIFTY_MOVES, ChessRules.Outcome.INSUFFICIENT:
			return _plan_item("%s ничью: победить уже нельзя" % you, 1.0, [])
	if score_after < -MATE_EDGE:
		var moves: int = (EngineLine.MATE_SCORE + score_after) / 10
		return _plan_item("%s короля: мат в %d %s, и защиты нет" % [you, moves, RuText.plural(moves, "ход", "хода", "ходов")], 1.0, [before.king_sq[mover]])

	var trade: Exchange = _exchange(before, line, mover)
	if trade.net() >= 90 and not trade.lost.is_empty():
		var gift: Vector2i = trade.lost[0]
		var text: String = "%s %s %s на %s" % [you, "свою" if RuText.feminine(gift.x) else "своего", RuText.piece(gift.x, RuText.Case.ACC),
				ChessRules.square_name(gift.y)]
		if not trade.won.is_empty():
			var won: PackedStringArray = PackedStringArray()
			for item: Vector2i in trade.won:
				won.append(RuText.piece(item.x, RuText.Case.ACC))
			text += ", а взамен забрал только %s" % RuText.join(won)
		return _plan_item(text, 1.0, [gift.y])
	if trade.promoted >= 0:
		return _plan_item("%s проход: пешка соперника превращается на %s" % [you, ChessRules.square_name(trade.promoted)], 1.0, [trade.promoted])

	var missed: Exchange = _exchange(before, best_line, 1 - mover)
	if missed.net() >= 90 and not missed.lost.is_empty():
		var prize: Vector2i = missed.lost[0]
		return _plan_item("Материал цел, но %s уцелел%s: %s можно было забрать" % [RuText.owned_on(prize.x, prize.y, not mine),
				"а" if RuText.feminine(prize.x) else "", "её" if RuText.feminine(prize.x) else "его"], 1.0, [prize.y])
	return _given_square(after, line, you, mine)


## Материал цел: отдано поле, на которое приходит ответ соперника, или время.
func _given_square(after: ChessRules, line: PackedStringArray, you: String, mine: bool) -> Insight:
	var reply: int = after.move_from_uci(line[1]) if line.size() > 1 else 0
	if reply == 0:
		return _plan_item("Материал цел, но инициатива ушла к сопернику", 1.0, [])
	var to: int = ChessRules.move_to(reply)
	var kind: int = after.board[ChessRules.move_from(reply)] & 7
	if kind == ChessRules.KING:
		return _plan_item("Материал цел. %s время: соперник спокойно уводит короля" % you, 1.0, [to])
	if after.board[to] != 0:
		return _plan_item("По числу фигур всё поровну, но размен на %s выгоден сопернику" % ChessRules.square_name(to), 1.0, [to])
	var rival: int = after.turn
	after.make_move(reply)
	var text: String = "Материал цел. %s поле %s: туда приходит %s" % [you, ChessRules.square_name(to),
			RuText.whose(kind, not mine) + " " + RuText.piece(kind)]
	if kind != ChessRules.PAWN and PositionFeatures.is_hole_for(after, to, rival) and PositionFeatures.rel_rank(to, rival) >= 3:
		text += ", и пешкой %s уже не прогнать" % ("её" if RuText.feminine(kind) else "его")
	return _plan_item(text, 1.0, [to])


# --- Что грозит? -----------------------------------------------------------

func danger_of_check(pos: ChessRules) -> Insight:
	var names: PackedStringArray = PackedStringArray()
	var arrows: Array[Vector2i] = []
	var king: int = pos.king_sq[pos.turn]
	for from: int in pos.attackers_of(king, 1 - pos.turn):
		names.append("%s с %s" % [RuText.piece(pos.board[from] & 7), ChessRules.square_name(from)])
		arrows.append(Vector2i(from, king))
	var item: Insight = _plan_item("Угроза уже на доске: королю объявил шах %s. Сначала ответь на него: уйди королём, закройся или возьми нападающего"
			% RuText.join(names), 1.0, [king])
	item.good = false
	item.arrows = arrows
	return item


## Угроза, которую соперник исполнит, если пропустить ход. probe — анализ той же позиции с его ходом.
## good == false — угроза настоящая.
func danger(pos: ChessRules, now: EngineResult, probe: EngineResult) -> Insight:
	var passed: ChessRules = pos.null_move_clone()
	var move: int = passed.move_from_uci(probe.lines[0].best_move()) if passed != null and probe.has_lines() else 0
	if move == 0:
		return _plan_item("Прямой угрозы нет", 1.0, [])
	var pv: PackedStringArray = probe.lines[0].pv
	var first: String = RuText.rival_move(passed, move)
	var item: Insight
	var trade: Exchange = _exchange(passed, pv, pos.turn)
	var cost: float = now.lines[0].win_percent() - (100.0 - probe.lines[0].win_percent()) if now.has_lines() else 0.0
	if probe.top_score() > MATE_EDGE:
		var moves: int = (EngineLine.MATE_SCORE - probe.top_score()) / 10
		item = _plan_item("Если пропустишь ход — соперник поставит мат в %d %s. %s: %s" % [moves, RuText.plural(moves, "ход", "хода", "ходов"),
				"Вот он" if moves == 1 else "Начнёт он так", first], 9.0, [pos.king_sq[pos.turn]])
	elif trade.net() >= 90 and not trade.lost.is_empty() and cost >= 4.0:
		var victim: Vector2i = trade.lost[0]
		var text: String = "Если пропустишь ход — соперник заберёт %s" % RuText.owned_on(victim.x, victim.y, true, RuText.Case.ACC)
		if ChessRules.move_to(move) == victim.y:
			var from: int = ChessRules.move_from(move)
			text += ": это сделает %s с %s" % [RuText.piece(passed.board[from] & 7), ChessRules.square_name(from)]
		else:
			text += ". Начнёт он так: %s" % first
		item = _plan_item(text, 7.0, [victim.y])
	elif cost >= 10.0:
		item = _plan_item("Если пропустишь ход — соперник сыграет сильно: %s" % first, 5.0, [])
		var ideas: Array[Insight] = _insights_of_line(passed, pv)
		if not ideas.is_empty():
			item.text += " " + _sentence(ideas[0].text)
	else:
		item = _plan_item("Прямой угрозы нет: даже если пропустишь ход, соперник ничего не заберёт. Скорее всего он сыграет так: %s" % first, 1.0, [])
		return item
	item.good = false
	item.arrows.append(Vector2i(ChessRules.move_from(move), ChessRules.move_to(move)))
	return item


## Спокойная позиция: шаха нет, взятие не нужно, несколько ходов примерно равны. Такие подмешиваются к ошибкам.
static func is_quiet(review: MoveReview, analysis: EngineResult) -> bool:
	if review.category not in [Category.GOOD, Category.EXCELLENT] or analysis == null or analysis.lines.size() < 3 \
			or review.move_number() < 8 or absi(review.score_before) > 250:
		return false
	if analysis.lines[0].win_percent() - analysis.lines[2].win_percent() > 3.0:
		return false
	var pos: ChessRules = ChessRules.new(review.before_fen)
	var best: int = pos.move_from_uci(analysis.lines[0].best_move())
	return best != 0 and not pos.in_check(pos.turn) and pos.board[ChessRules.move_to(best)] == 0


# --- Внимание и план -------------------------------------------------------

## Критический момент: первый ход намного лучше второго, и это не очевидное взятие назад.
static func is_critical(pos: ChessRules, analysis: EngineResult) -> bool:
	if analysis.lines.size() < 2 or analysis.gap() < CRITICAL_GAP or pos.legal_moves().size() < 4:
		return false
	if analysis.lines[1].win_percent() >= 92.0 or analysis.lines[0].win_percent() <= 8.0:
		return false
	var best: int = pos.move_from_uci(analysis.lines[0].best_move())
	var last: int = pos.last_move()
	var takes_back: bool = last != 0 and ChessRules.move_to(best) == ChessRules.move_to(last) and pos.see(best) > 0
	return not takes_back


func attention_text(pos: ChessRules, analysis: EngineResult) -> String:
	var score: int = analysis.top_score()
	if score > 150:
		return "Стоп. Здесь есть сильный удар, остальные ходы заметно хуже. Проверь шахи, взятия и угрозы."
	if pos.in_check(pos.turn):
		return "Стоп. Королю шах, и хороший ответ только один. Сравни все: уйти, закрыться, взять."
	if not pos.hanging_pieces(pos.turn).is_empty():
		return "Стоп. Сначала найди мою угрозу: что я заберу следующим ходом? Держит позицию только один ход."
	return "Стоп. Один ход здесь намного лучше остальных. Прежде чем ходить, пойми, чего хочу я."


## Кнопка «Объясни план»: главная слабость, худшая фигура, ближайшая цель.
func explain_plan(pos: ChessRules, analysis: EngineResult) -> Array[Insight]:
	return [_plan_weakness(pos), _plan_worst_piece(pos), _plan_goal(pos, analysis)]


func _plan_weakness(pos: ChessRules) -> Insight:
	var options: Array[Insight] = _weak_points(pos, hero)
	options.append_array(_weak_points(pos, 1 - hero))
	var best: Insight = _heaviest(options)
	if best == null:
		best = _plan_item("явных слабостей нет: пешки целы, фигуры под защитой. Улучшай положение фигур", 0.0, [])
	best.title = "Главная слабость"
	return best


static func _heaviest(options: Array[Insight]) -> Insight:
	var best: Insight = null
	for option: Insight in options:
		if best == null or option.weight > best.weight:
			best = option
	return best


## Всё, что можно назвать слабым у одной стороны: фигуры под боем, король, пешки, поля.
func _weak_points(pos: ChessRules, side: int) -> Array[Insight]:
	var mine: bool = side == hero
	var options: Array[Insight] = []
	var loose: Dictionary[int, int] = pos.hanging_pieces(side)
	for sq: int in loose:
		if loose[sq] >= 100:
			options.append(_plan_item("%s под боем. %s" % [RuText.owned_at(pos, sq, hero),
					"Реши это первым делом" if mine else "Проверь, можно ли забрать"], 8.0 + float(loose[sq]) / 200.0, [sq]))
	var king: int = pos.king_sq[side]
	if PositionFeatures.back_rank_weak(pos, side):
		options.append(_plan_item("последняя горизонталь у %s: у короля нет форточки" % ("тебя" if mine else "меня"), 5.0, [king]))
	if (king & 7) >= 3 and (king & 7) <= 4 and PositionFeatures.phase_of(pos) != PositionFeatures.Phase.ENDGAME:
		if pos.fullmove > 7:
			options.append(_plan_item("%s король застрял в центре. %s" % ["твой" if mine else "мой",
					"Уводи его в рокировку" if mine else "Вскрывай линии, пока он там"], 5.5, [king]))
		elif mine:
			options.append(_plan_item("король пока в центре. Готовь рокировку: выведи коня и слона с её стороны", 3.4, [king]))
	for sq: int in PositionFeatures.backward_pawns(pos, side):
		options.append(_plan_item("%s отстала, и защищать её придётся фигурами" % RuText.owned_at(pos, sq, hero), 4.2, [sq]))
	for sq: int in PositionFeatures.isolated_pawns(pos, side):
		options.append(_plan_item("%s изолирована: пешки её не поддержат" % RuText.owned_at(pos, sq, hero),
				4.0 if PositionFeatures.CENTER.has(sq) else 3.2, [sq]))
	for file: int in PositionFeatures.doubled_files(pos, side):
		options.append(_plan_item("%s пешки на линии %s сдвоены" % ["твои" if mine else "мои", "abcdefgh"[file]], 3.0, []))
	if not mine:
		for sq: int in range(16, 48):
			if pos.board[sq] == 0 and PositionFeatures.is_outpost(pos, sq, hero):
				options.append(_plan_item("поле %s: мои пешки его больше не прикроют, туда просится твой конь" % ChessRules.square_name(sq), 3.8, [sq]))
	return options


# --- План после дебюта -----------------------------------------------------

## Короткая карточка на три пункта: своя худшая фигура, слабое место соперника, нужны ли размены.
func opening_plan(pos: ChessRules, analysis: EngineResult) -> Array[Insight]:
	return [_plan_worst_piece(pos), _plan_target(pos), _plan_trades(pos, analysis)]


## Самое слабое поле или пешка соперника. Без явных слабостей — пешка, которую легче всего атаковать.
func _plan_target(pos: ChessRules) -> Insight:
	var foe: int = 1 - hero
	var options: Array[Insight] = _weak_points(pos, foe)
	var softest: int = -1
	var softest_cover: int = 99
	for sq: int in pos.pieces_of(foe, ChessRules.PAWN):
		var guards: PackedInt32Array = pos.attackers_of(sq, foe)
		if guards.size() == 1 and guards[0] == pos.king_sq[foe]:
			options.append(_plan_item("моя пешка %s рядом с королём: её держит только он. Наведи на неё две фигуры" % ChessRules.square_name(sq), 4.6, [sq]))
		var cover: int = guards.size() - pos.attackers_of(sq, hero).size()
		if cover < softest_cover:
			softest_cover = cover
			softest = sq
	var best: Insight = _heaviest(options)
	if best == null and softest >= 0:
		best = _plan_item("моя пешка %s: защитников у неё меньше, чем у остальных. Начни давить на неё" % ChessRules.square_name(softest), 1.0, [softest])
	elif best == null:
		best = _plan_item("пешек у меня нет, целься в короля", 1.0, [pos.king_sq[foe]])
	best.title = "Слабое место соперника"
	return best


## Насколько открыт король: чем больше, тем опаснее оставлять на доске ферзей.
static func _king_exposure(pos: ChessRules, color: int) -> int:
	var risk: int = 0 if PositionFeatures.has_castled_shape(pos, color) else 2
	if PositionFeatures.pawn_shield(pos, color) < 2:
		risk += 1
	return risk


## Выгодны ли размены сейчас: материал, безопасность королей, слабые пешки, простор — в этом порядке.
func _plan_trades(pos: ChessRules, analysis: EngineResult) -> Insight:
	var foe: int = 1 - hero
	var queens: bool = not pos.pieces_of(hero, ChessRules.QUEEN).is_empty() and not pos.pieces_of(foe, ChessRules.QUEEN).is_empty()
	var ahead: int = pos.material(hero) - pos.material(foe)
	var score: int = analysis.top_score() if analysis != null and analysis.has_lines() and pos.turn == hero else ahead
	var risk: int = _king_exposure(pos, hero) - _king_exposure(pos, foe)
	var my_weak: PackedInt32Array = PositionFeatures.isolated_pawns(pos, hero) + PositionFeatures.backward_pawns(pos, hero)
	var foe_weak: PackedInt32Array = PositionFeatures.isolated_pawns(pos, foe) + PositionFeatures.backward_pawns(pos, foe)
	var room: int = PositionFeatures.space(pos, hero) - PositionFeatures.space(pos, foe)
	var text: String = "размены ничего не решают: материал равный, короли укрыты. Меняй только свою худшую фигуру на мою хорошую"
	if queens:
		text = "размен ферзей сейчас ничего не решает: материал равный, короли укрыты. Меняй только свою худшую фигуру на мою хорошую"
	var squares: Array[int] = []
	if ahead >= 150 and score > 0:
		text = "меняйся охотно%s: материала у тебя больше, а с каждым разменом мне труднее запутать игру" % (", ферзей в первую очередь" if queens else "")
	elif ahead <= -150 and score < 0:
		text = "размены сейчас против тебя: материала меньше, и каждый приближает проигранное окончание%s" % (". Ферзя оставь, ищи игру против короля" if queens else "")
	elif queens and risk >= 2:
		text = "размен ферзей тебе выгоден: твой король укрыт хуже моего, а без ферзя напасть на него мне почти нечем"
	elif queens and risk <= -2:
		text = "ферзей не меняй: мой король укрыт хуже твоего, и с ферзём нападать на него намного легче"
	elif foe_weak.size() > my_weak.size():
		text = "меняй коней и слонов%s: моя пешка %s слабая, и чем меньше фигур, тем труднее мне её прикрыть" % [
				", размен ферзей тоже подойдёт" if queens else "", ChessRules.square_name(foe_weak[0])]
		squares = [foe_weak[0]]
	elif my_weak.size() > foe_weak.size():
		text = "лишних разменов избегай%s: твоя пешка %s слабая, в окончании её придётся защищать до конца" % [
				", ферзей тоже" if queens else "", ChessRules.square_name(my_weak[0])]
		squares = [my_weak[0]]
	elif room <= -3:
		text = "тебе тесно, поэтому разменяй одну-две лёгкие фигуры: остальным станет свободнее%s" % (". Ферзей менять необязательно" if queens else "")
	elif room >= 3:
		text = "держи фигуры на доске%s: места у тебя больше, а размены разгрузят мою тесную позицию" % (", ферзей тоже" if queens else "")
	var item: Insight = _plan_item(text, 1.0, squares)
	item.title = "Размены"
	return item


static func _plan_item(text: String, weight: float, squares: Array[int]) -> Insight:
	return Insight.create(&"plan", "", _sentence(text), Insight.POSITION, true, weight, PackedInt32Array(squares))


func _plan_worst_piece(pos: ChessRules) -> Insight:
	var worst: int = -1
	var worst_rate: float = 99.0
	for sq: int in 64:
		var piece: int = pos.board[sq]
		var kind: int = piece & 7
		if piece == 0 or (piece >> 3) != hero or kind < ChessRules.KNIGHT or kind > ChessRules.QUEEN:
			continue
		var typical: float = [0.0, 0.0, 5.0, 7.0, 7.0, 12.0][kind]
		var rate: float = float(PositionFeatures.safe_mobility(pos, sq)) / typical
		if kind == ChessRules.QUEEN or kind == ChessRules.ROOK and PositionFeatures.phase_of(pos) == PositionFeatures.Phase.OPENING:
			rate += 0.6
		if rate < worst_rate:
			worst_rate = rate
			worst = sq
	var item: Insight = _plan_item("фигур почти не осталось, работают король и пешки", 1.0, [])
	if worst >= 0:
		var moves: int = PositionFeatures.safe_mobility(pos, worst)
		var target: int = _better_square(pos, worst)
		var kind: int = pos.board[worst] & 7
		var text: String = "твой %s на %s" % [RuText.piece(kind), ChessRules.square_name(worst)]
		if RuText.feminine(kind):
			text = "твоя %s на %s" % [RuText.piece(kind), ChessRules.square_name(worst)]
		text += ": ходов нет совсем" if moves == 0 \
				else ": всего %d %s" % [moves, RuText.plural(moves, "доступное поле", "доступных поля", "доступных полей")]
		if worst_rate >= 1.0:
			text = "все фигуры при деле. Скромнее других стоит %s на %s" % [RuText.piece(kind), ChessRules.square_name(worst)]
		if target >= 0:
			text += ". Переведи %s на %s, там свободнее" % ["её" if RuText.feminine(kind) else "его", ChessRules.square_name(target)]
		elif worst_rate < 1.0:
			text += {ChessRules.KNIGHT: ". Сразу хорошего поля нет, сначала освободи ему дорогу",
					ChessRules.BISHOP: ". Открой ему диагональ ходом пешки",
					ChessRules.ROOK: ". Выведи её на линию, где нет твоих пешек"}.get(kind, "")
		item = _plan_item(text, 1.0, [worst])
		if target >= 0:
			item.arrows.append(Vector2i(worst, target))
	item.title = "Твоя худшая фигура"
	return item


## Безопасное поле, где фигуре заметно свободнее. Конь смотрит на два прыжка вперёд.
func _better_square(pos: ChessRules, sq: int) -> int:
	var work: ChessRules = pos if pos.turn == hero else pos.null_move_clone()
	if work == null:
		return -1
	var best: int = -1
	var best_value: float = float(PositionFeatures.safe_mobility(work, sq)) + 1.5
	for move: int in work.legal_moves_from(sq):
		if work.see(move) < 0:
			continue
		var to: int = ChessRules.move_to(move)
		work.apply(move)
		var value: float = float(PositionFeatures.safe_mobility(work, to))
		if PositionFeatures.is_outpost(work, to, hero):
			value += 4.0
		work.unapply()
		if value > best_value:
			best_value = value
			best = to
	return best


func _plan_goal(pos: ChessRules, analysis: EngineResult) -> Insight:
	var text: String = "держи фигуры под защитой и жди, где я ослаблюсь"
	var squares: PackedInt32Array = PackedInt32Array()
	if analysis != null and analysis.has_lines() and pos.turn == hero:
		var ideas: Array[Insight] = _insights_of_line(pos, analysis.lines[0].pv)
		var move: int = pos.move_from_uci(analysis.lines[0].best_move())
		var kind: int = pos.board[ChessRules.move_from(move)] & 7
		if analysis.top_score() > MATE_EDGE:
			text = "есть форсированный мат. Начни с шахов"
		elif not ideas.is_empty():
			text = "%s. Главную работу делает %s" % [ideas[0].title.to_lower(), RuText.piece(kind)]
			if ideas[0].skill != Insight.TACTICS:
				squares = ideas[0].squares
		elif move != 0:
			text = "улучшить позицию: сейчас полезнее всего ход, который делает %s" % RuText.piece(kind)
	var goal: Insight = _plan_item(text, 1.0, [])
	goal.squares = squares
	goal.title = "Ближайшая цель"
	return goal


# --- Итоги партии ----------------------------------------------------------

## Три главных урока: самые дорогие ошибки по разным темам, а если их мало — удачные находки.
func lessons(reviews: Array[MoveReview]) -> Array[Insight]:
	var bad: Array[MoveReview] = []
	var good: Array[MoveReview] = []
	for item: MoveReview in reviews:
		if not item.is_hero:
			continue
		if item.is_bad():
			bad.append(item)
		elif item.category in [Category.BRILLIANT, Category.EXCELLENT] and not item.insights.is_empty():
			good.append(item)
	bad.sort_custom(func(a: MoveReview, b: MoveReview) -> bool: return a.loss > b.loss)
	good.sort_custom(func(a: MoveReview, b: MoveReview) -> bool:
		return a.category < b.category or a.category == b.category and a.insights[0].weight > b.insights[0].weight)
	var result: Array[Insight] = []
	var used: Array[StringName] = []
	for item: MoveReview in bad:
		var theme: Insight = main_theme(item)
		var id: StringName = theme.id if theme != null else &"calculation"
		if used.has(id) or result.size() >= 3:
			continue
		used.append(id)
		var title: String = theme.title if theme != null else "Расчёт вариантов"
		var rule: String = RULES.get(id, "Перед каждым ходом проверь ответ соперника: шахи, взятия, угрозы.")
		var lesson: Insight = Insight.create(id, title, "Ход %d: %s. %s" % [item.move_number(), item.spoken, rule],
				theme.skill if theme != null else Insight.TACTICS, false, item.loss)
		lesson.squares = PackedInt32Array([item.ply])
		result.append(lesson)
	for item: MoveReview in good:
		var insight: Insight = item.insights[0]
		if result.size() >= 3 or used.has(insight.id) or not insight.good:
			continue
		used.append(insight.id)
		var lesson: Insight = Insight.create(insight.id, insight.title, "Ход %d: %s. Это получилось: %s." % [
				item.move_number(), item.spoken, insight.text], insight.skill, true, 1.0)
		lesson.squares = PackedInt32Array([item.ply])
		result.append(lesson)
	for spare: Array in [
			[&"check_first", "Порядок расчёта", "Перед каждым ходом смотри по порядку: шахи, взятия, угрозы — свои и соперника."],
			[&"worst_piece", "Худшая фигура", "Нет тактики — найди фигуру, которая не работает, и дай ей поле."],
			[&"time", "Доигрывай", "Чем длиннее партия, тем больше материала для разбора. Дойди в следующей хотя бы до эндшпиля."]]:
		if result.size() >= 3:
			break
		result.append(Insight.create(spare[0], spare[1], spare[2], Insight.POSITION, true, 0.0))
	return result


## Главная причина ошибки: чем её наказали, какой принцип нарушен или что упущено.
static func main_theme(item: MoveReview) -> Insight:
	if item.category == Category.MISSED_WIN and not item.missed.is_empty():
		return item.missed[0]
	if not item.punished.is_empty() and item.punished[0].skill == Insight.TACTICS and item.punished[0].weight >= 5.0:
		return item.punished[0]
	for insight: Insight in item.insights:
		if not insight.good and insight.weight >= 2.4:
			return insight
	return item.missed[0] if not item.missed.is_empty() else null

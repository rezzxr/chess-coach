class_name RezzxrCoach
extends RefCounted
## Тренер rezzxr: ставит ходу категорию по оценке движка и объясняет её простыми словами.

enum Category { BRILLIANT, EXCELLENT, GOOD, BOOK, INACCURACY, MISTAKE, BLUNDER, MISSED_WIN }

const TITLES: Array[String] = ["Бриллиантовый ход", "Отличный ход", "Хороший ход", "Книжный ход",
		"Неточность", "Ошибка", "Зевок", "Упущенная победа"]
const MARKS: Array[String] = ["!!", "!", "", "", "?!", "?", "??", "×"]

# Пороги — в процентах шансов на победу, которые ход отдал.
const LOSS_EXCELLENT: float = 1.0
const LOSS_GOOD: float = 5.0
const LOSS_MISTAKE: float = 10.0
const LOSS_BLUNDER: float = 20.0
const BOOK_TOLERANCE: float = 8.0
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

## Чистая функция: категория по оценкам движка и признакам хода.
## sacrifice — сколько сантипешек отдано, second_win — шансы второй линии, hidden — неочевидный тактический ресурс.
static func classify(score_before: int, score_after: int, is_best: bool, in_book: bool, sacrifice: int,
		second_win: float, hidden: bool, only_move: bool) -> Category:
	var win_before: float = EngineLine.score_to_win_percent(score_before)
	var win_after: float = EngineLine.score_to_win_percent(score_after)
	var lost: float = 0.0 if is_best else maxf(0.0, win_before - win_after)
	var had_mate: bool = score_before > MATE_EDGE
	var keeps_mate: bool = score_after > MATE_EDGE
	if not is_best and had_mate and not keeps_mate:
		if win_after < 40.0:
			return Category.BLUNDER
		var mate_in: int = (EngineLine.MATE_SCORE - score_before) / 10
		if mate_in <= 3 or win_after < 90.0:
			return Category.MISSED_WIN
		return Category.INACCURACY
	if in_book and lost < BOOK_TOLERANCE:
		return Category.BOOK
	if lost >= 15.0 and win_before >= 75.0 and win_after >= 40.0 and win_after < 75.0:
		return Category.MISSED_WIN
	if lost >= LOSS_BLUNDER:
		return Category.BLUNDER
	if lost >= LOSS_MISTAKE:
		return Category.MISTAKE
	if lost >= LOSS_GOOD:
		return Category.INACCURACY
	if only_move:
		return Category.GOOD
	var decided: bool = second_win >= 95.0 and not keeps_mate
	if lost < LOSS_EXCELLENT * 2.0 and win_after >= 45.0 and not decided:
		if sacrifice >= 200:
			return Category.BRILLIANT
		if hidden and win_after - second_win >= 25.0:
			return Category.BRILLIANT
	if lost < LOSS_EXCELLENT:
		return Category.EXCELLENT
	return Category.GOOD


# --- Разбор хода -----------------------------------------------------------

## analysis_after может быть null, если партия закончилась этим ходом.
func review(before: ChessRules, move: int, analysis_before: EngineResult, analysis_after: EngineResult) -> MoveReview:
	var after: ChessRules = before.clone()
	after.make_move(move)
	var item: MoveReview = MoveReview.new()
	item.move = move
	item.uci = ChessRules.move_to_uci(move)
	item.label = RuText.move_label(before, move)
	item.is_hero = before.turn == hero
	item.before_fen = before.to_fen()
	item.after_fen = after.to_fen()
	item.score_before = analysis_before.top_score()
	item.depth = analysis_before.depth
	item.from_stockfish = analysis_before.from_stockfish
	if analysis_before.has_lines():
		item.best_uci = analysis_before.lines[0].best_move()
		item.best_line = analysis_before.lines[0].pv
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
	var first: String = RuText.describe_move(before, item.move, hero)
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


## « и напал на пешку e5» — только новые и настоящие цели.
func _attack_tail(before: ChessRules, after: ChessRules, item: MoveReview) -> String:
	var from: int = ChessRules.move_from(item.move)
	var to: int = ChessRules.move_to(item.move)
	if ChessRules.move_flag(item.move) == ChessRules.FLAG_CASTLE:
		return ""
	var known: PackedInt32Array = before.attacks_from(from)
	var names: PackedStringArray = PackedStringArray()
	for sq: int in after.attacks_from(to):
		var piece: int = after.board[sq]
		if piece == 0 or (piece >> 3) == before.turn or known.has(sq):
			continue
		var undefended: bool = after.attackers_of(sq, 1 - before.turn).is_empty()
		if undefended or ChessRules.PIECE_VALUES[piece & 7] > ChessRules.PIECE_VALUES[after.board[to] & 7]:
			names.append(RuText.owned_at(after, sq, hero, RuText.Case.ACC))
	if names.is_empty() or after.capture_gain(to, 1 - before.turn) > 0:
		return ""
	return " и %s на %s" % ["напала" if RuText.feminine(after.board[to] & 7) else "напал", RuText.join(names.slice(0, 2))]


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
	var source: String = "Stockfish" if item.from_stockfish else "Резервный движок"
	if item.uci == item.best_uci:
		parts.append("Это и есть первый выбор: %s на глубине %d ставит его выше остальных." % [source, item.depth])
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
		parts.append("Оценка: %s после лучшего хода и %s после сыгранного." % [
				EngineLine.format_score(item.score_before), EngineLine.format_score(item.score_after)])
	else:
		var diff: int = item.score_before - item.score_after
		if diff < 30:
			parts.append("Разница почти незаметна: оба хода играбельны, выбор — дело вкуса.")
		else:
			parts.append("Разница в оценке вместе с позицией — %s: %s после лучшего хода и %s после сыгранного." % [RuText.material_words(diff),
					EngineLine.format_score(item.score_before), EngineLine.format_score(item.score_after)])
	return "\n".join(parts)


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


## Три пункта: главная слабость, худшая фигура, ближайшая цель. Элемент — [заголовок, текст, поля].
func explain_plan(pos: ChessRules, analysis: EngineResult) -> Array[Insight]:
	return [_plan_weakness(pos), _plan_worst_piece(pos), _plan_goal(pos, analysis)]


func _plan_weakness(pos: ChessRules) -> Insight:
	var foe: int = 1 - hero
	var options: Array[Insight] = []
	for side: int in [hero, foe] as Array[int]:
		var mine: bool = side == hero
		var loose: Dictionary[int, int] = pos.hanging_pieces(side)
		for sq: int in loose:
			if loose[sq] >= 100:
				options.append(_plan_item("%s под боем. %s" % [RuText.owned_at(pos, sq, hero),
						"Реши это первым делом" if mine else "Проверь, можно ли забрать"], 8.0 + float(loose[sq]) / 200.0, [sq]))
		if PositionFeatures.back_rank_weak(pos, side):
			options.append(_plan_item("последняя горизонталь у %s: у короля нет форточки" % ("тебя" if mine else "меня"),
					5.0, [pos.king_sq[side]]))
		var king_file: int = pos.king_sq[side] & 7
		if king_file >= 3 and king_file <= 4 and PositionFeatures.phase_of(pos) != PositionFeatures.Phase.ENDGAME:
			if pos.fullmove > 7:
				options.append(_plan_item("%s король застрял в центре. %s" % ["твой" if mine else "мой",
						"Уводи его в рокировку" if mine else "Вскрывай линии, пока он там"], 5.5, [pos.king_sq[side]]))
			elif mine:
				options.append(_plan_item("король пока в центре. Готовь рокировку: выведи коня и слона с её стороны", 3.4, [pos.king_sq[side]]))
		for sq: int in PositionFeatures.backward_pawns(pos, side):
			options.append(_plan_item("%s отстала, и защищать её придётся фигурами" % RuText.owned_at(pos, sq, hero), 4.2, [sq]))
		for sq: int in PositionFeatures.isolated_pawns(pos, side):
			options.append(_plan_item("%s изолирована: пешки её не поддержат" % RuText.owned_at(pos, sq, hero),
					4.0 if PositionFeatures.CENTER.has(sq) else 3.2, [sq]))
		for file: int in PositionFeatures.doubled_files(pos, side):
			options.append(_plan_item("%s пешки на линии %s сдвоены" % ["твои" if mine else "мои", "abcdefgh"[file]], 3.0, []))
	for sq: int in range(16, 48):
		if (pos.board[sq] >> 3) != hero and PositionFeatures.is_outpost(pos, sq, hero) and pos.board[sq] == 0:
			options.append(_plan_item("поле %s: мои пешки его больше не прикроют, туда просится твой конь" % ChessRules.square_name(sq), 3.8, [sq]))
	var best: Insight = _plan_item("явных слабостей нет: пешки целы, фигуры под защитой. Улучшай положение фигур", 0.0, [])
	for option: Insight in options:
		if option.weight > best.weight:
			best = option
	best.title = "Главная слабость"
	return best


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
		var text: String = "%s: %s" % [RuText.piece_at(pos, worst), "ходов нет совсем" if moves == 0
				else "всего %d %s" % [moves, RuText.plural(moves, "доступное поле", "доступных поля", "доступных полей")]]
		if worst_rate >= 1.0:
			text = "все фигуры при деле. Скромнее других стоит %s" % RuText.piece_at(pos, worst)
		if target >= 0:
			text += ". Место получше — %s" % ChessRules.square_name(target)
		item = _plan_item(text, 1.0, [worst])
		if target >= 0:
			item.arrows.append(Vector2i(worst, target))
	item.title = "Худшая фигура"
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
		var lesson: Insight = Insight.create(id, title, "Ход %d, %s. %s" % [item.move_number(), item.label, rule],
				theme.skill if theme != null else Insight.TACTICS, false, item.loss)
		lesson.squares = PackedInt32Array([item.ply])
		result.append(lesson)
	for item: MoveReview in good:
		var insight: Insight = item.insights[0]
		if result.size() >= 3 or used.has(insight.id) or not insight.good:
			continue
		used.append(insight.id)
		var lesson: Insight = Insight.create(insight.id, insight.title, "Ход %d, %s. Это получилось: %s." % [
				item.move_number(), item.label, insight.text], insight.skill, true, 1.0)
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

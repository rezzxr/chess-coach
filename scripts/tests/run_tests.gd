extends SceneTree
## Проверки без окна. Запуск из папки проекта:
##   godot --headless --path . --script res://scripts/tests/run_tests.gd
## Код возврата 0 — всё прошло, 1 — есть ошибки.

const TEST_SAVE: String = "user://test_progress.json"

var _passed: int = 0
var _failed: int = 0
var _group: String = ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var started: int = Time.get_ticks_msec()
	_perft()
	_special_moves()
	_game_ends()
	_fen_and_notation()
	_exchange()
	_classifier()
	_tactics()
	_principles()
	_openings()
	_review_texts()
	_teaching()
	await _engine_errors()
	_xp()
	_training_list()
	_session()
	_undo_stack()
	_premoves()
	_clocks()
	_hunt_choice()
	_sounds()
	_scenes()
	_unpacking()
	await _download()
	await _bridge()
	if StockfishBridge.find_engine() != "":
		await _full_game()
		await _undo_game()
		await _hunt_game()
		await _blitz_game()
	else:
		print("    настоящие партии пропущены: Stockfish не найден, и это честно")
	print("\nПройдено: %d, ошибок: %d, время: %.1f с" % [_passed, _failed, float(Time.get_ticks_msec() - started) / 1000.0])
	quit(1 if _failed > 0 else 0)


# --- Мелкие помощники ------------------------------------------------------

func _start(group: String) -> void:
	_group = group
	print("· ", group)


func _check(condition: bool, what: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		printerr("  НЕ ПРОШЛО [%s] %s" % [_group, what])


func _equal(actual: Variant, expected: Variant, what: String) -> void:
	_check(actual == expected, "%s: получено %s, ожидалось %s" % [what, actual, expected])


func _play(pos: ChessRules, moves: String) -> bool:
	for uci: String in moves.split(" ", false):
		var move: int = pos.move_from_uci(uci)
		if move == 0:
			return false
		pos.make_move(move)
	return true


func _line(cp: int, pv: String, mate: int = 0, depth: int = 18) -> EngineLine:
	return EngineLine.create(cp, mate, depth, pv.split(" ", false))


func _result(lines: Array[EngineLine]) -> EngineResult:
	var result: EngineResult = EngineResult.new()
	result.lines = lines
	result.depth = 18
	result.finished = true
	result.from_stockfish = true
	return result


# --- Правила ---------------------------------------------------------------

func _perft() -> void:
	_start("Генератор ходов (perft)")
	var cases: Array[Array] = [
		[ChessRules.START_FEN, 3, 8902],
		["r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", 3, 97862],
		["8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", 4, 43238],
		["r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", 3, 9467],
		["rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", 3, 62379],
		["r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10", 2, 2079],
	]
	for item: Array in cases:
		var pos: ChessRules = ChessRules.new(item[0])
		_equal(pos.perft(item[1]), item[2], item[0])
		_equal(pos.to_fen(), item[0], "позиция восстановилась после перебора")


func _special_moves() -> void:
	_start("Рокировка, взятие на проходе, превращение")
	var pos: ChessRules = ChessRules.new("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
	_check(pos.move_from_uci("e1g1") != 0 and pos.move_from_uci("e1c1") != 0, "обе рокировки доступны")
	_check(_play(pos, "e1g1"), "рокировка сделана")
	_equal(pos.to_fen(), "r3k2r/8/8/8/8/8/8/R4RK1 b kq - 1 1", "ладья перешла на f1")
	_equal(ChessRules.new("r3kr2/8/8/8/8/8/8/R3K2R w KQq - 0 1").move_from_uci("e1g1"), 0, "через битое поле нельзя")
	_check(ChessRules.new("1r2k3/8/8/8/8/8/8/R3K3 w Q - 0 1").move_from_uci("e1c1") != 0, "битое b1 длинной рокировке не мешает")
	_equal(ChessRules.new("4k3/8/8/8/8/8/4r3/R3K2R w KQ - 0 1").move_from_uci("e1g1"), 0, "из-под шаха нельзя")
	pos = ChessRules.new("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
	_play(pos, "a1a8")
	_equal(pos.to_fen().get_slice(" ", 2), "Kk", "взятие ладьи снимает право на рокировку у обоих")

	pos = ChessRules.new()
	_check(_play(pos, "e2e4 a7a6 e4e5 d7d5 e5d6"), "взятие на проходе")
	_equal(pos.board[ChessRules.square_index("d5")], 0, "пешка d5 снята")
	pos.undo_move()
	_check(pos.board[ChessRules.square_index("d5")] != 0, "отмена вернула пешку")
	_equal(ChessRules.new("8/8/8/8/k2Pp2Q/8/8/3K4 b - d3 0 1").move_from_uci("e4d3"), 0, "взятие на проходе не открывает своего короля")

	pos = ChessRules.new("8/P6k/8/8/8/8/8/K7 w - - 0 1")
	_equal(pos.legal_moves_from(ChessRules.square_index("a7")).size(), 4, "четыре превращения")
	_play(pos, "a7a8n")
	_equal(pos.board[ChessRules.square_index("a8")] & 7, ChessRules.KNIGHT, "превращение в коня")


func _game_ends() -> void:
	_start("Окончание партии")
	var pos: ChessRules = ChessRules.new()
	_play(pos, "f2f3 e7e5 g2g4 d8h4")
	_equal(pos.outcome(), ChessRules.Outcome.CHECKMATE, "мат в два хода")
	_equal(ChessRules.new("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1").outcome(), ChessRules.Outcome.STALEMATE, "пат")
	pos = ChessRules.new()
	_play(pos, "g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1")
	_equal(pos.outcome(), ChessRules.Outcome.ONGOING, "позиция была дважды")
	_play(pos, "f6g8")
	_equal(pos.outcome(), ChessRules.Outcome.THREEFOLD, "троекратное повторение")
	pos = ChessRules.new("8/8/4k3/8/8/4K3/8/R7 w - - 99 80")
	_equal(pos.outcome(), ChessRules.Outcome.ONGOING, "99 полуходов")
	_play(pos, "a1a2")
	_equal(pos.outcome(), ChessRules.Outcome.FIFTY_MOVES, "правило 50 ходов")
	_equal(ChessRules.new("7k/5K2/6Q1/8/8/8/8/8 b - - 100 90").outcome(), ChessRules.Outcome.STALEMATE, "пат важнее счётчика")
	for fen: String in ["8/8/4k3/8/8/4K3/8/8 w - - 0 1", "8/8/4k3/8/8/4K1N1/8/8 w - - 0 1", "8/8/4k1b1/8/8/4K1B1/8/8 w - - 0 1"]:
		var expected: bool = not fen.contains("b1") or ChessRules.is_light_square(ChessRules.square_index("g6")) \
				== ChessRules.is_light_square(ChessRules.square_index("g3"))
		_equal(ChessRules.new(fen).is_insufficient_material(), expected, "материал: " + fen)
	_check(not ChessRules.new("8/8/4k3/8/8/4KNN1/8/8 w - - 0 1").is_insufficient_material(), "два коня — ещё не ничья")


func _fen_and_notation() -> void:
	_start("FEN и запись ходов")
	var pos: ChessRules = ChessRules.new()
	for bad: String in ["", "8/8/8/8/8/8/8/8 w - - 0 1", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBN w KQkq - 0 1",
			"4k3/8/8/8/8/8/8/4K2R x - - 0 1", "4k3/8/8/8/8/8/4R3/4K3 w - - 0 1", "P3k3/8/8/8/8/8/8/4K3 w - - 0 1"]:
		_check(not pos.load_fen(bad) and pos.last_error != "", "отвергнута строка «%s»" % bad)
	pos = ChessRules.new("r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 4 4")
	_equal(pos.move_to_san(pos.move_from_uci("f3f7")), "Qxf7#", "мат в записи")
	pos = ChessRules.new("4k3/8/8/8/8/8/4K3/R6R w - - 0 1")
	_equal(pos.move_to_san(pos.move_from_uci("a1d1")), "Rad1", "уточнение ладьи")
	pos = ChessRules.new("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3")
	_equal(ChessRules.move_to_uci(pos.move_from_san("Bb5")), "f1b5", "чтение записи")
	_equal(RuText.move_label(pos, pos.move_from_uci("f3e5")), "Конь f3×e5", "подпись хода")


func _exchange() -> void:
	_start("Размены и висячие фигуры")
	var pos: ChessRules = ChessRules.new("4k3/8/4p3/3p4/8/8/8/3QK3 w - - 0 1")
	_check(pos.see(pos.move_from_uci("d1d5")) < -700, "ферзь берёт защищённую пешку")
	pos = ChessRules.new("4k3/8/8/3n4/8/8/8/3QK3 w - - 0 1")
	_check(pos.hanging_pieces(ChessRules.BLACK).has(ChessRules.square_index("d5")), "конь висит")
	pos = ChessRules.new("4k3/8/4p3/3n4/8/8/8/3QK3 w - - 0 1")
	_check(not pos.hanging_pieces(ChessRules.BLACK).has(ChessRules.square_index("d5")), "защищённый конь не висит")


# --- Тренер ----------------------------------------------------------------

func _classifier() -> void:
	_start("Классификатор ходов")
	var c: Dictionary = RezzxrCoach.Category
	# оценка до, после, лучший, книга, жертва, шансы второй линии, скрытый ресурс, единственный ход
	var cases: Array[Array] = [
		[40, 40, true, false, 0, 50.0, false, false, "EXCELLENT"],
		[40, 20, false, false, 0, 52.0, false, false, "GOOD"],
		[30, 20, false, true, 0, 50.0, false, false, "BOOK"],
		[30, -500, false, true, 0, 50.0, false, false, "BLUNDER"],
		[30, -50, false, false, 0, 50.0, false, false, "INACCURACY"],
		[30, -130, false, false, 0, 50.0, false, false, "MISTAKE"],
		[30, -400, false, false, 0, 50.0, false, false, "BLUNDER"],
		[600, 20, false, false, 0, 80.0, false, false, "BLUNDER"],
		[EngineLine.MATE_SCORE - 20, 150, false, false, 0, 60.0, false, false, "BLUNDER"],
		[EngineLine.MATE_SCORE - 20, -300, false, false, 0, 60.0, false, false, "BLUNDER"],
		[300, 300, true, false, 500, 55.0, false, false, "BRILLIANT"],
		[300, 300, true, false, 0, 40.0, true, false, "BRILLIANT"],
		[900, 900, true, false, 500, 97.0, false, false, "EXCELLENT"],
		[20, 20, true, false, 0, 0.0, false, true, "GOOD"],
		[-900, -900, true, false, 500, 2.0, false, false, "EXCELLENT"],
		[100, 85, false, false, 0, 50.0, false, false, "EXCELLENT"],
		[100, 84, false, false, 0, 50.0, false, false, "GOOD"],
		[300, 250, false, false, 0, 50.0, false, false, "GOOD"],
		[300, 249, false, false, 0, 50.0, false, false, "INACCURACY"],
		[400, 290, false, false, 0, 50.0, false, false, "INACCURACY"],
		[400, 289, false, false, 0, 50.0, false, false, "MISTAKE"],
		[500, 260, false, false, 0, 50.0, false, false, "MISTAKE"],
		[500, 259, false, false, 0, 50.0, false, false, "BLUNDER"],
	]
	for item: Array in cases:
		var got: int = RezzxrCoach.classify(item[0], item[1], item[2], item[3], item[4], item[5], item[6], item[7])
		_equal(c.find_key(got), item[8], "оценка %d → %d" % [item[0], item[1]])
	_check(absf(EngineLine.score_to_win_percent(0) - 50.0) < 0.01, "равная позиция — 50%")
	_check(EngineLine.score_to_win_percent(300) > 70.0 and EngineLine.score_to_win_percent(-300) < 30.0, "кривая шансов")


func _has_motif(fen: String, uci: String, id: StringName, reply: String = "") -> bool:
	var before: ChessRules = ChessRules.new(fen)
	var move: int = before.move_from_uci(uci)
	if move == 0:
		_check(false, "ход %s невозможен в %s" % [uci, fen])
		return false
	var after: ChessRules = before.clone()
	after.make_move(move)
	var book: BookKnowledge = BookKnowledge.new()
	book.hero = before.turn
	var found: PackedStringArray = PackedStringArray()
	for item: Insight in book.compare(before, move, after, reply.split(" ", false)):
		if item.id == id:
			return true
		found.append(item.id)
	print("    найдено вместо «%s»: %s" % [id, found])
	return false


func _tactics() -> void:
	_start("Тактические мотивы")
	for item: Array in TestPositions.TACTICS:
		_check(_has_motif(item[0], item[1], item[2], item[3]), "%s после %s" % [item[2], item[1]])
	# Промежуточный ход виден только вместе с предыдущим ходом соперника.
	var before: ChessRules = ChessRules.new("6k1/5pp1/7p/8/1b6/2N5/1P3PPP/3R2K1 b - - 0 1")
	_play(before, "b4c3")
	var after: ChessRules = before.clone()
	_play(after, "d1d8")
	var found: Array[Insight] = TacticsDetector.new().detect(before, before.move_from_uci("d1d8"), after,
			PackedStringArray(["g8h7", "b2c3"]))
	_check(found.any(func(item: Insight) -> bool: return item.id == &"intermediate"), "intermediate после d1d8")
	# Конь взял пешку и погиб — это не равный размен; взятие коня за коня — равный.
	for item: Array in [["r1bqkb1r/pppppppp/7n/3PPn2/5PP1/2N5/PPP4P/R1BQKBNR b KQkq - 0 7", "h6g4", "d1g4", "выиграл материал"],
			["r1bqkbnr/pppp1ppp/2n5/4p3/3NP3/8/PPPP1PPP/RNBQKB1R b KQkq - 0 3", "c6d4", "d1h5", ""],
			["6k1/5pp1/7p/8/1b6/2N5/1P3PPP/3R2K1 b - - 0 1", "b4c3", "b2c3", "размен завершён"],
			["rnbqkbnr/ppp1pppp/8/8/8/5p2/PPPPBPPP/RNBQ1RK1 b kq - 0 4", "f3e2", "d1e2", "вернул только часть"]] as Array[Array]:
		before.load_fen(item[0])
		_play(before, item[1])
		after = before.clone()
		_play(after, item[2])
		found = TacticsDetector.new().detect(before, before.move_from_uci(item[2]), after, PackedStringArray())
		var texts: PackedStringArray = PackedStringArray()
		for insight: Insight in found:
			if insight.id == &"recapture":
				texts.append(insight.text)
		_check(texts.is_empty() if item[3] == "" else "".join(texts).contains(item[3]), "взятие в ответ %s: %s" % [item[2], texts])


func _principles() -> void:
	_start("Принципы дебюта, позиции и эндшпиля")
	for item: Array in TestPositions.PRINCIPLES:
		_check(_has_motif(item[0], item[1], item[2], item[3]), "%s после %s" % [item[2], item[1]])
	_check(not _has_motif("R7/6k1/8/8/8/6K1/7p/8 b - - 0 60", "h2h1q", &"defended", ""), "превращение пешки — не «защита от угрозы»")


func _openings() -> void:
	_start("Дерево дебютов")
	var book: BookKnowledge = BookKnowledge.new()
	_check(book.size() > 500, "позиций в дереве: %d" % book.size())
	var pos: ChessRules = ChessRules.new()
	_check(book.is_book_move(pos, pos.move_from_uci("e2e4")), "e2–e4 — книга")
	_check(not book.is_book_move(pos, pos.move_from_uci("h2h4")), "h2–h4 — не книга")
	_play(pos, "e2e4 e7e5 g1f3 b8c6 f1c4")
	_check(book.opening_title(pos).contains("тальян"), "итальянская партия: «%s»" % book.opening_title(pos))


func _review_texts() -> void:
	_start("Разбор хода словами")
	var coach: RezzxrCoach = RezzxrCoach.new()
	var before: ChessRules = ChessRules.new("r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/8/PPPP1PPP/RNBQK1NR w KQkq - 2 3")
	# Ферзь встал под взятие: проверяем категорию, угрозу, подсказку и сравнение.
	var move: int = before.move_from_uci("d1h5")
	var analysis: EngineResult = _result([_line(30, "g1f3 g8f6 d2d3"), _line(20, "b1c3 g8f6"), _line(-10, "d1h5 g7g6")])
	var after: EngineResult = _result([_line(40, "g7g6 h5f3 g8f6")])
	var review: MoveReview = coach.review(before, move, analysis, after)
	_check(review.is_bad(), "ранний выход ферзя отмечен как неточность: %s" % RezzxrCoach.TITLES[review.category])
	for text: String in [review.explanation, review.threat_text, review.hint, review.why]:
		_check(text.length() > 20, "текст есть: «%s»" % text)
		_check(not text.contains("%s") and not text.contains("%d"), "нет незаполненных мест: «%s»" % text)
		var letters: RegEx = RegEx.create_from_string("\\b[KQRBN]x?[a-h][1-8]")
		_check(letters.search(text) == null, "нет голой нотации: «%s»" % text)
	_check(not review.hint.contains("f3"), "подсказка не выдаёт ответ: «%s»" % review.hint)
	_check(review.accepted.has("g1f3") and not review.accepted.has("d1h5"), "список верных ответов")
	_check(review.better_text.length() > 20 and review.facts_text.length() > 20
			and review.next_text.length() > 20 and review.check_text.length() > 20, "четыре блока после хода заполнены")
	_check(review.cp_loss > 0 and review.lines_before.size() == 3, "потеря в сантипешках и три линии на месте")
	_equal(coach.explain_plan(before, analysis).size(), 3, "план из трёх пунктов")
	_equal(coach.lessons([review] as Array[MoveReview]).size(), 3, "три урока")

	# Взятие в ответ — конец размена, а не «незащищённая фигура».
	var trade: ChessRules = ChessRules.new()
	_play(trade, "e2e4 e7e5 g1f3 d7d6 d2d4 c8g4 d4e5 g4f3")
	_check(trade.last_move_was_capture(), "последний ход был взятием")
	var back: MoveReview = coach.review(trade, trade.move_from_uci("d1f3"), _result([_line(170, "d1f3 d6e5")]), _result([_line(-170, "d6e5")]))
	_check(back.explanation.contains("Взятие в ответ") and not back.explanation.contains("Незащищённая"), "размен назван разменом: «%s»" % back.explanation)

	# Мат фигурой под боем — не жертва.
	var final: ChessRules = ChessRules.new("rn1q1bnr/ppp1kBpp/3p2p1/4N3/4P3/2N5/PPPP1PPP/R1BbK2R w KQ - 1 7")
	var mate: MoveReview = coach.review(final, final.move_from_uci("c3d5"), _result([_line(0, "c3d5", 1)]), null)
	_equal(mate.category, RezzxrCoach.Category.EXCELLENT, "мат в один ход: отличный, не бриллиантовый")
	_check(not mate.explanation.contains("Материал здесь отдан"), "про жертву не сказано: «%s»" % mate.explanation)

	# Идея дебюта звучит один раз — когда дебют определился.
	var opening: ChessRules = ChessRules.new()
	_play(opening, "e2e4 e7e5")
	var knight: MoveReview = coach.review(opening, opening.move_from_uci("g1f3"), _result([_line(30, "g1f3 b8c6")]), _result([_line(-30, "b8c6")]))
	_equal(knight.category, RezzxrCoach.Category.BOOK, "ход из дебютной базы")
	_check(not knight.explanation.contains("Дальше выводи коня"), "совет не повторяется после хода: «%s»" % knight.explanation)


# --- Обучение прямо в партии -----------------------------------------------

func _teaching() -> void:
	_start("Объяснения, наказание, угроза и план")
	var coach: RezzxrCoach = RezzxrCoach.new()
	var quiet_open: ChessRules = ChessRules.new()
	_play(quiet_open, "e2e4 e7e5 g1f3 b8c6")
	var bishop: MoveReview = coach.review(quiet_open, quiet_open.move_from_uci("f1c4"), _result([_line(30, "f1c4 f8c5")]), _result([_line(-30, "f8c5")]))
	_check(bishop.explanation.begins_with("Твой слон вышел с f1 на c4 и нацелился на слабую пешку f7 рядом с моим королём"), "слово за слово: «%s»" % bishop.explanation)

	# Конь взял защищённую пешку: разыгрывается три полухода, назван подаренный конь.
	var fen: String = "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3"
	var story: Refutation = coach.refute(fen, "f3e5", PackedStringArray(["c6e5", "d2d4", "e5c6", "d4d5"]), PackedStringArray(["f1b5"]), -200)
	_equal(story.frames.size(), 5, "кадры: до ошибки, после неё и три полухода")
	_equal(story.steps.size(), 3, "слова к трём полуходам")
	_equal(story.frames[2].rules.board[ChessRules.square_index("e5")], ChessRules.KNIGHT + ChessRules.BLACK_BIT, "на доске опровержение Stockfish")
	_check(story.verdict.contains("подарил своего коня на e5") and story.verdict.contains("пешку"), "назван подарок: «%s»" % story.verdict)
	_equal(story.lost_square, ChessRules.square_index("e5"), "подарок отмечен на доске")
	_check(story.better.contains("с f1 на b5"), "лучший ход словами: «%s»" % story.better)
	story = coach.refute("6k1/5ppp/8/8/8/8/r4PPP/1R4K1 w - - 0 1", "b1c1", PackedStringArray(["h7h6", "h2h3"]), PackedStringArray(["b1b8"]), 0)
	_check(story.verdict.contains("поле h6") and story.lost_square == ChessRules.square_index("h6"), "без потерь названо поле: «%s»" % story.verdict)
	story = coach.refute("6k1/5ppp/8/8/8/8/r4PPP/1R4K1 w - - 0 1", "b1c1", PackedStringArray(["a2a1", "h2h3", "a1c1"]), PackedStringArray(["b1b8"]), -EngineLine.MATE_SCORE + 20)
	_check(story.verdict.contains("мат в 2 хода"), "назван мат: «%s»" % story.verdict)

	# Угроза: взятие, мат, пустая и шах.
	var pos: ChessRules = ChessRules.new("4k3/8/8/8/1b6/2N5/8/4K3 w - - 0 1")
	var threat: Insight = coach.danger(pos, _result([_line(10, "c3e4 b4e1")]), _result([_line(330, "b4c3 e1d1 e8d7")]))
	_check(threat.text.begins_with("Если пропустишь ход — соперник заберёт твоего коня на c3") and not threat.good, "угроза словами: «%s»" % threat.text)
	_equal(threat.arrows, [Vector2i(ChessRules.square_index("b4"), ChessRules.square_index("c3"))] as Array[Vector2i], "стрелка угрозы")
	threat = coach.danger(pos, _result([_line(0, "c3e4")]), _result([_line(0, "b4c5 e1d1", 1)]))
	_check(threat.text.contains("мат в 1 ход"), "угроза мата: «%s»" % threat.text)
	threat = coach.danger(pos, _result([_line(0, "c3e4")]), _result([_line(10, "b4c5 e1d1")]))
	_check(threat.good and threat.arrows.is_empty() and threat.text.contains("Прямой угрозы нет"), "без угрозы не пугаем: «%s»" % threat.text)
	threat = coach.danger_of_check(ChessRules.new("4k3/8/8/8/1b6/8/8/4K3 w - - 0 1"))
	_check(threat.text.contains("слон с b4"), "шах назван: «%s»" % threat.text)

	# Смысл линии одним словом: развитие, взятие, рокировка.
	_equal(coach.line_intent(ChessRules.new(), "g1f3").id, &"development", "выход коня — развитие")
	_equal(coach.line_intent(ChessRules.new("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 0 3"), "f3e5").id, &"attack", "конь бьёт пешку — выигрыш материала")
	_equal(coach.line_intent(ChessRules.new("r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w KQkq - 0 1"), "e1g1").id, &"defence", "рокировка — защита")

	# План после дебюта.
	var middle: ChessRules = ChessRules.new("r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7")
	var plan: Array[Insight] = coach.opening_plan(middle, _result([_line(20, "c1g5")]))
	_equal(plan.map(func(item: Insight) -> String: return item.title), ["Твоя худшая фигура", "Слабое место соперника", "Размены"], "три пункта плана")
	for item: Insight in plan:
		_check(item.text.length() > 20 and not item.text.contains("%"), "%s: «%s»" % [item.title, item.text])
	var ahead: Insight = coach.opening_plan(ChessRules.new("r1b2rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7"), _result([_line(900, "c1g5")]))[2]
	_check(ahead.text.contains("Меняйся охотно"), "с перевесом размены хороши: «%s»" % ahead.text)
	_check(coach.book.has_continuation(ChessRules.new()) and not coach.book.has_continuation(middle.null_move_clone()), "конец дебютной базы виден")

	# С какого места доигрывать окончание.
	var game: GameSession = GameSession.new()
	for uci: String in "e2e4 d7d6 d2d4 e7e5 d4e5 d6e5 d1d8 e8d8 g1f3".split(" "):
		game.push(game.position.move_from_uci(uci))
	_equal(game.ending_ply(), 8, "окончание — сразу после размена ферзей")
	game.rewind(6)
	_equal(game.ending_ply(), -1, "с ферзями окончания ещё нет")


## Список «Мои ошибки»: ошибки вперемешку со спокойными позициями и без подсказок.
func _training_list() -> void:
	_start("Мои ошибки: без подсказок и вперемешку")
	DirAccess.remove_absolute(TEST_SAVE)
	var xp: XPManager = XPManager.new(TEST_SAVE)
	var fens: PackedStringArray = PackedStringArray()
	var walk: ChessRules = ChessRules.new()
	for uci: String in "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 e1g1 g8f6".split(" "):
		fens.append(walk.to_fen())
		walk.make_move(walk.move_from_uci(uci))
	for i: int in fens.size():
		var review: MoveReview = _fake_review(RezzxrCoach.Category.BLUNDER if i < 3 else RezzxrCoach.Category.GOOD, fens[i])
		review.reply_line = PackedStringArray(["e7e5", "g1f3"])
		_check(xp.add_mistake(review) if i < 3 else xp.add_quiet(review), "позиция %d отложена" % i)
	_check(not xp.add_quiet(_fake_review(RezzxrCoach.Category.GOOD, fens[0])), "одна позиция дважды не нужна")
	_equal([xp.open_mistakes(), xp.total_mistakes(), xp.mistakes.size()], [3, 3, 8], "спокойные в счёт ошибок не идут")
	var order: PackedInt32Array = xp.training_order()
	_equal(order.size(), 6, "на три ошибки — три спокойных позиции")
	_equal(order, xp.training_order(), "порядок не прыгает")
	var bad: Dictionary = {}
	for item: Dictionary in xp.mistakes:
		if not item.get("quiet", false):
			bad = item
	_equal(bad["refutation"], ["e7e5", "g1f3"], "наказание сохранено вместе с позицией")
	_check(bad.has_all(["fen", "played", "best", "score_after"]), "есть всё, чтобы показать ошибку снова")
	var shown: String = MistakesPage.describe(bad)
	_check(shown.contains("ход 1") and not shown.contains("Расч") and not shown.contains(RezzxrCoach.TITLES[bad["category"]]), "в списке нет намёка: «%s»" % shown)
	var steps: int = 0
	var index: int = -1
	while xp.open_mistakes() > 0 and steps < 20:
		index = xp.next_training(index)
		_check(index >= 0, "следующая позиция есть")
		if index < 0:
			break
		var gained: int = xp.register_mistake_attempt(index, true, false)
		_equal(gained, 0 if xp.is_quiet(index) else XPManager.XP_MISTAKE_SOLVED, "опыт только за ошибки")
		steps += 1
	_equal([xp.open_mistakes(), xp.next_training(index)], [0, -1], "ошибки решены, тренировка кончилась")
	var loaded: XPManager = XPManager.new(TEST_SAVE)
	loaded.load_progress()
	_equal([loaded.total_mistakes(), loaded.mistakes.size()], [3, 8], "спокойные позиции сохраняются отдельно")

	# Выбор силы из прежней версии не возвращается со старым файлом.
	var file: FileAccess = FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	file.store_string("{\"xp\": 5, \"settings\": {\"opponent_elo\": 1200, \"hunt\": true}}")
	file.close()
	loaded.load_progress()
	_check(not loaded.settings.has("opponent_elo") and loaded.settings["hunt"] == true, "старая настройка силы отброшена")
	DirAccess.remove_absolute(TEST_SAVE)
	xp.free()
	loaded.free()


# --- Движок ----------------------------------------------------------------

func _engine_errors() -> void:
	_start("Без настоящего Stockfish нет ни хода, ни молчаливой подмены")
	var candidates: PackedStringArray = StockfishBridge.candidate_paths()
	_check(candidates.has(ProjectSettings.globalize_path("res://bin/stockfish.exe")), "путь res://bin/stockfish.exe проверяется")
	_check(candidates.has(OS.get_executable_path().get_base_dir().path_join("bin/stockfish.exe")), "путь рядом с игрой тоже проверяется")
	var bridge: StockfishBridge = _new_bridge()
	bridge.start("res://project.godot")
	var waited_ms: int = 0
	while bridge.status.link == EngineStatus.Link.CONNECTING and waited_ms < 10_000:
		await create_timer(0.1).timeout
		waited_ms += 100
	_equal(bridge.status.link, EngineStatus.Link.BROKEN, "негодный файл: поломка, а не запасной движок")
	_check(not bridge.ready_for_work, "мост без Stockfish к работе не готов")
	_check(bridge.status.warning().contains("не отвечает"), "причина показана: %s" % bridge.status.warning())
	var logged: bool = false
	for entry: String in bridge.diagnostics:
		if entry.contains("project.godot"):
			logged = true
	_check(logged, "каждый проверенный путь записан в журнал диагностики")
	var arrived: Array[bool] = [false]
	bridge.finished.connect(func(_result: EngineResult) -> void: arrived[0] = true)
	bridge.analyse(ChessRules.START_FEN, PackedStringArray(), EngineJob.Kind.ANALYSIS, 6, 600)
	await create_timer(1.5).timeout
	_check(not arrived[0], "без Stockfish результат не приходит и не выдумывается")
	bridge.stop()
	bridge.queue_free()
	await process_frame


func _new_bridge() -> StockfishBridge:
	var bridge: StockfishBridge = StockfishBridge.new()
	root.add_child(bridge)
	return bridge


func _bridge() -> void:
	_start("Мост к движку")
	var path: String = StockfishBridge.find_engine()
	var folders: PackedStringArray = StockfishBridge.search_folders()
	_check(folders.has(ProjectSettings.globalize_path("res://bin")), "движок ищется в res://bin")
	_check(folders.has(ProjectSettings.globalize_path("user://stockfish")), "движок ищется в user://stockfish")
	print("    движок: ", path if path != "" else "stockfish не найден")
	var bridge: StockfishBridge = _new_bridge()
	bridge.start()
	var waited_ms: int = 0
	while bridge.status.link == EngineStatus.Link.CONNECTING and waited_ms < 15_000:
		await create_timer(0.1).timeout
		waited_ms += 100
	if path == "":
		_equal(bridge.status.link, EngineStatus.Link.MISSING, "файла нет: статус «не найден», а не подмена")
		_check(not bridge.ready_for_work, "мост без файла к работе не готов")
		_check(not bridge.status.is_stockfish, "статус не притворяется настоящим Stockfish")
		_check(bridge.status.warning().contains("stockfish.exe"), "про файл сказано прямо: %s" % bridge.status.warning())
		var logged_missing: bool = false
		for entry: String in bridge.diagnostics:
			if entry.contains("stockfish.exe"):
				logged_missing = true
		_check(logged_missing, "проверенные пути записаны в диагностику")
		bridge.stop()
		bridge.queue_free()
		await process_frame
		return
	_equal(bridge.status.link, EngineStatus.Link.STOCKFISH, "настоящий Stockfish на связи")
	_check(bridge.status.is_stockfish and bridge.ready_for_work, "мост готов к работе")
	var id: int = bridge.analyse(ChessRules.START_FEN, PackedStringArray(["e2e4", "e7e5"]), EngineJob.Kind.ANALYSIS, 12, 1500)
	var result: EngineResult = await bridge.finished
	_equal(result.job_id, id, "ответ на своё задание")
	_equal(result.lines.size(), 3, "три линии")
	_check(result.from_stockfish, "анализ от настоящего Stockfish")
	_equal(bridge.status.badge(), "rezzxr · Stockfish 2500 Elo", "значок движка")
	_equal(bridge.status.warning(), "", "предупреждать не о чем")
	print("    ", bridge.status.badge(), ", глубина ", result.depth, ", PID ", bridge.status.pid)
	_check(bridge.status.pid > 0, "телеметрия: настоящий PID процесса")
	_check(bridge.status.last_bestmove.begins_with("bestmove "), "телеметрия: сырая строка «%s»" % bridge.status.last_bestmove)
	var sent: PackedStringArray = bridge.status.startup_commands
	print("    отправлено при запуске: ", ", ".join(sent))
	_equal(sent.slice(0, 6), PackedStringArray(["uci", "setoption name Threads value 2",
			"setoption name Hash value 128", "setoption name MultiPV value 3",
			"setoption name UCI_LimitStrength value true", "setoption name UCI_Elo value 2500"]), "команды запуска ровно по спецификации")
	# Отменённый поиск не должен присылать результат.
	bridge.analyse(ChessRules.START_FEN, PackedStringArray(), EngineJob.Kind.ANALYSIS, 40, 20_000)
	await create_timer(0.3).timeout
	bridge.cancel_all()
	var asked: int = Time.get_ticks_msec()
	var next: int = bridge.request_reply(ChessRules.START_FEN, PackedStringArray())
	result = await bridge.finished
	_equal(result.job_id, next, "устаревший поиск отброшен")
	_check(ChessRules.new().move_from_uci(result.best_move) != 0, "ответ — возможный ход")
	_check(Time.get_ticks_msec() - asked < 3000, "отмена быстрая: %d мс" % (Time.get_ticks_msec() - asked))
	bridge.stop()
	bridge.stop()
	bridge.queue_free()
	await process_frame


# --- Прогресс --------------------------------------------------------------

func _fake_review(category: RezzxrCoach.Category, fen: String = ChessRules.START_FEN) -> MoveReview:
	var review: MoveReview = MoveReview.new()
	review.category = category
	review.before_fen = fen
	review.uci = "a2a3"
	review.best_uci = "e2e4"
	review.accepted = PackedStringArray(["e2e4", "d2d4"])
	return review


func _xp() -> void:
	_start("Опыт и сохранение")
	DirAccess.remove_absolute(TEST_SAVE)
	var xp: XPManager = XPManager.new(TEST_SAVE)
	var c: Dictionary = RezzxrCoach.Category
	_equal(xp.register_move(_fake_review(c["BRILLIANT"])), XPManager.XP_BRILLIANT, "бриллиантовый ход")
	_equal(xp.register_move(_fake_review(c["EXCELLENT"])), XPManager.XP_EXCELLENT, "отличный ход")
	_equal(xp.register_move(_fake_review(c["EXCELLENT"])), 9, "третий подряд — множитель 1.1")
	_equal(xp.register_move(_fake_review(c["BLUNDER"])), 0, "за зевок опыта нет")
	_equal(xp.streak, 0, "зевок обнуляет серию")
	_equal(XPManager.streak_multiplier(50), 2.0, "множитель ограничен")
	_equal(xp.register_takeback(true, true, false), XPManager.XP_TAKEBACK, "исправил с первой попытки")
	_equal(xp.register_takeback(true, false, false), 0, "вторая попытка — без опыта")
	_equal(xp.register_takeback(true, true, true), 0, "после ответа — без опыта")
	_equal(xp.register_game_reviewed(6), 0, "короткая партия — без опыта")
	_equal(xp.register_game_reviewed(40), XPManager.XP_GAME_REVIEWED, "партия с разбором")
	_check(xp.add_mistake(_fake_review(c["BLUNDER"])), "ошибка сохранена")
	_check(not xp.add_mistake(_fake_review(c["BLUNDER"])), "повтор не сохраняется")
	_check(not xp.add_mistake(_fake_review(c["GOOD"])), "хороший ход не сохраняется")
	_equal(xp.register_mistake_attempt(0, false, false), 0, "неверное решение")
	_equal(xp.register_mistake_attempt(0, true, false), XPManager.XP_MISTAKE_SOLVED, "ошибка решена")
	_equal(xp.register_mistake_attempt(0, true, false), 0, "второй раз за то же не платим")
	_equal(XPManager.xp_for_level(1), 0, "первый уровень с нуля")
	_equal(XPManager.xp_for_level(2), 100, "второй уровень")
	_equal(xp.level(), 2, "уровень по сумме %d" % xp.xp)

	var tactic: MoveReview = _fake_review(c["EXCELLENT"])
	tactic.insights = [Insight.create(&"fork", "Вилка", "", Insight.TACTICS, true, 8.0)]
	var before: float = xp.skills[&"tactics"]
	xp.register_move(tactic)
	_check(xp.skills[&"tactics"] > before, "найденная вилка растит тактику")

	var loaded: XPManager = XPManager.new(TEST_SAVE)
	_check(loaded.load_progress(), "файл прочитан")
	_equal(loaded.xp, xp.xp, "опыт сохранился")
	_equal(loaded.mistakes.size(), 1, "ошибки сохранились")
	_equal(loaded.mistakes[0]["solved"], true, "решение сохранилось")
	_check(absf(loaded.skills[&"tactics"] - xp.skills[&"tactics"]) < 0.001, "навыки сохранились")
	var broken: FileAccess = FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	broken.store_string("{\"xp\": 12")
	broken.close()
	_check(not loaded.load_progress() and loaded.xp == 0 and loaded.last_load_error != "", "повреждённый файл не роняет игру")
	_check(FileAccess.file_exists(TEST_SAVE + ".broken"), "копия повреждённого файла отложена")
	DirAccess.remove_absolute(TEST_SAVE + ".broken")
	DirAccess.remove_absolute(TEST_SAVE)
	xp.free()
	loaded.free()


# --- Партия ----------------------------------------------------------------

func _session() -> void:
	_start("Запись партии")
	var game: GameSession = GameSession.new()
	for uci: String in ["e2e4", "e7e5", "g1f3", "b8c6"]:
		game.push(game.position.move_from_uci(uci))
	_check(game.pgn().contains("1. e4 e5 2. Nf3 Nc6 *"), "PGN")
	game.rewind(2)
	_equal(game.ply(), 2, "откат")
	_equal(game.position.to_fen(), game.position_at(2).to_fen(), "позиция после отката")
	_check(game.is_hero_turn() and game.is_hero_ply(0) and not game.is_hero_ply(1), "очередь хода")


## Всё, что должно вернуться вместе с позицией.
func _snapshot_of(game: GameSession) -> Array:
	var pos: ChessRules = game.position
	return [pos.to_fen(), pos.castling, pos.ep_square, pos.halfmove, pos.fullmove, pos.key, pos.key_history.duplicate(), pos.repetition_count(),
			pos.last_move(), pos.outcome(), game.captured.duplicate(), game.uci_moves.duplicate(), game.is_over()]


## Каждый полуход каждого сценария отменяется назад до начала, а потом играется снова.
func _undo_stack() -> void:
	_start("Отмена хода: стек состояний")
	var scenarios: Array[Array] = [
		["обычные ходы и взятия", ChessRules.START_FEN, "e2e4 d7d5 e4d5 d8d5 b1c3 d5e5"],
		["рокировки обеих сторон", ChessRules.START_FEN, "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 e1g1 g8f6 d2d3 e8g8"],
		["взятие на проходе", ChessRules.START_FEN, "e2e4 a7a6 e4e5 d7d5 e5d6 c7d6"],
		["превращение со взятием", "1n5k/P7/8/8/8/8/7K/8 w - - 7 40", "a7b8n h8g7 b8c6"],
		["шах и мат", ChessRules.START_FEN, "e2e4 e7e5 d1h5 b8c6 f1c4 g8f6 h5f7"],
		["пат", "7k/5Q2/8/6K1/8/8/8/8 w - - 3 60", "f7g6"],
		["троекратное повторение", ChessRules.START_FEN, "g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8"],
		["правило 50 ходов", "8/8/4k3/8/8/4K3/4R3/8 w - - 99 80", "e3d3"]]
	for scenario: Array in scenarios:
		var game: GameSession = GameSession.new(scenario[1])
		var before: Array[Array] = [_snapshot_of(game)]
		for uci: String in str(scenario[2]).split(" "):
			game.push(game.position.move_from_uci(uci))
			before.append(_snapshot_of(game))
		var line: PackedStringArray = game.uci_moves.duplicate()
		var exact: bool = true
		for at: int in range(line.size() - 1, -1, -1):
			game.rewind(at)
			exact = exact and _snapshot_of(game) == before[at] and game.snapshots.size() == at
		_check(exact, "%s: каждый шаг назад точный" % scenario[0])
		for uci: String in line:
			game.push(game.position.move_from_uci(uci))
		_check(_snapshot_of(game) == before[-1], "%s: после отмены играется так же" % scenario[0])

	var white: GameSession = GameSession.new()
	_equal(white.undo_ply(), -1, "в начале отменять нечего")
	for uci: String in ["e2e4", "e7e5", "g1f3"]:
		white.push(white.position.move_from_uci(uci))
	_equal(white.undo_ply(), 2, "пока соперник думает — отменяется свой ход")
	white.push(white.position.move_from_uci("b8c6"))
	_equal(white.undo_ply(), 2, "после ответа — свой ход вместе с ответом")
	white.resigned = true
	_equal(white.undo_ply(), 4, "после сдачи отменяется только сдача")
	white.rewind(4)
	_check(not white.is_over() and white.ply() == 4, "партия продолжается")
	white.push(white.position.move_from_uci("f1c4"))
	white.resigned = true
	_equal(white.undo_ply(), 4, "сдался на ходу соперника — возвращается свой ход")
	var black: GameSession = GameSession.new(ChessRules.START_FEN, ChessRules.BLACK)
	black.push(black.position.move_from_uci("e2e4"))
	_equal(black.undo_ply(), -1, "за чёрных первый ход соперника не отменяется")


func _until_state(game: GameController, state: GameController.State) -> void:
	while game.state != state:
		await game.state_changed


## Отмена в живой партии: во время проверки, во время ответа, после ошибки, после мата и сдачи.
func _undo_game() -> void:
	_start("Отмена хода: живая партия")
	DirAccess.remove_absolute(TEST_SAVE)
	var bridge: StockfishBridge = _new_bridge()
	var xp: XPManager = XPManager.new(TEST_SAVE)
	root.add_child(xp)
	var game: GameController = GameController.new()
	game.bridge = bridge
	game.xp = xp
	game.pause_on_mistakes = false
	root.add_child(game)
	bridge.start()
	var clock: ChessClock = ChessClock.new(600_000)
	game.new_game(ChessRules.WHITE, ChessRules.START_FEN, clock)
	_check(not game.can_undo() and not game.undo(), "до первого хода отменять нечего")

	game.play_move(game.session.position.move_from_uci("e2e4"))
	_equal(game.state, GameController.State.CHECKING, "ход проверяется")
	_check(game.undo(), "отмена во время проверки")
	_equal(game.session.position.to_fen(), ChessRules.START_FEN, "начальная позиция")
	_equal(game.state, GameController.State.HERO_TURN, "снова ход ученика")
	await create_timer(1.0).timeout
	_equal([game.session.ply(), game.session.reviews.size()], [0, 0], "запоздавший разбор не пришёл")

	game.play_move(game.session.position.move_from_uci("e2e4"))
	await _until_state(game, GameController.State.REPLYING)
	while game._reply_job < 0 and game.state == GameController.State.REPLYING:
		await process_frame
	_check(game._reply_job >= 0, "rezzxr считает ответ")
	_check(game.undo(), "отмена, пока rezzxr думает")
	_equal(game.session.ply(), 0, "взят назад только ход ученика")
	await create_timer(2.0).timeout
	_equal([game.session.ply(), game.state], [0, GameController.State.HERO_TURN], "запоздавший ответ отброшен")

	# Опыт за тот же номер хода второй раз не начисляется.
	var earned: int = xp.xp
	for uci: String in ["e2e4", "g1f3", "f1c4"]:
		game.play_move(game.session.position.move_from_uci(uci))
		await _until_state(game, GameController.State.HERO_TURN)
		if uci == "e2e4":
			_equal(xp.xp, earned, "за повторённый ход опыта нет")
	_equal(game.session.ply(), 6, "сыграно три хода")
	_check(game.session.reviews.has(2), "карточка второго хода есть")
	clock.remaining[0] = 100_000.0
	for expected: int in [4, 2, 0] as Array[int]:
		_check(game.undo() and game.session.ply() == expected, "отмена до полухода %d" % expected)
		_equal(game.session.position.to_fen(), game.session.position_at(expected).to_fen(), "позиция совпала")
		_check(game.session.last_hero_review() == game.session.reviews.get(expected - 2), "снова видна прежняя карточка")
	_check(not game.can_undo(), "дальше начала не отмотать")
	_equal(clock.remaining[0], 600_000.0, "часы вернулись вместе с ходом")

	# Мат, пат и сдача.
	game.new_game(ChessRules.WHITE, "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1")
	game.play_move(game.session.position.move_from_uci("a1a8"))
	await _until_state(game, GameController.State.OVER)
	_check(game.undo() and game.state == GameController.State.HERO_TURN and not game.session.is_over(), "мат отменён, партия идёт")
	game.new_game(ChessRules.WHITE, "7k/5Q2/8/6K1/8/8/8/8 w - - 3 60")
	game.play_move(game.session.position.move_from_uci("f7g6"))
	await _until_state(game, GameController.State.OVER)
	var stale: MoveReview = game.session.last_hero_review()
	_check(stale != null and stale.is_serious(), "пат в выигранной позиции — ошибка")
	if stale != null:
		var story: Refutation = game.coach.refute(stale.before_fen, stale.uci, stale.reply_line, stale.best_line, stale.score_after)
		_check(story.verdict.contains("ничью") and story.frames.size() == 2, "подарена ничья: «%s»" % story.verdict)
	_check(game.undo() and not game.session.is_over(), "пат отменён")
	game.resign()
	_check(game.undo() and game.state == GameController.State.HERO_TURN and game.session.ply() == 0, "сдача отменена")

	# Окончание из своей партии.
	game.new_game(ChessRules.BLACK, "8/5pk1/8/8/8/8/5PK1/4R3 w - - 0 40")
	game.resign()
	_check(game.play_ending() and game.ending and game.session.hero == ChessRules.BLACK, "окончание начато тем же цветом")
	_equal(game.session.base_fen, "8/5pk1/8/8/8/8/5PK1/4R3 w - - 0 40", "с той же позиции")
	game.queue_free()
	bridge.queue_free()
	xp.queue_free()
	await process_frame
	DirAccess.remove_absolute(TEST_SAVE)


## Настоящая партия через GameController: ход, разбор, ответ, зевок, переигровка, «Мои ошибки».
func _full_game() -> void:
	_start("Партия целиком: контроллер, движок и опыт")
	DirAccess.remove_absolute(TEST_SAVE)
	var bridge: StockfishBridge = _new_bridge()
	var xp: XPManager = XPManager.new(TEST_SAVE)
	root.add_child(xp)
	var game: GameController = GameController.new()
	game.bridge = bridge
	game.xp = xp
	root.add_child(game)
	bridge.start()
	game.new_game(ChessRules.WHITE, "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2")
	_equal(game.state, GameController.State.HERO_TURN, "ход ученика")
	_check(not game.play_move(ChessRules.encode_move(0, 63)), "невозможный ход отклонён")
	_check(game.play_move(game.session.position.move_from_uci("g1f3")), "ход принят")
	var review: MoveReview = await game.review_ready
	_check(not review.is_bad(), "развитие коня — не ошибка: %s" % RezzxrCoach.TITLES[review.category])
	while game.state != GameController.State.HERO_TURN:
		await game.state_changed
	_equal(game.session.ply(), 2, "rezzxr ответил")

	# Зевок: конь бьёт защищённую пешку или уходит под бой.
	game.new_game(ChessRules.WHITE, "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3")
	game.play_move(game.session.position.move_from_uci("f3e5"))
	review = await game.review_ready
	_check(review.is_serious(), "потеря коня — серьёзная ошибка: %s" % RezzxrCoach.TITLES[review.category])
	if game.state == GameController.State.CHECKING:
		await game.state_changed
	_equal(game.state, GameController.State.PAUSED, "игра остановлена")
	_equal(xp.mistakes.size(), 1, "ошибка сохранена")
	_check(game.can_retry(), "можно переиграть")
	game.start_retry()
	_equal(game.session.ply(), 0, "ход взят назад")
	var earned: int = xp.xp
	game.play_move(game.session.position.move_from_uci(review.best_uci))
	var outcome: Array = await game.retry_finished
	_check(outcome[0] and outcome[1] == XPManager.XP_TAKEBACK, "исправление засчитано: %s" % [outcome])
	_equal(xp.xp, earned + XPManager.XP_TAKEBACK, "опыт только за исправление")

	game.start_training(0)
	_check(game.is_training() and game.can_move(), "тренировка началась")
	game.play_move(game.training.position.move_from_uci(xp.mistakes[0]["best"]))
	outcome = await game.training_finished
	_check(outcome[0] and outcome[1] == XPManager.XP_MISTAKE_SOLVED, "своя ошибка решена: %s" % [outcome])
	game.leave_training()
	_check(not game.is_training() and game.session.ply() >= 1, "партия продолжается с того же места")
	game.resign()
	_equal(game.state, GameController.State.OVER, "партия сдана")
	_equal(game.finish_review().size(), 3, "три урока")
	game.queue_free()
	bridge.queue_free()
	xp.queue_free()
	await process_frame
	DirAccess.remove_absolute(TEST_SAVE)


# --- Премувы ---------------------------------------------------------------

func _squares(names: String) -> PackedInt32Array:
	var list: PackedInt32Array = PackedInt32Array()
	for square: String in names.split(" ", false):
		list.append(ChessRules.square_index(square))
	list.sort()
	return list


func _premoves() -> void:
	_start("Премувы")
	var sq: Callable = ChessRules.square_index
	var pos: ChessRules = ChessRules.new()
	_play(pos, "e2e4")
	_equal(PremoveQueue.targets(pos, pos.board, sq.call("g1"), 0), _squares("e2 f3 h3"), "цели коня вместе с занятым полем")
	_equal(PremoveQueue.targets(pos, pos.board, sq.call("d2"), 0), _squares("c3 d3 d4 e3"), "пешка: ход, прыжок и оба взятия")
	_equal(PremoveQueue.targets(pos, pos.board, sq.call("e7"), 0).size(), 0, "чужую фигуру трогать нельзя")

	var queue: PremoveQueue = PremoveQueue.new()
	queue.add(sq.call("g1"), sq.call("f3"))
	queue.add(sq.call("f1"), sq.call("c4"))
	queue.add(sq.call("e1"), sq.call("g1"))
	_check(not queue.add(sq.call("d2"), sq.call("d4")), "четвёртый премув не принимается")
	var planned: PackedInt32Array = queue.planned_board(pos, 0)
	_check(planned[sq.call("g1")] == ChessRules.KING and planned[sq.call("f1")] == ChessRules.ROOK \
			and planned[sq.call("f3")] == ChessRules.KNIGHT and planned[sq.call("h1")] == 0, "доска после всей очереди, с рокировкой")
	for reply: String in ["e7e5", "b8c6", "f8c5"]:
		_play(pos, reply)
		var move: int = queue.take_next(pos)
		_check(move != 0, "премув после %s законен" % reply)
		pos.make_move(move)
	_check(queue.is_empty() and pos.board[sq.call("g1")] == ChessRules.KING, "три премува подряд, последний — рокировка")

	pos.load_fen("4k3/8/8/8/8/8/4r3/R3K3 b Q - 0 1")
	queue.add(sq.call("a1"), sq.call("a8"))
	queue.add(sq.call("a8"), sq.call("b8"))
	_play(pos, "e2h2")
	_check(queue.take_next(pos) != 0 and queue.items.size() == 1, "первый сыграл, второй ждёт")
	queue.clear()
	pos.load_fen("4k3/8/8/8/7r/8/8/R3K3 b - - 0 1")
	queue.add(sq.call("a1"), sq.call("a8"))
	queue.add(sq.call("a8"), sq.call("b8"))
	_play(pos, "h4h1")
	_equal(queue.take_next(pos), 0, "под шахом чужой ход ладьёй невозможен")
	_check(queue.is_empty(), "невозможный премув сбрасывает всю очередь")

	pos.load_fen("7k/P7/8/8/8/8/8/K7 b - - 0 1")
	queue.add(sq.call("a7"), sq.call("a8"))
	_play(pos, "h8g8")
	_equal(ChessRules.move_promo(queue.take_next(pos)), ChessRules.QUEEN, "превращение по умолчанию в ферзя")
	queue.add(sq.call("a7"), sq.call("a8"), ChessRules.KNIGHT)
	_equal(ChessRules.move_promo(queue.take_next(pos)), ChessRules.KNIGHT, "выбранная фигура превращения")
	_check(PremoveQueue.promotes(pos.board, sq.call("a7"), sq.call("a8")), "превращение распознаётся")


# --- Часы ------------------------------------------------------------------

func _clocks() -> void:
	_start("Часы и флажок")
	var setup: GameSetup = GameSetup.new()
	_check(setup.make_clock() == null, "без часов")
	setup.time = "3+2"
	var clock: ChessClock = setup.make_clock()
	clock.remember_start()
	_equal(clock.remaining[0], 180_000.0, "три минуты")
	_check(not clock.tick(0, 5000.0), "флажок ещё стоит")
	clock.press(0, 0)
	_equal(clock.remaining[0], 177_000.0, "добавка две секунды")
	clock.tick(1, 30_000.0)
	clock.press(1, 1)
	clock.tick(0, 60_000.0)
	clock.rewind(2)
	_equal(clock.remaining, PackedFloat64Array([177_000.0, 152_000.0]), "переигровка возвращает время")
	_check(clock.tick(0, 999_999.0) and clock.remaining[0] == 0.0, "флажок упал")
	_equal(ChessClock.format(245_000.0), "4:05", "минуты и секунды")
	_equal(ChessClock.format(9_350.0), "0:09.4", "десятые в конце")
	_equal(ChessClock.format(0.0), "0:00.0", "ноль")

	var game: GameSession = GameSession.new()
	game.flagged = ChessRules.WHITE
	_check(game.is_over() and game.result_code() == "0-1" and game.loser() == ChessRules.WHITE, "просрочка — поражение")
	game = GameSession.new("4k3/8/8/8/8/8/P7/4K3 w - - 0 1")
	game.flagged = ChessRules.WHITE
	_check(game.result_code() == "1/2-1/2" and game.loser() < 0, "просрочка против одинокого короля — ничья")
	game = GameSession.new()
	game.push(game.position.move_from_uci("a2a4"))
	game.flagged = ChessRules.BLACK
	_check(game.is_over(), "флажок упал после хода")
	game.rewind(0)
	_check(not game.is_over(), "переигровка поднимает флажок")


# --- Охота на зевок --------------------------------------------------------

func _hunt_choice() -> void:
	_start("Охота на зевок: выбор ошибки")
	var hunt: BlunderHunt = BlunderHunt.new()
	hunt.arm()
	_check(not hunt.is_running(), "взведена, но ещё не идёт")
	hunt.start(12)
	_check(not hunt.tick(14.9) and hunt.phase == BlunderHunt.Phase.ACTIVE, "14,9 секунды — ещё можно")
	_check(hunt.tick(0.2) and hunt.phase == BlunderHunt.Phase.LATE, "15 секунд вышли")
	_check(not hunt.tick(1.0), "срок истекает один раз")

	# Конь может взять защищённую пешку e5: жадный, понятный и плохой ход.
	var pos: ChessRules = ChessRules.new("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3")
	var lines: Array[EngineLine] = [_line(30, "f1b5 a7a6"), _line(20, "b1c3 g8f6"), _line(-15, "h2h4 d7d5"),
			_line(-250, "f3e5 c6e5"), _line(-900, "d1e2 c6d4")]
	for step: int in 10:
		var picked: EngineLine = BlunderHunt.pick(pos, lines, float(step) / 10.0)
		_check(picked != null and picked.best_move() == "f3e5", "выбран человеческий зевок, а не мелочь и не самоубийство")
	_check(BlunderHunt.pick(pos, lines.slice(0, 3), 0.5) == null, "нет подходящей ошибки — нет и охоты")
	_check(BlunderHunt.pick(pos, [_line(900, "f1b5 a7a6"), _line(800, "b1c3 g8f6"), _line(300, "f3e5 c6e5")], 0.5) == null, "в решённой позиции не подставляюсь")
	_check(not BlunderHunt.is_suitable(pos, 4), "в дебюте охоты нет")
	_check(BlunderHunt.is_suitable(pos, 14), "в миттельшпиле можно")
	_check(BlunderHunt.human_appeal(pos, pos.move_from_uci("f3e5")) > BlunderHunt.human_appeal(pos, pos.move_from_uci("h1g1")), "взятие естественнее бессмысленного хода")


## Полный круг: rezzxr ошибается нарочно, ученик наказывает вовремя и получает двойной бонус.
func _hunt_game() -> void:
	_start("Охота на зевок: партия")
	DirAccess.remove_absolute(TEST_SAVE)
	var bridge: StockfishBridge = _new_bridge()
	var xp: XPManager = XPManager.new(TEST_SAVE)
	root.add_child(xp)
	var game: GameController = GameController.new()
	game.bridge = bridge
	game.xp = xp
	root.add_child(game)
	bridge.start()
	_equal(XPManager.XP_HUNT, XPManager.XP_TAKEBACK * 2, "награда вдвое больше обычного бонуса")
	# rezzxr играет чёрными и бросает пешку e5; ошибка подставляется напрямую, без случайности.
	# Размен на d4 — неверный ответ, взятие на e5 — верный.
	for answer: String in ["f3d4", "f3e5"]:
		game.new_game(ChessRules.WHITE, "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/3P1N2/PPP2PPP/RNBQKB1R b KQkq - 0 3")
		while game.state != GameController.State.REPLYING:
			await game.state_changed
		game._reset_jobs()
		var survey: EngineResult = _result([_line(20, "g8f6 b1c3"), _line(10, "f8c5 c2c3"), _line(-190, "c6d4 f3e5")])
		var started: Array[bool] = [false]
		game.hunt_started.connect(func() -> void: started[0] = true, CONNECT_ONE_SHOT)
		game._play_mistake(survey)
		_check(started[0] and game.is_hunting() and game.hunt.phase == BlunderHunt.Phase.ACTIVE, "отсчёт пошёл")
		_equal(game.session.uci_moves[-1], "c6d4", "сыграна выбранная ошибка")
		_check(game.can_move(), "ход ученика")
		game.play_move(game.session.position.move_from_uci(answer))
		var outcome: Array = await game.hunt_finished
		var right: bool = answer == "f3e5"
		_check(outcome[0] == right and outcome[1] and outcome[2] == (XPManager.XP_HUNT if right else 0), "ответ %s: %s" % [answer, outcome])
		_check(not game.is_hunting(), "охота закончена")
	game.queue_free()
	bridge.queue_free()
	xp.queue_free()
	await process_frame
	DirAccess.remove_absolute(TEST_SAVE)


# --- Блиц ------------------------------------------------------------------

func _blitz_game() -> void:
	_start("Блиц: часы, молчание по ходу партии и разбор после неё")
	DirAccess.remove_absolute(TEST_SAVE)
	var bridge: StockfishBridge = _new_bridge()
	var xp: XPManager = XPManager.new(TEST_SAVE)
	root.add_child(xp)
	var game: GameController = GameController.new()
	game.bridge = bridge
	game.xp = xp
	root.add_child(game)
	bridge.start()
	var clock: ChessClock = ChessClock.new(180_000, 2000)
	game.new_game(ChessRules.WHITE, ChessRules.START_FEN, clock, true)
	var spoken: Array[int] = [0]
	game.review_ready.connect(func(_review: MoveReview) -> void: spoken[0] += 1)
	for uci: String in ["e2e4", "d1h5", "h5f7"]:
		while game.state != GameController.State.HERO_TURN:
			await game.state_changed
		var move: int = game.session.position.move_from_uci(uci)
		if move == 0:
			move = game.session.position.legal_moves()[0]
		_check(game.play_move(move), "ход %s принят" % uci)
		_check(game.state == GameController.State.REPLYING or game.session.is_over(), "ответ готовится без проверки хода")
	_equal(spoken[0], 0, "по ходу партии тренер молчит")
	_equal(game.session.analyses.size(), 0, "анализа по ходу партии нет")
	if not game.session.is_over():
		while game.state != GameController.State.HERO_TURN:
			await game.state_changed
	await create_timer(0.2).timeout
	_check(clock.remaining[0] < 186_000.0 and clock.remaining[0] > 170_000.0, "часы идут: %.0f мс" % clock.remaining[0])
	_equal(game.running_side(), ChessRules.WHITE, "идут часы ученика")
	clock.remaining[0] = 1.0
	await game.game_over
	_equal(game.session.flagged, ChessRules.WHITE, "флажок упал")
	_check(not game.can_retry(), "в блице ходы не переигрываются")
	await game.postgame_finished
	_equal(game.session.reviews.size(), game.session.ply(), "после партии разобран каждый ход")
	_check(xp.mistakes.size() > 0, "зевки из блица попали в «Мои ошибки»")
	_equal(game.finish_review().size(), 3, "три урока")
	game.queue_free()
	bridge.queue_free()
	xp.queue_free()
	await process_frame
	DirAccess.remove_absolute(TEST_SAVE)


# --- Звук и сцены ----------------------------------------------------------

func _sounds() -> void:
	_start("Звуки")
	var sounds: Dictionary[StringName, PackedVector2Array] = Sfx.synthesize()
	for id: StringName in [&"move", &"capture", &"castle", &"check", &"premove", &"premove_cancel", &"brilliant", &"blunder"] as Array[StringName]:
		var peak: float = 0.0
		for frame: Vector2 in sounds[id]:
			peak = maxf(peak, absf(frame.x))
		_check(peak > 0.1 and peak <= 1.0, "%s слышен и не перегружен: %.2f" % [id, peak])
		_check(float(sounds[id].size()) / Sfx.RATE < Sfx.BUFFER_SECONDS, "%s помещается в буфер" % id)
	_check(sounds[&"move"] != sounds[&"capture"] and sounds[&"castle"] != sounds[&"check"], "щелчки различаются")


func _scenes() -> void:
	_start("Сцены")
	_equal(ProjectSettings.get_setting("application/run/main_scene"), "res://scenes/main_menu.tscn", "игра начинается с меню")
	_equal(ProjectSettings.get_setting("display/window/size/viewport_width"), 1920, "ширина окна 1920")
	_equal(ProjectSettings.get_setting("display/window/size/viewport_height"), 1080, "высота окна 1080")
	_equal(ProjectSettings.get_setting("display/window/size/window_width_override"), 1920, "переопределение ширины окна")
	_equal(ProjectSettings.get_setting("display/window/size/window_height_override"), 1080, "переопределение высоты окна")
	_equal(ProjectSettings.get_setting("display/window/stretch/mode"), "canvas_items", "растяжение canvas_items")
	_equal(ProjectSettings.get_setting("display/window/stretch/aspect"), "expand", "растяжение expand")
	for path: String in ["res://scenes/main_menu.tscn", "res://scenes/main.tscn", "res://scenes/settings_page.tscn", "res://scenes/mistakes_page.tscn"]:
		var scene: PackedScene = load(path)
		_check(scene != null and scene.can_instantiate(), "%s загружается" % path)
		var state: SceneState = scene.get_state()
		for i: int in state.get_node_count():
			var node_name: String = state.get_node_name(i)
			var suspicious: bool = node_name.contains("Strength") or node_name.contains("Elo")
			for j: int in state.get_node_property_count(i):
				var value: Variant = state.get_node_property_value(i, j)
				suspicious = suspicious or value is String and str(value).contains("Elo")
				# Ползунок разрешён один: громкость.
				suspicious = suspicious or state.get_node_property_name(i, j) == &"max_value" and float(value) >= 500.0
			_check(not suspicious, "%s: %s не выбирает силу игры" % [path, node_name])
	var xp: XPManager = XPManager.new(TEST_SAVE)
	for key: String in xp.settings:
		_check(not key.contains("elo"), "в настройках нет выбора силы: %s" % key)
	xp.free()


# --- Установка Stockfish ---------------------------------------------------

const TEST_FOLDER: String = "user://test_engine"


## Заготовка программы: заголовок PE нужной архитектуры и нули.
func _fake_exe(machine: int = 0x8664) -> PackedByteArray:
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(StockfishInstaller.MIN_EXE_SIZE + 512)
	bytes[0] = 0x4D
	bytes[1] = 0x5A
	bytes.encode_u32(0x3C, 128)
	bytes.encode_u32(128, 0x00004550)
	bytes.encode_u16(132, machine)
	return bytes


func _make_zip(path: String, files: Dictionary[String, PackedByteArray]) -> void:
	var packer: ZIPPacker = ZIPPacker.new()
	packer.open(path)
	for entry: String in files:
		packer.start_file(entry)
		packer.write_file(files[entry])
		packer.close_file()
	packer.close()


func _clean_folder() -> void:
	if DirAccess.dir_exists_absolute(TEST_FOLDER):
		for file: String in DirAccess.get_files_at(TEST_FOLDER):
			DirAccess.remove_absolute(TEST_FOLDER.path_join(file))
		DirAccess.remove_absolute(TEST_FOLDER)


func _unpacking() -> void:
	_start("Установщик: проверка архива")
	_clean_folder()
	DirAccess.make_dir_recursive_absolute(TEST_FOLDER)
	var zip: String = TEST_FOLDER.path_join("a.zip")
	var target: String = TEST_FOLDER.path_join("stockfish.exe")
	_make_zip(zip, {"stockfish/readme.md": PackedByteArray([1]), "stockfish/Copying.txt": "GPL".to_utf8_buffer(),
			"stockfish/stockfish-windows-x86-64-universal.exe": _fake_exe()})
	var size: int = FileAccess.get_file_as_bytes(zip).size()
	var hash_text: String = FileAccess.get_sha256(zip)
	_equal(StockfishInstaller.unpack_archive(zip, target, size, hash_text), "", "годный архив распакован")
	_equal(FileAccess.get_file_as_bytes(target).size(), _fake_exe().size(), "программа записана целиком")
	_check(FileAccess.file_exists(TEST_FOLDER.path_join("Copying.txt")), "лицензия лежит рядом")
	_check(not FileAccess.file_exists(target + ".part"), "временных файлов нет")
	_check(StockfishInstaller.unpack_archive(zip, target, size + 1, hash_text) != "", "неполный архив отклонён")
	_check(StockfishInstaller.unpack_archive(zip, target, size, "0".repeat(64)) != "", "чужая контрольная сумма отклонена")
	_make_zip(zip, {"stockfish.exe": "<html>".to_utf8_buffer()})
	_check(StockfishInstaller.unpack_archive(zip, target, 0, "") != "", "страница вместо программы отклонена")
	_make_zip(zip, {"stockfish.exe": _fake_exe(0xAA64)})
	_check(StockfishInstaller.unpack_archive(zip, target, 0, "").contains("x86"), "сборка для ARM отклонена")
	_make_zip(zip, {"readme.md": PackedByteArray([1])})
	_check(StockfishInstaller.unpack_archive(zip, target, 0, "") != "", "архив без программы отклонён")
	_check(StockfishInstaller.unpack_archive(TEST_FOLDER.path_join("нет.zip"), target, 0, "") != "", "нет файла — нет падения")
	_equal(FileAccess.get_file_as_bytes(target).size(), _fake_exe().size(), "прежняя программа цела после отказов")


## Скачивание целиком через местный сервер, который сначала перенаправляет, как это делает GitHub.
func _download() -> void:
	_start("Установщик: загрузка")
	_clean_folder()
	DirAccess.make_dir_recursive_absolute(TEST_FOLDER)
	var source: String = TEST_FOLDER.path_join("source.zip")
	_make_zip(source, {"stockfish/stockfish-windows-x86-64-universal.exe": _fake_exe()})
	var archive: PackedByteArray = FileAccess.get_file_as_bytes(source)
	var server: TCPServer = TCPServer.new()
	if server.listen(0, "127.0.0.1") != OK:
		_check(false, "местный сервер не запустился")
		return
	var installer: StockfishInstaller = StockfishInstaller.new()
	installer.url = "http://127.0.0.1:%d/release.zip" % server.get_local_port()
	installer.expected_size = archive.size()
	installer.expected_sha256 = FileAccess.get_sha256(source)
	installer.target = TEST_FOLDER.path_join("stockfish.exe")
	root.add_child(installer)
	var outcome: Array[String] = ["", ""]
	installer.installed.connect(func(path: String) -> void: outcome[0] = path)
	installer.failed.connect(func(reason: String) -> void: outcome[1] = reason)
	installer.start()
	_check(installer.is_busy(), "загрузка идёт")
	await _serve(server, archive, outcome)
	_check(outcome[0].ends_with("stockfish.exe") and outcome[1] == "", "скачан, проверен и распакован: %s" % [outcome])
	_check(not installer.is_busy() and not FileAccess.file_exists(TEST_FOLDER.path_join("stockfish.zip.part")), "архив за собой убран")

	outcome[0] = ""
	installer.expected_sha256 = "0".repeat(64)
	installer.start()
	await _serve(server, archive, outcome)
	_check(outcome[0] == "" and outcome[1].contains("сумма"), "подменённый архив отклонён: %s" % outcome[1])
	server.stop()
	outcome[1] = ""
	installer.start()
	await _serve(null, archive, outcome)
	_check(outcome[1] != "", "без связи — понятная причина: %s" % outcome[1])
	installer.queue_free()
	await process_frame
	_clean_folder()


func _serve(server: TCPServer, archive: PackedByteArray, outcome: Array[String]) -> void:
	var clients: Array[StreamPeerTCP] = []
	var deadline: int = Time.get_ticks_msec() + 15_000
	while outcome[0] == "" and outcome[1] == "" and Time.get_ticks_msec() < deadline:
		if server != null and server.is_connection_available():
			clients.append(server.take_connection())
		for client: StreamPeerTCP in clients:
			client.poll()
			if client.get_status() != StreamPeerTCP.STATUS_CONNECTED or client.get_available_bytes() == 0:
				continue
			var request: String = client.get_utf8_string(client.get_available_bytes())
			if request.contains("GET /release.zip"):
				client.put_data("HTTP/1.1 302 Found\r\nLocation: /files/engine.zip\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".to_utf8_buffer())
			elif request.contains("GET /files/engine.zip"):
				client.put_data(("HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % archive.size()).to_utf8_buffer())
				client.put_data(archive)
		await process_frame

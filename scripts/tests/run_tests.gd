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
	_fallback_engine()
	_xp()
	_session()
	await _bridge()
	await _full_game()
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
		[30, 10, false, true, 0, 50.0, false, false, "BOOK"],
		[30, -500, false, true, 0, 50.0, false, false, "BLUNDER"],
		[30, -50, false, false, 0, 50.0, false, false, "INACCURACY"],
		[30, -130, false, false, 0, 50.0, false, false, "MISTAKE"],
		[30, -400, false, false, 0, 50.0, false, false, "BLUNDER"],
		[600, 20, false, false, 0, 80.0, false, false, "MISSED_WIN"],
		[EngineLine.MATE_SCORE - 20, 150, false, false, 0, 60.0, false, false, "MISSED_WIN"],
		[EngineLine.MATE_SCORE - 20, -300, false, false, 0, 60.0, false, false, "BLUNDER"],
		[300, 300, true, false, 500, 55.0, false, false, "BRILLIANT"],
		[300, 300, true, false, 0, 40.0, true, false, "BRILLIANT"],
		[900, 900, true, false, 500, 97.0, false, false, "EXCELLENT"],
		[20, 20, true, false, 0, 0.0, false, true, "GOOD"],
		[-900, -900, true, false, 500, 2.0, false, false, "EXCELLENT"],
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


# --- Движок ----------------------------------------------------------------

func _fallback_engine() -> void:
	_start("Резервный движок")
	var engine: SimpleEngine = SimpleEngine.new()
	var none: Callable = func(_lines: Array[EngineLine], _depth: int) -> void: pass
	var mate: Array[EngineLine] = engine.search(ChessRules.new("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1"), 4, 3000, 3, none)
	_equal(mate[0].best_move(), "a1a8", "мат в один ход")
	_equal(mate[0].mate, 1, "оценка мата")
	var fork: Array[EngineLine] = engine.search(ChessRules.new("4k3/8/8/3q4/8/2N5/8/4K3 w - - 0 1"), 3, 3000, 1, none)
	_equal(fork[0].best_move(), "c3d5", "берёт ферзя")
	var pos: ChessRules = ChessRules.new()
	var opening: Array[EngineLine] = engine.search(pos, 4, 4000, 3, none)
	_equal(opening.size(), 3, "три линии")
	_equal(pos.to_fen(), ChessRules.START_FEN, "поиск не портит позицию")
	_check(opening[0].score() >= opening[1].score() and opening[1].score() >= opening[2].score(), "линии по убыванию")


func _new_bridge() -> StockfishBridge:
	var bridge: StockfishBridge = StockfishBridge.new()
	root.add_child(bridge)
	return bridge


func _bridge() -> void:
	_start("Мост к движку")
	var path: String = StockfishBridge.find_engine()
	print("    движок: ", path if path != "" else "stockfish не найден, проверяется резерв")
	var bridge: StockfishBridge = _new_bridge()
	bridge.start()
	var id: int = bridge.analyse(ChessRules.START_FEN, PackedStringArray(["e2e4", "e7e5"]), EngineJob.Kind.ANALYSIS, 12, 1500)
	var result: EngineResult = await bridge.finished
	_equal(result.job_id, id, "ответ на своё задание")
	_equal(result.lines.size(), 3, "три линии")
	_equal(result.from_stockfish, path != "", "источник анализа указан честно")
	_equal(bridge.status.is_stockfish, path != "", "статус движка указан честно")
	print("    ", bridge.status.headline(), ", глубина ", result.depth)

	# Отменённый поиск не должен присылать результат.
	bridge.analyse(ChessRules.START_FEN, PackedStringArray(), EngineJob.Kind.ANALYSIS, 40, 20_000)
	await create_timer(0.3).timeout
	bridge.cancel_all()
	var asked: int = Time.get_ticks_msec()
	var next: int = bridge.request_reply(ChessRules.START_FEN, PackedStringArray(), 800)
	result = await bridge.finished
	_equal(result.job_id, next, "устаревший поиск отброшен")
	_check(ChessRules.new().move_from_uci(result.best_move) != 0, "ответ — возможный ход")
	_check(Time.get_ticks_msec() - asked < 3000, "отмена быстрая: %d мс" % (Time.get_ticks_msec() - asked))
	bridge.stop()
	bridge.stop()
	bridge.queue_free()

	bridge = _new_bridge()
	bridge.start("res://project.godot")
	bridge.analyse(ChessRules.START_FEN, PackedStringArray(), EngineJob.Kind.ANALYSIS, 6, 600)
	result = await bridge.finished
	_check(not result.from_stockfish and not bridge.status.is_stockfish and result.has_lines(), "негодный файл — честный резерв")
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

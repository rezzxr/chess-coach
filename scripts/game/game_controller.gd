class_name GameController
extends Node
## Ход партии: кто ходит, когда считает движок, когда говорит тренер. Интерфейс только слушает сигналы.

enum State { HERO_TURN, CHECKING, PAUSED, REPLYING, SOLVED, OVER }

signal state_changed(state: State)
## Новая позиция на доске партии. animated — её нужно показать движением фигуры.
signal position_changed(animated: bool)
signal analysis_updated(ply: int, result: EngineResult)
signal review_ready(review: MoveReview)
signal attention_raised(text: String)
## Ученик переигрывает ход: подсказка-идея, без готового ответа.
signal retry_started(review: MoveReview)
signal retry_finished(success: bool, gained: int)
signal training_started(index: int)
signal training_finished(success: bool, gained: int)
signal game_over
signal mistake_saved
## Ход отменён, партия стоит на прежней позиции.
signal undone
## Дебютная база кончилась: пора показать план на три пункта.
signal opening_plan_ready
## Скрытая угроза соперника в текущей позиции посчитана.
signal danger_ready
## Флажок упал. side — чей.
signal flag_fell(side: int)
## Охота на зевок: ошибка сыграна, пошёл отсчёт.
signal hunt_started
signal hunt_expired
signal hunt_finished(success: bool, in_time: bool, gained: int)
## Разбор партии после блица: сколько ходов готово.
signal postgame_progress(done: int, total: int)
signal postgame_finished
## Движок не отвечает или не найден: партия честно остановлена, ход не выдумывается.
signal engine_failed(note: String)

## Разбор хода ученика: ровно глубина 14 у настоящего Stockfish («go depth 14»).
const ANALYSIS_DEPTH: int = 14
const ANALYSIS_TIME_MS: int = 1600
## Допустимая потеря шансов (в процентах), при которой решение своей ошибки засчитано.
const TRAINING_TOLERANCE: float = 3.0
const HURRY_DEPTH: int = 14
const REPLY_DELAY: float = 0.35
## Разбор блица идёт пачкой, поэтому на позицию тратится меньше, чем в обычной партии.
const POSTGAME_DEPTH: int = 14
const POSTGAME_TIME_MS: int = 700
const BLITZ_MAX_PAUSE: float = 3.5
const HUNT_CHANCE: float = 0.3
## Сколько полуходов отдыха между двумя охотами.
const HUNT_REST: int = 12
## Потеря шансов, при которой ответ на зевок ещё считается наказанием.
const HUNT_TOLERANCE: float = 5.0
## Сколько полуходов между спокойными позициями, отложенными для тренировки.
const QUIET_REST: int = 10
## План после дебюта: не раньше этого хода и не позже второго, даже если партия идёт по книге.
const PLAN_FIRST_MOVE: int = 6
const PLAN_LAST_MOVE: int = 10

@export var bridge: StockfishBridge
@export var xp: XPManager

var coach: RezzxrCoach = RezzxrCoach.new()
var session: GameSession = GameSession.new()
## Позиция из «Моих ошибок». null — идёт обычная партия.
var training: GameSession
var training_index: int = -1
var training_answer_shown: bool = false
var state: State = State.HERO_TURN
var pause_on_mistakes: bool = true
var attention_enabled: bool = true
## Блиц: без анализа и подсказок по ходу партии, весь разбор — после неё.
var blitz: bool = false
## Доигрывается окончание из своей партии: rezzxr играет без нарочных ошибок.
var ending: bool = false
var clock: ChessClock
var hunt: BlunderHunt = BlunderHunt.new()
var hunt_enabled: bool = false:
	set(value):
		hunt_enabled = value
		if not value and not hunt.is_running():
			hunt.disarm()
		elif value and hunt.phase == BlunderHunt.Phase.OFF:
			_arm_hunt()

## Разбор хода, который сейчас переигрывается, или null.
var retry: MoveReview
var retry_attempts: int = 0
var answer_shown: bool = false

var _analysis_jobs: Dictionary[int, int] = {}
var _reply_job: int = -1
var _game_state: State = State.HERO_TURN
var _attention_ply: int = -1
## Растёт при каждой отмене: ответ, запланированный раньше, узнаёт по нему, что опоздал.
var _reply_ticket: int = 0
var _reply_scheduled: bool = false
var _danger_job: int = -1
## Полуход, на котором показан план после дебюта, или -1.
var _plan_ply: int = -1
var _hunt_job: int = -1
var _hunt_ready_ply: int = 0
var _hunt_in_time: bool = false
var _postgame: bool = false


func _ready() -> void:
	bridge.finished.connect(_on_finished)
	bridge.progress.connect(_on_progress)
	bridge.status_changed.connect(_on_bridge_status)


## Экран закрывается, а мост остаётся жить: недосчитанное этой партии ему больше не нужно.
func _exit_tree() -> void:
	if is_instance_valid(bridge):
		bridge.cancel_all()


func _process(delta: float) -> void:
	if hunt.phase == BlunderHunt.Phase.ACTIVE and state == State.HERO_TURN and not is_training() and hunt.tick(delta):
		hunt_expired.emit()
	var side: int = running_side()
	if side >= 0 and clock.tick(side, delta * 1000.0):
		_fall_flag(side)


## Чьи часы идут сейчас, или -1. Пока тренер проверяет ход и пока стоит пауза, время не тратится.
func running_side() -> int:
	# Как на сайтах: часы пускаются, когда обе стороны сделали по ходу.
	if clock == null or is_training() or session.is_over() or session.ply() < 2:
		return -1
	if state == State.HERO_TURN:
		return session.hero
	return 1 - session.hero if state == State.REPLYING else -1


func _fall_flag(side: int) -> void:
	_reset_jobs()
	_clear_retry()
	session.flagged = side
	flag_fell.emit(side)
	_end_game()


## Партия на доске: тренировочная позиция или обычная игра.
func active() -> GameSession:
	return training if training != null else session


func is_training() -> bool:
	return training != null


# --- Начало и конец --------------------------------------------------------

func new_game(hero: int = ChessRules.WHITE, fen: String = ChessRules.START_FEN, new_clock: ChessClock = null,
		as_blitz: bool = false, as_ending: bool = false) -> void:
	_leave_training()
	_reset_jobs()
	_clear_retry()
	blitz = as_blitz
	ending = as_ending
	_plan_ply = -1
	_postgame = false
	clock = new_clock
	if clock != null:
		clock.remember_start()
	_arm_hunt()
	_hunt_ready_ply = BlunderHunt.FIRST_PLY
	session = GameSession.new(fen, hero)
	coach.hero = hero
	_attention_ply = -1
	position_changed.emit(false)
	_continue_from_position()


func resign() -> void:
	if is_training() or session.is_over():
		return
	_reset_jobs()
	_clear_retry()
	session.resigned = true
	_end_game()


## Окончание из законченной партии: та же позиция и тот же цвет, соперник — 2500 Elo.
func play_ending() -> bool:
	var at: int = session.ending_ply()
	if at < 0 or is_training():
		return false
	new_game(session.hero, session.position_at(at).to_fen(), null, false, true)
	return true


func _end_game() -> void:
	hunt.disarm()
	_set_state(State.OVER)
	game_over.emit()
	if blitz:
		_start_postgame()


# --- Разбор после блица ----------------------------------------------------

func is_postgame_running() -> bool:
	return _postgame


## Ставит в очередь все позиции партии. Можно вызвать повторно: готовое не пересчитывается.
func _start_postgame() -> void:
	_postgame = session.ply() > 0
	if not _postgame:
		return
	postgame_progress.emit(session.reviews.size(), session.ply())
	for at: int in session.ply() + 1:
		if session.analyses.has(at) or at == session.ply() and session.position.outcome() != ChessRules.Outcome.ONGOING:
			continue
		var id: int = bridge.analyse(session.base_fen, session.uci_moves.slice(0, at), EngineJob.Kind.ANALYSIS,
				POSTGAME_DEPTH, POSTGAME_TIME_MS)
		_analysis_jobs[id] = at
	_advance_postgame()


func _advance_postgame() -> void:
	if not _postgame or is_training():
		return
	for at: int in session.ply():
		if not session.reviews.has(at):
			_try_review(at)
		if not session.reviews.has(at):
			return
	_postgame = false
	postgame_finished.emit()


func _add_postgame_review(review: MoveReview) -> void:
	if review.is_hero:
		_register_move(review, false)
		if xp.add_mistake(review):
			mistake_saved.emit()
		else:
			_keep_quiet_position(review)
	postgame_progress.emit(session.reviews.size(), session.ply())


## Итог партии: три урока и опыт за разбор. Опыт начисляется один раз.
func finish_review() -> Array[Insight]:
	if not session.reviewed:
		session.reviewed = true
		xp.register_game_reviewed(session.ply())
	return coach.lessons(session.hero_history)


## Смена движка посреди партии: партия остаётся, недосчитанное запрашивается заново.
func restart_engine(path: String) -> void:
	_reset_jobs()
	bridge.restart(path)
	if _postgame and not is_training():
		_start_postgame()
		return
	match state:
		State.HERO_TURN:
			_request_analysis()
			_prepare_turn()
		State.CHECKING:
			_restore_missing_analysis()
		State.REPLYING:
			_schedule_reply()


func _set_state(value: State) -> void:
	state = value
	state_changed.emit(state)


func _reset_jobs() -> void:
	bridge.cancel_all()
	_analysis_jobs.clear()
	_reply_job = -1
	_hunt_job = -1
	_danger_job = -1
	_reply_ticket += 1
	_reply_scheduled = false


## Определяет, что делать в текущей позиции: ждать ученика, отвечать или закончить партию.
func _continue_from_position() -> void:
	var game: GameSession = active()
	if game.is_over():
		_end_game()
		return
	_request_analysis()
	if game.is_hero_turn():
		_set_state(State.HERO_TURN)
		_prepare_turn()
	else:
		_schedule_reply()


# --- Отмена хода -----------------------------------------------------------

func can_undo() -> bool:
	return active().undo_ply() >= 0


## Возвращает партию к последнему решению ученика: на любой стадии, сколько угодно раз.
## Идущий поиск получает stop, а его запоздавший ответ отбрасывается по номеру задания.
func undo() -> bool:
	var game: GameSession = active()
	var at: int = game.undo_ply()
	if at < 0:
		return false
	_reset_jobs()
	_clear_retry()
	game.rewind(at)
	if not is_training():
		_postgame = false
		if clock != null:
			clock.rewind(at)
		_rest_hunt()
		if _plan_ply > at:
			_plan_ply = -1
	_attention_ply = -1
	undone.emit()
	position_changed.emit(false)
	_continue_from_position()
	return true


# --- Ход ученика -----------------------------------------------------------

func can_move() -> bool:
	return state == State.HERO_TURN and not active().is_over() and active().is_hero_turn()


func play_move(move: int) -> bool:
	if not can_move() or not active().position.legal_moves().has(move):
		return false
	if _danger_job >= 0:
		bridge.drop(_danger_job)
		_danger_job = -1
	if not is_training():
		_hunt_in_time = hunt.phase == BlunderHunt.Phase.ACTIVE
		if clock != null:
			clock.press(session.hero, session.ply())
	active().push(move)
	position_changed.emit(true)
	if blitz and not is_training():
		if session.is_over():
			_end_game()
		else:
			_schedule_reply()
		return true
	_set_state(State.CHECKING)
	if active().analyses.has(active().ply() - 1):
		_request_analysis()
	else:
		# Анализ позиции до хода ещё идёт: просим закончить его на разумной глубине.
		bridge.hurry(HURRY_DEPTH)
		_request_analysis()
	_try_review(active().ply() - 1)
	return true


func _request_analysis() -> void:
	var game: GameSession = active()
	var at: int = game.ply()
	if blitz and not is_training() or game.analyses.has(at) or _analysis_jobs.values().has(at) or game.is_over():
		return
	var id: int = bridge.analyse(game.base_fen, game.uci_moves, EngineJob.Kind.ANALYSIS, ANALYSIS_DEPTH, ANALYSIS_TIME_MS)
	_analysis_jobs[id] = at


func _on_progress(result: EngineResult) -> void:
	if _analysis_jobs.has(result.job_id):
		analysis_updated.emit(_analysis_jobs[result.job_id], result)


func _on_finished(result: EngineResult) -> void:
	if result.job_id == _reply_job:
		_reply_job = -1
		_play_reply(result)
		return
	if result.job_id == _hunt_job:
		_hunt_job = -1
		_play_mistake(result)
		return
	if result.job_id == _danger_job:
		_danger_job = -1
		session.dangers[session.ply()] = result
		danger_ready.emit()
		return
	if not _analysis_jobs.has(result.job_id):
		return
	var at: int = _analysis_jobs[result.job_id]
	_analysis_jobs.erase(result.job_id)
	active().analyses[at] = result
	if _postgame and not is_training():
		_advance_postgame()
		return
	analysis_updated.emit(at, result)
	_try_review(at)
	_try_review(at - 1)
	if at == active().ply() and state == State.HERO_TURN:
		_prepare_turn()


## Разбор хода возможен, когда известны оценки позиций до и после него.
func _try_review(at: int) -> void:
	var game: GameSession = active()
	if at < 0 or at >= game.ply() or game.reviews.has(at) or not game.analyses.has(at):
		return
	var last: bool = at == game.ply() - 1
	var ended: bool = last and game.position.outcome() != ChessRules.Outcome.ONGOING
	if not ended and not game.analyses.has(at + 1):
		return
	var before: ChessRules = game.position_at(at)
	var after: EngineResult = null if ended else game.analyses[at + 1]
	var review: MoveReview = coach.review(before, game.moves[at], game.analyses[at], after)
	game.add_review(at, review)
	if is_training():
		_finish_training_try(review)
	elif _postgame:
		_add_postgame_review(review)
	elif review.is_hero:
		_after_hero_review(review)
	else:
		review_ready.emit(review)
		if ended:
			_end_game()


## Опыт и навыки — один раз за каждый номер хода: отмена не превращается в фабрику опыта.
func _register_move(review: MoveReview, replayed: bool) -> void:
	if review.ply <= session.paid_ply and not replayed:
		return
	session.paid_ply = maxi(session.paid_ply, review.ply)
	xp.register_move(review, replayed)


## Спокойные позиции своей партии подмешиваются к ошибкам, чтобы тренировка не выдавала ответ.
func _keep_quiet_position(review: MoveReview) -> void:
	if review.ply >= session.quiet_ply + QUIET_REST and RezzxrCoach.is_quiet(review, session.analyses.get(review.ply)) \
			and xp.add_quiet(review):
		session.quiet_ply = review.ply


func _after_hero_review(review: MoveReview) -> void:
	var replayed: bool = retry != null
	_register_move(review, replayed)
	if xp.add_mistake(review):
		mistake_saved.emit()
	else:
		_keep_quiet_position(review)
	review_ready.emit(review)
	if hunt.is_running() and review.ply == hunt.ply + 1:
		_finish_hunt(review)
	if replayed:
		_finish_retry_try(review)
	if session.is_over():
		_end_game()
	elif review.is_serious() and pause_on_mistakes:
		_set_state(State.PAUSED)
	else:
		_schedule_reply()


## После серьёзной ошибки игра стоит, пока ученик не решит: переиграть или играть дальше.
func continue_game() -> void:
	if state != State.PAUSED or is_training():
		return
	_clear_retry()
	_schedule_reply()


# --- Ответ rezzxr ----------------------------------------------------------

func _schedule_reply() -> void:
	_set_state(State.REPLYING)
	if _reply_scheduled:
		return
	_reply_scheduled = true
	var game: GameSession = session
	var ticket: int = _reply_ticket
	await get_tree().create_timer(_reply_pause()).timeout
	# За время паузы ученик мог взять ход назад или начать новую партию.
	if ticket != _reply_ticket or game != active() or state != State.REPLYING:
		return
	_reply_scheduled = false
	if _should_slip():
		_hunt_job = bridge.survey(game.base_fen, game.uci_moves)
		return
	_request_reply()


func _request_reply() -> void:
	_reply_job = bridge.request_reply(session.base_fen, session.uci_moves, _reply_limit_ms())


## Живой темп: в блице rezzxr думает по-человечески и ускоряется, когда у него мало времени.
func _reply_pause() -> float:
	if not blitz or clock == null:
		return REPLY_DELAY
	var left: float = clock.remaining[1 - session.hero] / 1000.0
	if session.ply() < 8:
		return randf_range(0.35, 1.1)
	return clampf(left / 45.0 * randf_range(0.3, 1.0), 0.12, BLITZ_MAX_PAUSE)


## С часами движок не должен просрочить сам себя.
func _reply_limit_ms() -> int:
	if clock == null:
		return 0
	return int(clampf(clock.remaining[1 - session.hero] / 40.0, 60.0, 500.0 if blitz else 1500.0))


# --- Охота на зевок --------------------------------------------------------

func _arm_hunt() -> void:
	hunt.disarm()
	if hunt_enabled and not blitz and not ending:
		hunt.arm()


## Ход взят назад: охота, если была, прервана и не начнётся сразу же снова.
func _rest_hunt() -> void:
	_arm_hunt()
	_hunt_ready_ply = maxi(_hunt_ready_ply, session.ply() + 2)


func _should_slip() -> bool:
	return hunt.phase == BlunderHunt.Phase.ARMED and not blitz and retry == null and session.ply() >= _hunt_ready_ply \
			and BlunderHunt.is_suitable(session.position, session.ply()) and randf() < HUNT_CHANCE


func _play_mistake(result: EngineResult) -> void:
	if state != State.REPLYING or is_training():
		return
	var line: EngineLine = BlunderHunt.pick(session.position, result.lines, randf())
	if line == null:
		# Правдоподобно ошибиться здесь нечем: играю как обычно, охота остаётся взведённой.
		_request_reply()
		return
	hunt.start(session.ply())
	_push_reply(session.position.move_from_uci(line.best_move()))
	hunt_started.emit()


func _finish_hunt(review: MoveReview) -> void:
	var success: bool = not review.is_bad() and review.loss <= HUNT_TOLERANCE
	var gained: int = xp.register_hunt(success, _hunt_in_time)
	_arm_hunt()
	_hunt_ready_ply = session.ply() + HUNT_REST
	hunt_finished.emit(success, _hunt_in_time, gained)


## Идёт отсчёт: разбор хода rezzxr и оценка выдали бы ответ, поэтому интерфейс их прячет.
func is_hunting() -> bool:
	return hunt.is_running() and not is_training() and session.ply() == hunt.ply + 1


## Настоящий Stockfish перестал отвечать посреди партии: останавливаемся и говорим, что случилось.
func _on_bridge_status(status: EngineStatus) -> void:
	if status.link in [EngineStatus.Link.BROKEN, EngineStatus.Link.MISSING]:
		engine_failed.emit(status.warning())
		if state in [State.CHECKING, State.REPLYING, State.PAUSED]:
			_set_state(State.OVER)


func _play_reply(result: EngineResult) -> void:
	if state != State.REPLYING or is_training():
		return
	var move: int = session.position.move_from_uci(result.best_move)
	if move == 0:
		# Фейковый ход не подставляем: показываем причину и останавливаем партию.
		push_error("Движок вернул невозможный ход: %s" % result.best_move)
		var note: String = "Stockfish вернул ход «%s», которого нет среди легальных в текущей позиции. Фейковый ход подставлять не буду." % result.best_move
		bridge.fail(note)
		engine_failed.emit(note)
		_set_state(State.OVER)
		return
	_push_reply(move)


func _push_reply(move: int) -> void:
	if clock != null:
		clock.press(1 - session.hero, session.ply())
	session.push(move)
	position_changed.emit(true)
	_try_review(session.ply() - 1)
	if state != State.OVER:
		_continue_from_position()


# --- Переиграть ход --------------------------------------------------------

func can_retry() -> bool:
	if is_training():
		return state == State.PAUSED
	var review: MoveReview = session.last_hero_review()
	return not blitz and review != null and review.is_bad() and state != State.CHECKING


## Откат последнего хода ученика (вместе с ответом rezzxr, если он уже был).
func start_retry() -> void:
	if not can_retry():
		return
	if is_training():
		training.rewind(0)
		position_changed.emit(false)
		_set_state(State.HERO_TURN)
		return
	var review: MoveReview = session.last_hero_review()
	_reset_jobs()
	if retry == null or retry.before_fen != review.before_fen:
		retry = review
		retry_attempts = 0
		answer_shown = false
	session.rewind(review.ply)
	if clock != null:
		clock.rewind(review.ply)
	_rest_hunt()
	position_changed.emit(false)
	_set_state(State.HERO_TURN)
	retry_started.emit(retry)
	_request_analysis()
	_prepare_turn()


func show_answer() -> void:
	if is_training():
		training_answer_shown = true
	else:
		answer_shown = true


func _finish_retry_try(review: MoveReview) -> void:
	retry_attempts += 1
	if review.is_bad():
		retry_finished.emit(false, 0)
		if not review.is_serious() or not pause_on_mistakes:
			_clear_retry()
		return
	# Отменил, ошибся так же и снова исправил — это уже не урок, второй раз не платим.
	var fresh: bool = not session.fixed_fens.has(review.before_fen)
	session.fixed_fens[review.before_fen] = true
	var gained: int = xp.register_takeback(true, retry_attempts == 1 and fresh, answer_shown)
	_clear_retry()
	retry_finished.emit(true, gained)


func _clear_retry() -> void:
	retry = null
	retry_attempts = 0
	answer_shown = false


# --- Мои ошибки ------------------------------------------------------------

func start_training(index: int) -> void:
	if index < 0 or index >= xp.mistakes.size():
		return
	if training == null:
		_game_state = state
	_reset_jobs()
	var item: Dictionary = xp.mistakes[index]
	var pos: ChessRules = ChessRules.new(item["fen"])
	training = GameSession.new(item["fen"], pos.turn)
	coach.hero = training.hero
	training_index = index
	training_answer_shown = false
	position_changed.emit(false)
	_set_state(State.HERO_TURN)
	training_started.emit(index)
	_request_analysis()


func _finish_training_try(review: MoveReview) -> void:
	var accepted: Array = xp.mistakes[training_index]["accepted"]
	# «Не проиграл» — ещё не решение: засчитываем только ходы вровень с лучшим.
	var success: bool = accepted.has(review.uci) or not review.is_bad() and review.loss <= TRAINING_TOLERANCE
	var gained: int = xp.register_mistake_attempt(training_index, success, training_answer_shown)
	review_ready.emit(review)
	_set_state(State.SOLVED if success else State.PAUSED)
	training_finished.emit(success, gained)


## Возврат к прерванной партии на том же месте.
func leave_training() -> void:
	if training == null:
		return
	_leave_training()
	position_changed.emit(false)
	if _game_state == State.PAUSED or _game_state == State.OVER:
		_set_state(_game_state)
		if _postgame:
			_start_postgame()
	elif _game_state == State.CHECKING:
		_set_state(State.CHECKING)
		_restore_missing_analysis()
	else:
		_continue_from_position()


func _leave_training() -> void:
	if training == null:
		return
	_reset_jobs()
	training = null
	training_index = -1
	coach.hero = session.hero


## Проверку хода прервали (тренировка, смена движка): досчитываем позиции до и после него.
func _restore_missing_analysis() -> void:
	var game: GameSession = active()
	var at: int = game.ply() - 1
	if not game.analyses.has(at):
		var id: int = bridge.analyse(game.base_fen, game.uci_moves.slice(0, at), EngineJob.Kind.ANALYSIS,
				ANALYSIS_DEPTH, ANALYSIS_TIME_MS)
		_analysis_jobs[id] = at
	_request_analysis()
	_try_review(at)


# --- Подсказки -------------------------------------------------------------

## Позиция ученика посчитана: предупредить о критическом моменте, показать план, искать угрозу.
func _prepare_turn() -> void:
	_raise_attention()
	if blitz or is_training() or is_hunting() or state != State.HERO_TURN or not session.analyses.has(session.ply()):
		return
	if _plan_ply < 0 and _is_opening_over():
		_plan_ply = session.ply()
		opening_plan_ready.emit()
	_request_danger()


## Дебютная база кончилась, а разбор ошибки не перебиваем: план подождёт следующего хода.
func _is_opening_over() -> bool:
	var move: int = session.position.fullmove
	if session.base_fen != ChessRules.START_FEN or move < PLAN_FIRST_MOVE or retry != null:
		return false
	var last: MoveReview = session.last_hero_review()
	if move < PLAN_LAST_MOVE + 2 and last != null and last.is_bad():
		return false
	return move >= PLAN_LAST_MOVE or not coach.book.has_continuation(session.position)


func opening_plan() -> Array[Insight]:
	return coach.opening_plan(session.position, current_analysis())


# --- Что грозит ------------------------------------------------------------

func can_ask_danger() -> bool:
	return state == State.HERO_TURN and not blitz and not is_training() and not is_hunting() and not session.is_over()


## Движок смотрит на ту же позицию, но с ходом соперника: так видно, чего он хочет.
func _request_danger() -> void:
	if _danger_job >= 0 or session.dangers.has(session.ply()):
		return
	var passed: ChessRules = session.position.null_move_clone()
	if passed == null or not passed.has_legal_move():
		return
	_danger_job = bridge.probe_threat(passed.to_fen())


## null — ещё считаю.
func danger() -> Insight:
	var pos: ChessRules = session.position
	if pos.in_check(pos.turn):
		return coach.danger_of_check(pos)
	if not session.dangers.has(session.ply()) or not session.analyses.has(session.ply()):
		return null
	return coach.danger(pos, session.analyses[session.ply()], session.dangers[session.ply()])


func _raise_attention() -> void:
	var game: GameSession = active()
	var at: int = game.ply()
	if not attention_enabled or state != State.HERO_TURN or is_hunting() or is_training() or retry != null or _attention_ply == at or not game.analyses.has(at):
		return
	if RezzxrCoach.is_critical(game.position, game.analyses[at]):
		_attention_ply = at
		attention_raised.emit(coach.attention_text(game.position, game.analyses[at]))


func current_analysis() -> EngineResult:
	return active().analyses.get(active().ply())


func plan() -> Array[Insight]:
	return coach.explain_plan(active().position, current_analysis())

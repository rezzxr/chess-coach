class_name MainScreen
extends Control
## Главный экран: связывает доску, тренера и партию. Правила и расчёты живут в других скриптах.

enum Focus { NONE, THREAT, WHY, PLAN, LESSONS, ANSWER }

const MIN_SIDE_WIDTH: float = 500.0
const BOARD_CHROME_HEIGHT: float = 112.0

@onready var _bridge: StockfishBridge = $Bridge
@onready var _xp: XPManager = $Xp
@onready var _controller: GameController = $Controller
@onready var _sfx: Sfx = $Sfx
@onready var _board: BoardView = %Board
@onready var _eval_bar: EvalBar = %EvalBar
@onready var _player_bar: PlayerBar = %PlayerBar
@onready var _coach: CoachPanel = %Coach
@onready var _attention: PanelContainer = %Attention
@onready var _attention_text: Label = %AttentionText
@onready var _moves: MovesList = %Moves
@onready var _tabs: TabContainer = %Tabs
@onready var _strength: HSlider = %Strength
@onready var _strength_value: Label = %StrengthValue
@onready var _engine_line: Label = %EngineLine
@onready var _turn_line: Label = %TurnLine
@onready var _mistakes_page: MistakesPage = %MistakesPage
@onready var _progress_page: ProgressPage = %ProgressPage
@onready var _settings_page: SettingsPage = %SettingsPage
@onready var _new_game_dialog: NewGameDialog = %NewGameDialog
@onready var _plan_button: Button = %Plan
@onready var _resign_button: Button = %Resign
@onready var _layer_row: HFlowContainer = %Layers

var _focus: Focus = Focus.NONE
## Сколько полуходов сыграно в показанной позиции. Равно ply() — смотрим текущую.
var _view_ply: int = 0
var _layers: Dictionary[StringName, bool] = {}
var _lessons: Array[Insight] = []
var _training_result: String = ""
var _retry_note: String = ""
var _resign_armed: bool = false
var _record_copied: bool = false


func _ready() -> void:
	_connect_controller()
	_connect_controls()
	_player_bar.setup(_xp)
	_mistakes_page.setup(_xp)
	_progress_page.setup(_xp)
	_settings_page.setup(_xp)
	_xp.level_up.connect(_on_level_up)
	_xp.changed.connect(_update_tab_titles)
	_apply_settings()
	_update_tab_titles()
	get_viewport().size_changed.connect(_fit_board)
	_fit_board()
	_settings_page.show_connecting()
	_engine_line.text = "Запускаю движок…"
	_bridge.start(str(_xp.settings["engine_path"]))
	_controller.new_game()
	if _xp.last_load_error != "":
		_attention_text.text = _xp.last_load_error
		_attention.show()


func _connect_controller() -> void:
	_bridge.status_changed.connect(_on_status_changed)
	_controller.state_changed.connect(_on_state_changed)
	_controller.position_changed.connect(_on_position_changed)
	_controller.analysis_updated.connect(_on_analysis_updated)
	_controller.review_ready.connect(_on_review_ready)
	_controller.attention_raised.connect(_on_attention)
	_controller.retry_started.connect(func(_review: MoveReview) -> void: _set_focus(Focus.NONE))
	_controller.retry_finished.connect(_on_retry_finished)
	_controller.training_started.connect(_on_training_started)
	_controller.training_finished.connect(_on_training_finished)
	_controller.game_over.connect(_on_game_over)


func _connect_controls() -> void:
	_board.move_requested.connect(_on_move_requested)
	_board.blocked_click.connect(_go_live)
	_coach.action_pressed.connect(_on_action)
	_coach.point_pressed.connect(_on_point)
	_moves.ply_selected.connect(_go_to)
	_mistakes_page.solve_requested.connect(_on_solve_requested)
	_settings_page.engine_path_changed.connect(_on_engine_path_changed)
	_settings_page.option_changed.connect(_on_option_changed)
	_new_game_dialog.confirmed.connect(_on_new_game_confirmed)
	_strength.value_changed.connect(_on_strength_changed)
	_strength.drag_ended.connect(func(_changed: bool) -> void: _xp.set_setting("opponent_elo", int(_strength.value)))
	_plan_button.pressed.connect(func() -> void: _set_focus(Focus.NONE if _focus == Focus.PLAN else Focus.PLAN))
	_resign_button.pressed.connect(_on_resign_pressed)
	%NewGame.pressed.connect(_new_game_dialog.open)
	var steps: Dictionary[StringName, Callable] = {
		&"first": func() -> void: _go_to(0),
		&"prev": func() -> void: _go_to(_view_ply - 1),
		&"next": func() -> void: _go_to(_view_ply + 1),
		&"last": _go_live,
		&"flip": _flip}
	for step: StringName in steps:
		var button: Button = get_node("%" + String(step).capitalize())
		button.icon = IconSet.icon(step)
		button.pressed.connect(steps[step])
	for child: Node in _layer_row.get_children():
		if child.has_meta("layer"):
			var toggle: Button = child
			var layer: StringName = StringName(toggle.get_meta("layer"))
			toggle.toggled.connect(func(on: bool) -> void:
				_layers[layer] = on
				_render_board(false))


func _apply_settings() -> void:
	_controller.opponent_elo = int(_xp.settings["opponent_elo"])
	_controller.pause_on_mistakes = _xp.settings["pause_on_mistakes"]
	_controller.attention_enabled = _xp.settings["attention"]
	_sfx.enabled = _xp.settings["sound"]
	_strength.set_value_no_signal(_controller.opponent_elo)
	_update_strength_text()


## Доска занимает всю высоту, но не вытесняет колонку тренера.
func _fit_board() -> void:
	var area: Vector2 = get_viewport_rect().size
	var side: float = minf(area.y - 40.0 - BOARD_CHROME_HEIGHT, area.x - 40.0 - 24.0 - 36.0 - MIN_SIDE_WIDTH)
	side = floorf(maxf(side, 320.0) / 8.0) * 8.0
	_board.custom_minimum_size = Vector2(side, side)


# --- Показ -----------------------------------------------------------------

func _is_live() -> bool:
	return _view_ply == _controller.active().ply()


func _set_focus(focus: Focus) -> void:
	_focus = focus
	_render()


func _go_to(count: int) -> void:
	var target: int = clampi(count, 0, _controller.active().ply())
	if target == _view_ply and _focus == Focus.NONE:
		return
	var forward: bool = target == _view_ply + 1 and _focus == Focus.NONE
	_view_ply = target
	_focus = Focus.NONE
	_render(forward)


func _go_live() -> void:
	_go_to(_controller.active().ply())


func _flip() -> void:
	_board.set_flipped(not _board.flipped)
	_eval_bar.set_flipped(_board.flipped)


func _render(animated: bool = false) -> void:
	_render_board(animated)
	_render_coach()
	_moves.show_game(_controller.active(), _view_ply)
	_update_turn_line()


## Разбор, о котором сейчас говорит тренер: последний ход ученика или выбранный в записи.
func _subject() -> MoveReview:
	var game: GameSession = _controller.active()
	if _is_live():
		for at: int in [game.ply() - 1, game.ply() - 2] as Array[int]:
			if game.reviews.has(at) and game.reviews[at].is_hero:
				return game.reviews[at]
		return game.reviews.get(game.ply() - 1)
	return game.reviews.get(_view_ply - 1)


func _board_ply() -> int:
	var subject: MoveReview = _subject()
	if subject != null and _focus == Focus.WHY:
		return subject.ply
	if subject != null and _focus == Focus.THREAT:
		return subject.ply + 1
	return _view_ply


func _render_board(animated: bool) -> void:
	var game: GameSession = _controller.active()
	var shown_ply: int = _board_ply()
	var pos: ChessRules = game.position if shown_ply == game.ply() else game.position_at(shown_ply)
	var move: int = game.moves[shown_ply - 1] if shown_ply > 0 else 0
	_board.show_position(pos, move, animated)
	_board.clear_annotations()
	_board.interactive = shown_ply == game.ply() and _is_live() and _controller.can_move()
	BoardLayers.apply(_board, pos, _layers, game.hero)
	var subject: MoveReview = _subject()
	match _focus:
		Focus.THREAT:
			if subject != null:
				_board.add_arrows(subject.threat_arrows.slice(1), Palette.FAINT, 0.1)
				_board.add_arrows(subject.threat_arrows.slice(0, 1), Palette.THREAT)
		Focus.WHY:
			if subject != null:
				_board.add_arrows([Vector2i(ChessRules.move_from(subject.move), ChessRules.move_to(subject.move))], Palette.THREAT, 0.12)
				_board.add_arrows(subject.best_arrows, Palette.IDEA)
		Focus.PLAN:
			for item: Insight in _controller.plan():
				_board.add_marks(item.squares, Palette.NOTE)
				_board.add_arrows(item.arrows, Palette.NOTE, 0.12)
		Focus.ANSWER:
			_board.add_arrows(_answer_arrows(), Palette.IDEA)
		Focus.NONE:
			_annotate_last_move(game, shown_ply)
	_update_eval(shown_ply)


func _annotate_last_move(game: GameSession, shown_ply: int) -> void:
	if not game.reviews.has(shown_ply - 1):
		return
	var review: MoveReview = game.reviews[shown_ply - 1]
	var mark: String = RezzxrCoach.MARKS[review.category]
	if mark != "":
		_board.set_badge(ChessRules.move_to(review.move), mark, Palette.category(review.category))
	for insight: Insight in review.insights:
		if insight.good and insight.skill == Insight.TACTICS and review.is_hero:
			_board.add_arrows(insight.arrows, Palette.IDEA, 0.11)
			break


func _update_eval(at: int) -> void:
	var game: GameSession = _controller.active()
	if at == game.ply() and game.is_over():
		var lost: bool = game.resigned or game.position.outcome() == ChessRules.Outcome.CHECKMATE
		var loser: int = game.hero if game.resigned else game.position.turn
		_eval_bar.set_score(0 if not lost else (-EngineLine.MATE_SCORE if loser == ChessRules.WHITE else EngineLine.MATE_SCORE))
	elif game.analyses.has(at):
		_show_score(at, game.analyses[at])


func _show_score(at: int, result: EngineResult) -> void:
	if result.has_lines():
		var game: GameSession = _controller.active()
		var white_to_move: bool = (game.start_turn() + at) % 2 == ChessRules.WHITE
		_eval_bar.set_score(result.top_score() if white_to_move else -result.top_score())


func _answer_arrows() -> Array[Vector2i]:
	var line: PackedStringArray = _answer_line()
	if line.is_empty():
		return []
	return [Vector2i(ChessRules.square_index(line[0].substr(0, 2)), ChessRules.square_index(line[0].substr(2, 2)))]


func _answer_line() -> PackedStringArray:
	if _controller.is_training():
		var item: Dictionary = _xp.mistakes[_controller.training_index]
		return PackedStringArray(item.get("best_line", [item["best"]]))
	return _controller.retry.best_line if _controller.retry != null else PackedStringArray()


# --- Слова тренера ---------------------------------------------------------

func _render_coach() -> void:
	_coach.begin()
	var game: GameSession = _controller.active()
	if _focus == Focus.PLAN:
		_render_plan()
	elif _focus == Focus.LESSONS:
		_render_lessons()
	elif _controller.is_training():
		_render_training()
	elif _controller.retry != null and _controller.state == GameController.State.HERO_TURN and _is_live():
		_render_retry()
	elif _controller.state == GameController.State.OVER and _is_live() and _focus == Focus.NONE:
		_render_game_over()
	elif _subject() != null:
		_render_review(_subject())
	elif game.ply() == 0:
		_render_welcome()
	else:
		_coach.add_heading("Смотрю на ход" if _controller.state == GameController.State.CHECKING else "Партия идёт")
		_coach.add_caption("Разбор появится, как только движок досчитает позицию.")


func _render_welcome() -> void:
	_coach.add_heading("Твой ход" if _controller.active().is_hero_turn() else "Начинаю я")
	_coach.add_text("Играй как хочешь. После каждого хода я скажу, что изменилось на доске, и сравню твою идею с лучшим вариантом.")
	if _controller.active().base_fen == ChessRules.START_FEN:
		_coach.add_text("Для начала: займи центр пешкой, выведи коней и слонов, спрячь короля в рокировку.", true)


func _render_review(review: MoveReview) -> void:
	_review_heading(review)
	match _focus:
		Focus.THREAT:
			_coach.add_subheading("Угроза", Palette.THREAT)
			_coach.add_text(review.threat_text)
		Focus.WHY:
			_coach.add_subheading("Почему не мой ход?")
			_coach.add_text(review.why)
			_coach.add_caption("Зелёная стрелка — лучший ход, красная — твой.")
		_:
			if _retry_note != "" and _is_live():
				_coach.add_subheading(_retry_note, Palette.IDEA)
			_coach.add_text(review.explanation)
			_render_reply(review)
	_review_actions(review)


func _review_heading(review: MoveReview) -> void:
	var who: String = "" if review.is_hero else "Мой ход: "
	_coach.add_heading(who + (RezzxrCoach.TITLES[review.category].to_lower() if not review.is_hero else RezzxrCoach.TITLES[review.category]),
			Palette.category(review.category), review.score_change_text(),
			"Оценка до и после хода в пешках, со стороны того, кто ходил.\nГлубина расчёта: %d. Шансы: %d%% → %d%%." % [
			review.depth, roundi(review.win_before), roundi(review.win_after)])
	_coach.add_caption("Ход %d. %s" % [review.move_number(), review.label])


## Ответ rezzxr показывается под разбором хода ученика, чтобы одно не стирало другое.
func _render_reply(review: MoveReview) -> void:
	var game: GameSession = _controller.active()
	if not _is_live() or not review.is_hero or review.ply != game.ply() - 2:
		return
	_coach.add_gap()
	var at: int = game.ply() - 1
	if game.reviews.has(at):
		var reply: MoveReview = game.reviews[at]
		_coach.add_subheading("Мой ответ: %s" % reply.label)
		_coach.add_text(reply.explanation, true)
	else:
		_coach.add_subheading("Мой ответ: %s" % RuText.move_label(game.position_at(at), game.moves[at]))


func _review_actions(review: MoveReview) -> void:
	var paused: bool = _controller.state == GameController.State.PAUSED
	var is_last: bool = review == _controller.session.last_hero_review()
	if _focus != Focus.NONE:
		_coach.add_action(&"back", "Назад к разбору")
	if review.is_bad() and review.is_hero and is_last and _controller.can_retry():
		_coach.add_action(&"retry", "Переиграть ход", true)
	if not review.is_hero:
		return
	if review.is_bad() and not review.threat_arrows.is_empty() and _focus != Focus.THREAT:
		_coach.add_action(&"threat", "Показать угрозу")
	if review.uci != review.best_uci and review.why != "" and _focus != Focus.WHY:
		_coach.add_action(&"why", "Почему не мой ход?")
	if paused:
		_coach.add_action(&"continue", "Играть дальше")


func _render_retry() -> void:
	var review: MoveReview = _controller.retry
	_coach.add_heading("Переиграй ход")
	_coach.add_caption("Ты сыграл: %s. %s." % [review.label, RezzxrCoach.TITLES[review.category]])
	_coach.add_text(review.hint)
	if _controller.answer_shown:
		_render_answer(review.before_fen)
	else:
		_coach.add_action(&"answer", "Показать ответ")
	if _controller.retry_attempts == 0 and not _controller.answer_shown:
		_coach.add_caption("Найдёшь сам с первой попытки — %d опыта." % XPManager.XP_TAKEBACK)


func _render_answer(fen: String) -> void:
	_coach.add_subheading("Ответ", Palette.IDEA)
	_coach.add_text(RuText.capitalize_first(RuText.describe_line(ChessRules.new(fen), _answer_line(), _controller.active().hero, 3)) + ".")


func _render_training() -> void:
	var item: Dictionary = _xp.mistakes[_controller.training_index]
	var category: int = item["category"]
	var review: MoveReview = _controller.training.reviews.get(0)
	if _controller.state == GameController.State.HERO_TURN:
		_coach.add_heading("Найди ход сильнее")
		_coach.add_caption("Твоя ошибка от %s. Ты сыграл: %s. %s." % [_plain_date(str(item.get("date", ""))), item.get("played_label", ""), RezzxrCoach.TITLES[category]])
		if _focus == Focus.ANSWER or _controller.training_answer_shown:
			_render_answer(item["fen"])
		else:
			_coach.add_text(str(item.get("hint", "")))
			_coach.add_action(&"answer", "Показать ответ")
	elif review == null:
		_coach.add_heading("Проверяю ход")
	else:
		_coach.add_heading(_training_result, Palette.IDEA if _controller.state == GameController.State.SOLVED else Palette.THREAT,
				review.score_change_text())
		_coach.add_caption(review.label)
		match _focus:
			Focus.THREAT:
				_coach.add_text(review.threat_text)
			Focus.WHY:
				_coach.add_text(review.why)
			_:
				_coach.add_text(review.explanation)
		if _controller.state == GameController.State.PAUSED:
			_coach.add_action(&"retry", "Ещё раз", true)
			if not review.threat_arrows.is_empty():
				_coach.add_action(&"threat", "Показать угрозу")
			_coach.add_action(&"why", "Почему не мой ход?")
		elif _next_mistake() >= 0:
			_coach.add_action(&"next_mistake", "Следующая ошибка", true)
	_coach.add_action(&"leave", "Вернуться к партии")


## «2026-12-23» → «23.12.2026».
static func _plain_date(iso: String) -> String:
	var parts: PackedStringArray = iso.split("-")
	return "%s.%s.%s" % [parts[2], parts[1], parts[0]] if parts.size() == 3 else iso


func _render_plan() -> void:
	_coach.add_heading("План")
	for item: Insight in _controller.plan():
		_coach.add_point(item)
	_coach.add_action(&"back", "Назад")


func _render_game_over() -> void:
	var game: GameSession = _controller.session
	_coach.add_heading(game.result_text())
	_coach.add_counts(game.category_counts())
	var last: MoveReview = game.last_hero_review()
	if last != null and not game.resigned:
		_coach.add_subheading("Последний ход: %s" % last.label)
		_coach.add_text(last.explanation, true)
	if not game.hero_history.is_empty():
		_coach.add_action(&"lessons", "Разобрать партию", true)
	_coach.add_action(&"new_game", "Новая партия", game.hero_history.is_empty())
	if last != null and last.is_bad():
		_coach.add_action(&"retry", "Переиграть ход")
	if game.ply() > 0:
		_coach.add_action(&"copy", "Запись скопирована" if _record_copied else "Скопировать запись")


func _render_lessons() -> void:
	_coach.add_heading("Три урока партии")
	_coach.add_counts(_controller.session.category_counts())
	_coach.add_gap()
	for item: Insight in _lessons:
		var at: int = item.squares[0] if not item.squares.is_empty() else -1
		var on_board: bool = at >= 0 and _controller.session.reviews.has(at) \
				and item.text.contains(_controller.session.reviews[at].label)
		_coach.add_point(item, "На доске" if on_board else "")
	_coach.add_action(&"new_game", "Новая партия", true)
	if _xp.open_mistakes() > 0:
		_coach.add_action(&"next_mistake", "Решать мои ошибки")
	_coach.add_action(&"back", "К итогу партии")


# --- Действия --------------------------------------------------------------

func _on_action(id: StringName) -> void:
	match id:
		&"threat":
			_set_focus(Focus.THREAT)
		&"why":
			_set_focus(Focus.WHY)
		&"back":
			_set_focus(Focus.NONE)
		&"retry":
			_retry_note = ""
			_controller.start_retry()
		&"continue":
			_focus = Focus.NONE
			_controller.continue_game()
			_render()
		&"answer":
			_controller.show_answer()
			_set_focus(Focus.ANSWER)
		&"lessons":
			_lessons = _controller.finish_review()
			_set_focus(Focus.LESSONS)
		&"new_game":
			_new_game_dialog.open()
		&"copy":
			DisplayServer.clipboard_set(_controller.session.pgn())
			_record_copied = true
			_render_coach()
		&"leave":
			_controller.leave_training()
		&"next_mistake":
			var index: int = _next_mistake()
			if index >= 0:
				_on_solve_requested(index)


## Следующая нерешённая ошибка по кругу, или -1.
func _next_mistake() -> int:
	var count: int = _xp.mistakes.size()
	for step: int in range(1, count + 1):
		var index: int = (maxi(_controller.training_index, -1) + step) % count
		if _xp.mistakes[index]["solved"] == false and index != _controller.training_index:
			return index
	return -1


func _on_point(insight: Insight) -> void:
	if not insight.squares.is_empty():
		_go_to(insight.squares[0] + 1)


func _on_move_requested(move: int) -> void:
	_focus = Focus.NONE
	_retry_note = ""
	_attention.hide()
	_controller.play_move(move)


func _on_solve_requested(index: int) -> void:
	_tabs.current_tab = 0
	_controller.start_training(index)


func _on_new_game_confirmed(hero: int, fen: String) -> void:
	_tabs.current_tab = 0
	_controller.new_game(hero, fen)


## Сдача — в два нажатия: случайный клик не должен закончить партию.
func _on_resign_pressed() -> void:
	if not _resign_armed:
		_resign_armed = true
		_resign_button.text = "Точно сдаться?"
		await get_tree().create_timer(2.5).timeout
		_disarm_resign()
		return
	_disarm_resign()
	_controller.resign()


func _disarm_resign() -> void:
	_resign_armed = false
	_resign_button.text = "Сдаться"


func _on_engine_path_changed(path: String) -> void:
	_xp.set_setting("engine_path", path)
	_settings_page.show_connecting()
	_engine_line.text = "Запускаю движок…"
	_controller.restart_engine(path)


func _on_option_changed(key: String, value: bool) -> void:
	_xp.set_setting(key, value)
	_apply_settings()


func _on_strength_changed(value: float) -> void:
	_controller.opponent_elo = int(value)
	_update_strength_text()


func _update_strength_text() -> void:
	var elo: int = int(_strength.value)
	if _bridge.ready_for_work and not _bridge.status.is_stockfish:
		# Резервный движок никто не измерял, поэтому числа Elo рядом с ним не показываем.
		_strength_value.text = "мягко" if elo < 900 else ("средне" if elo < 1400 else "в полную силу")
		_strength.tooltip_text = "Играет резервный движок. Его сила не измерена в Elo."
	elif elo < 1320:
		_strength_value.text = "мягко, ~%d" % elo
		_strength.tooltip_text = "Ниже 1320 Stockfish не опускается. Здесь он намеренно выбирает не лучшие ходы, число условное."
	else:
		_strength_value.text = "%d Elo" % elo
		_strength.tooltip_text = "Сила моих ответов. Разбор твоих ходов всегда идёт на полной силе."


# --- События партии --------------------------------------------------------

func _on_status_changed(status: EngineStatus) -> void:
	_settings_page.show_status(status)
	_engine_line.text = status.headline()
	_engine_line.tooltip_text = status.details()
	_engine_line.add_theme_color_override("font_color", Palette.MUTED if status.is_stockfish else Palette.NOTE)
	_update_strength_text()


func _on_state_changed(state: GameController.State) -> void:
	_resign_button.disabled = _controller.is_training() or state == GameController.State.OVER
	_plan_button.disabled = state != GameController.State.HERO_TURN or _controller.active().is_over()
	if not _is_live():
		_update_turn_line()
		return
	_render_coach()
	_board.interactive = _controller.can_move() and _board_ply() == _controller.active().ply()
	_update_turn_line()


func _update_turn_line() -> void:
	var text: String = ""
	if not _is_live():
		text = "Просмотр хода. Нажми на доску, чтобы вернуться"
	else:
		match _controller.state:
			GameController.State.HERO_TURN:
				text = "Твой ход"
			GameController.State.CHECKING:
				text = "Проверяю твой ход…"
			GameController.State.PAUSED:
				text = "Пауза: реши, что делать с ошибкой"
			GameController.State.REPLYING:
				text = "Думаю над ответом…"
			GameController.State.SOLVED:
				text = "Решено"
			GameController.State.OVER:
				text = "Партия окончена"
	_turn_line.text = text


func _on_position_changed(animated: bool) -> void:
	var game: GameSession = _controller.active()
	if game.ply() == 0 or not animated:
		_attention.hide()
	if game.ply() == 0:
		_board.set_flipped(game.hero == ChessRules.BLACK)
		_eval_bar.set_flipped(_board.flipped)
	_view_ply = game.ply()
	_focus = Focus.NONE
	_render(animated)
	if animated:
		var previous: ChessRules = game.position_at(game.ply() - 1)
		var takes: bool = previous.board[ChessRules.move_to(game.moves[-1])] != 0
		_sfx.play(&"check" if game.position.in_check(game.position.turn) else (&"capture" if takes else &"move"))


func _on_analysis_updated(at: int, result: EngineResult) -> void:
	if at == _board_ply():
		_show_score(at, result)


func _on_review_ready(review: MoveReview) -> void:
	if review.is_hero:
		if review.category == RezzxrCoach.Category.BRILLIANT:
			_sfx.play(&"brilliant")
		elif review.is_serious():
			_sfx.play(&"bad")
	if _is_live():
		_render_board(false)
		_render_coach()
	_moves.show_game(_controller.active(), _view_ply)


func _on_attention(text: String) -> void:
	_attention_text.text = text
	_attention.show()
	_sfx.play(&"attention")


func _on_retry_finished(success: bool, gained: int) -> void:
	_retry_note = ""
	if success:
		_retry_note = "Исправлено с первой попытки. +%d опыта" % gained if gained > 0 else "Исправлено"
		_sfx.play(&"good")
	_render_coach()


func _on_training_started(_index: int) -> void:
	_training_result = ""


func _on_training_finished(success: bool, gained: int) -> void:
	if success:
		_training_result = "Верно. +%d опыта" % gained if gained > 0 else "Верно"
	else:
		var review: MoveReview = _controller.training.reviews.get(0)
		_training_result = "Пока нет" if review == null or review.is_bad() else "Играть можно, но есть ход сильнее"
	_sfx.play(&"good" if success else &"bad")
	_render_coach()


func _on_game_over() -> void:
	_record_copied = false
	_sfx.play(&"end")
	_attention.hide()
	_render()


func _on_level_up(level: int, title: String) -> void:
	_attention_text.text = "Новый уровень: %d, %s" % [level, title]
	_attention.show()
	_sfx.play(&"level")


func _update_tab_titles() -> void:
	var open: int = _xp.open_mistakes()
	_tabs.set_tab_title(0, "Партия")
	_tabs.set_tab_title(1, "Мои ошибки · %d" % open if open > 0 else "Мои ошибки")
	_tabs.set_tab_title(2, "Прогресс")
	_tabs.set_tab_title(3, "Настройки")


## Стрелки листают партию раньше, чем вкладки и кнопки заберут их себе для перехода фокуса.
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.is_pressed() or _new_game_dialog.visible or _tabs.current_tab != 0:
		return
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is Range:
		return
	if event.is_action("ui_left"):
		_go_to(_view_ply - 1)
	elif event.is_action("ui_right"):
		_go_to(_view_ply + 1)
	elif event.is_action("ui_cancel"):
		_go_live()
	else:
		return
	get_viewport().set_input_as_handled()

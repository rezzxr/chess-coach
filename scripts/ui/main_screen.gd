class_name MainScreen
extends Control
## Главный экран: связывает доску, тренера и партию. Правила и расчёты живут в других скриптах.

## REFUTE — наказание за ошибку разыгрывается на доске, OPENING — план после дебюта.
enum Focus { NONE, THREAT, WHY, REFUTE, PLAN, OPENING, LESSONS, ANSWER }

const MIN_SIDE_WIDTH: float = 500.0
const BOARD_CHROME_HEIGHT: float = 112.0
## Сколько держится один кадр, когда на доске разыгрывается наказание.
const STORY_SECONDS: float = 1.5

@onready var _controller: GameController = $Controller
@onready var _board: BoardView = %Board
@onready var _eval_bar: EvalBar = %EvalBar
@onready var _player_bar: PlayerBar = %PlayerBar
@onready var _coach: CoachPanel = %Coach
@onready var _attention: PanelContainer = %Attention
@onready var _attention_text: Label = %AttentionText
@onready var _moves: MovesList = %Moves
@onready var _tabs: TabContainer = %Tabs
@onready var _undo_button: Button = %Undo
@onready var _engine_badge: EngineBadge = %EngineBadge
@onready var _opponent_clock: ClockLabel = %OpponentClock
@onready var _hero_clock: ClockLabel = %HeroClock
@onready var _hunt_button: Button = %Hunt
@onready var _hunt_box: VBoxContainer = %HuntBox
@onready var _hunt_text: Label = %HuntText
@onready var _hunt_bar: ProgressBar = %HuntBar
@onready var _menu_button: Button = %Menu
@onready var _turn_line: Label = %TurnLine
@onready var _mistakes_page: MistakesPage = %MistakesPage
@onready var _progress_page: ProgressPage = %ProgressPage
@onready var _settings_page: SettingsPage = %SettingsPage
@onready var _new_game_dialog: NewGameDialog = %NewGameDialog
@onready var _plan_button: Button = %Plan
@onready var _resign_button: Button = %Resign
@onready var _layer_row: HFlowContainer = %Layers

var _services: AppServices
var _xp: XPManager
var _sfx: Sfx
var _focus: Focus = Focus.NONE
## Сколько полуходов сыграно в показанной позиции. Равно ply() — смотрим текущую.
var _view_ply: int = 0
var _layers: Dictionary[StringName, bool] = {}
var _lessons: Array[Insight] = []
var _training_result: String = ""
var _retry_note: String = ""
var _resign_armed: bool = false
var _menu_armed: bool = false
var _time: String = GameSetup.TIME_NONE
## Итог охоты на зевок: показывается над разбором ответного хода.
var _hunt_note: String = ""
var _hunt_note_color: Color = Palette.IDEA
## Премув уже виден на доске, поэтому его ход не анимируется.
var _firing_premove: bool = false
## Опыт до разбора блица: в конце показываем, сколько принесла вся партия.
var _xp_before: int = 0
var _low_time_warned: bool = false
var _postgame_done: int = 0
var _record_copied: bool = false
## Наказание за ошибку, которое сейчас разыгрывается на доске, и его кадр.
var _story: Refutation
var _frame: int = 0
var _story_ticket: int = 0
var _opening_plan: Array[Insight] = []
## План готов, но сейчас на доске разыгрывается наказание: покажем сразу после него.
var _plan_waiting: bool = false
var _danger_open: bool = false
var _lines_open: bool = false
var _compare_line: int = -1
var _telemetry: Label
var _engine_panel: PanelContainer
var _engine_panel_title: Label
var _engine_panel_text: Label
var _engine_download: Button


## Контроллеру нужны движок и прогресс раньше, чем сработает его _ready.
func _enter_tree() -> void:
	_services = AppServices.shared(self)
	_xp = _services.xp
	_sfx = _services.sfx
	var controller: GameController = $Controller
	controller.bridge = _services.bridge
	controller.xp = _xp


func _ready() -> void:
	_connect_controller()
	_connect_controls()
	_player_bar.setup(_xp)
	_mistakes_page.setup(_xp)
	_progress_page.setup(_xp)
	_settings_page.setup(_services)
	_engine_badge.setup(_services)
	_build_engine_panel()
	_services.bridge.status_changed.connect(_on_bridge_status)
	_controller.engine_failed.connect(_on_engine_failed)
	_xp.level_up.connect(_on_level_up)
	_xp.changed.connect(_update_tab_titles)
	_apply_settings()
	_update_tab_titles()
	get_viewport().size_changed.connect(_fit_board)
	_fit_board()
	_start_from_menu()
	if _xp.last_load_error != "":
		_attention_text.text = _xp.last_load_error
		_attention.show()


## Режим, цвет и часы выбраны в меню. Сцена, открытая напрямую, начинает обычную партию.
func _start_from_menu() -> void:
	var setup: GameSetup = _services.setup
	if setup.mode == GameSetup.Mode.MISTAKES and _services.mistake_index >= 0 and _services.mistake_index < _xp.mistakes.size():
		_controller.start_training(_services.mistake_index)
		_show_clocks()
		return
	_start_game(setup.hero, setup.fen, setup.time)


func _is_mistakes_mode() -> bool:
	return _services.setup.mode == GameSetup.Mode.MISTAKES


func _start_game(hero: int, fen: String, time: String) -> void:
	_forget_game(time)
	_services.setup.time = time
	_controller.new_game(hero, fen, _services.setup.make_clock(), _services.setup.mode == GameSetup.Mode.BLITZ)
	_show_clocks()


func _forget_game(time: String) -> void:
	_time = time
	_low_time_warned = false
	_postgame_done = 0
	_hunt_note = ""
	_retry_note = ""
	_plan_waiting = false
	_lessons.clear()
	_board.clear_premoves()


## Окончание своей партии ещё раз: часов нет, нарочных ошибок тоже.
func _play_ending() -> void:
	_forget_game(GameSetup.TIME_NONE)
	if _services.setup.mode != GameSetup.Mode.MISTAKES:
		_services.setup.mode = GameSetup.Mode.FREE
	_controller.play_ending()
	_show_clocks()


func _connect_controller() -> void:
	_controller.state_changed.connect(_on_state_changed)
	_controller.position_changed.connect(_on_position_changed)
	_controller.analysis_updated.connect(_on_analysis_updated)
	_controller.review_ready.connect(_on_review_ready)
	_controller.attention_raised.connect(_on_attention)
	_controller.retry_started.connect(_on_retry_started)
	_controller.retry_finished.connect(_on_retry_finished)
	_controller.training_started.connect(_on_training_started)
	_controller.training_finished.connect(_on_training_finished)
	_controller.game_over.connect(_on_game_over)
	_controller.flag_fell.connect(func(_side: int) -> void: _board.clear_premoves())
	_controller.hunt_started.connect(_on_hunt_started)
	_controller.hunt_expired.connect(_on_hunt_expired)
	_controller.hunt_finished.connect(_on_hunt_finished)
	_controller.postgame_progress.connect(_on_postgame_progress)
	_controller.postgame_finished.connect(_on_postgame_finished)
	_controller.game_over.connect(func() -> void: _xp_before = _xp.xp)
	_controller.undone.connect(_on_undone)
	_controller.opening_plan_ready.connect(_on_opening_plan_ready)
	_controller.danger_ready.connect(_on_danger_ready)


func _connect_controls() -> void:
	_board.move_requested.connect(_on_move_requested)
	_board.blocked_click.connect(_go_live)
	_board.premoves_changed.connect(func(_count: int) -> void: _update_turn_line())
	_board.premoves_cancelled.connect(func() -> void: _sfx.play(&"premove_cancel"))
	_coach.action_pressed.connect(_on_action)
	_coach.point_pressed.connect(_on_point)
	_moves.ply_selected.connect(_go_to)
	_mistakes_page.solve_requested.connect(_on_solve_requested)
	_settings_page.engine_path_changed.connect(_on_engine_path_changed)
	_settings_page.changed.connect(_on_setting_changed)
	_services.installer.installed.connect(func(_path: String) -> void: _controller.restart_engine(_services.engine_path()))
	_new_game_dialog.confirmed.connect(_on_new_game_confirmed)
	_undo_button.pressed.connect(_undo)
	_hunt_button.toggled.connect(_on_hunt_toggled)
	_menu_button.pressed.connect(_on_menu_pressed)
	_plan_button.pressed.connect(func() -> void: _set_focus(Focus.NONE if _focus == Focus.PLAN else Focus.PLAN))
	_resign_button.pressed.connect(_on_resign_pressed)
	%NewGame.pressed.connect(_open_new_game_dialog)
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
	_controller.pause_on_mistakes = _xp.settings["pause_on_mistakes"]
	_controller.attention_enabled = _xp.settings["attention"]
	_controller.hunt_enabled = _xp.settings["hunt"] == true
	_hunt_button.set_pressed_no_signal(_controller.hunt_enabled)
	_board.auto_queen = _xp.settings["auto_queen"] == true


## Доска занимает всю высоту, но не вытесняет колонку тренера: слева около 60% ширины окна.
func _fit_board() -> void:
	var area: Vector2 = get_viewport_rect().size
	var left: float = (area.x - 40.0 - 24.0) * 0.6
	var side: float = minf(area.y - 40.0 - BOARD_CHROME_HEIGHT, left - 36.0 - 10.0)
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
	_show_moves()
	_update_turn_line()


func _show_moves() -> void:
	var hidden: int = _controller.hunt.ply if _controller.is_hunting() else -1
	_moves.show_game(_controller.active(), _view_ply, hidden)


## Разбор, о котором сейчас говорит тренер: последний ход ученика или выбранный в записи.
func _subject() -> MoveReview:
	var game: GameSession = _controller.active()
	if _is_live():
		if _controller.is_hunting():
			return null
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


func _is_story() -> bool:
	return _focus == Focus.REFUTE and _story != null


func _render_board(animated: bool) -> void:
	if _is_story():
		_render_story_board(animated)
		return
	var game: GameSession = _controller.active()
	var shown_ply: int = _board_ply()
	var pos: ChessRules = game.position if shown_ply == game.ply() else game.position_at(shown_ply)
	var move: int = game.moves[shown_ply - 1] if shown_ply > 0 else 0
	_board.premoves_visible = shown_ply == game.ply()
	_board.show_position(pos, move, animated, _firing_premove)
	_board.clear_annotations()
	_update_board_input()
	BoardLayers.apply(_board, pos, _layers, game.hero)
	var subject: MoveReview = _subject()
	match _focus:
		Focus.THREAT:
			if subject != null:
				_board.add_arrows(subject.threat_arrows.slice(1), Palette.FAINT, 0.1)
				_board.add_arrows(subject.threat_arrows.slice(0, 1), Palette.THREAT)
		Focus.WHY:
			if subject != null:
				_board.add_arrows([Vector2i(ChessRules.move_from(subject.move), ChessRules.move_to(subject.move))], Palette.ORANGE, 0.12)
				_board.add_arrows(subject.best_arrows, Palette.IDEA)
		Focus.PLAN:
			for item: Insight in _controller.plan():
				_board.add_marks(item.squares, Palette.NOTE)
				_board.add_arrows(item.arrows, Palette.NOTE, 0.12)
		Focus.OPENING:
			_board.add_marks(_opening_plan[0].squares, Palette.NOTE)
			_board.add_arrows(_opening_plan[0].arrows, Palette.NOTE)
			_board.add_marks(_opening_plan[1].squares, Palette.IDEA)
		Focus.ANSWER:
			_board.add_arrows(_answer_arrows(), Palette.IDEA)
		Focus.NONE:
			_annotate_last_move(game, shown_ply)
			_annotate_danger()
	_annotate_compare(subject)
	_update_eval(shown_ply)


## Кадр наказания: позиция и стрелка следующего хода. Красным — соперник и сама ошибка, зелёным — лучший ход.
func _render_story_board(animated: bool) -> void:
	var frame: Refutation.Frame = _story.frames[_frame]
	_board.premoves_visible = false
	_board.show_position(frame.rules, frame.played, animated)
	_board.clear_annotations()
	_update_board_input()
	_board.set_layers([], [], {})
	if frame.next != 0:
		var arrow: Array[Vector2i] = [Vector2i(ChessRules.move_from(frame.next), ChessRules.move_to(frame.next))]
		_board.add_arrows(arrow, Palette.NOTE if frame.next_is_hero and _frame > 0 else Palette.THREAT, 0.17 if _frame > 0 else 0.12)
	if _frame == 0 and _story.better_move != 0:
		var better: Array[Vector2i] = [Vector2i(ChessRules.move_from(_story.better_move), ChessRules.move_to(_story.better_move))]
		_board.add_arrows(better, Palette.IDEA)
	if _frame == _story.last_index() and _story.lost_square >= 0:
		_board.add_marks(PackedInt32Array([_story.lost_square]), Palette.THREAT)


## Выбранная линия сравнения: свои ходы зелёным, ответы соперника оранжевым.
func _annotate_compare(subject: MoveReview) -> void:
	if not _lines_open or _compare_line < 0 or subject == null or not subject.is_hero:
		return
	if subject.lines_before.is_empty():
		return
	var line: EngineLine = subject.lines_before[mini(_compare_line, subject.lines_before.size() - 1)]
	var pos: ChessRules = ChessRules.new(subject.before_fen)
	for i: int in mini(3, line.pv.size()):
		var move: int = pos.move_from_uci(line.pv[i])
		if move == 0:
			break
		_board.add_arrows([Vector2i(ChessRules.move_from(move), ChessRules.move_to(move))],
			Palette.IDEA if i % 2 == 0 else Palette.ORANGE, 0.17 if i == 0 else 0.12)
		pos.make_move(move)


func _annotate_danger() -> void:
	if not _danger_open or not _is_live() or not _controller.can_ask_danger():
		return
	var threat: Insight = _controller.danger()
	if threat != null and not threat.good:
		_board.add_marks(threat.squares, Palette.THREAT)
		_board.add_arrows(threat.arrows, Palette.THREAT)


## Своим ходом фигуры берёт ученик, чужим — он же, но уже для премува.
func _update_board_input() -> void:
	var live: bool = _is_live() and _board_ply() == _controller.active().ply() and not _is_story()
	var waiting: bool = _controller.state in [GameController.State.CHECKING, GameController.State.REPLYING]
	var engine_ok: bool = _services.bridge.status.link == EngineStatus.Link.STOCKFISH
	_board.interactive = live and _controller.can_move() and engine_ok
	_board.premove_color = _controller.active().hero if live and waiting and not _controller.is_training() else -1


func _annotate_last_move(game: GameSession, shown_ply: int) -> void:
	if not game.reviews.has(shown_ply - 1) or _is_hidden(shown_ply - 1):
		return
	var review: MoveReview = game.reviews[shown_ply - 1]
	# В текущей позиции значок гаснет сам (flash_badge), а при просмотре истории держится.
	if not _is_live():
		_board.pin_badge(ChessRules.move_to(review.move), review.category)
	for insight: Insight in review.insights:
		if insight.good and insight.skill == Insight.TACTICS and review.is_hero:
			_board.add_arrows(insight.arrows, Palette.IDEA, 0.11)
			break


## Разбор хода, которым rezzxr нарочно ошибся, раскрыл бы загадку раньше времени.
func _is_hidden(at: int) -> bool:
	return _controller.is_hunting() and at >= _controller.hunt.ply


func _update_eval(at: int) -> void:
	var game: GameSession = _controller.active()
	# В тренировке оценка до ответа выдала бы, что здесь есть удар.
	var unanswered: bool = _controller.is_training() and game.ply() == 0
	_eval_bar.masked = unanswered or _is_hidden(at - 1) or _controller.blitz and not game.is_over() and not _controller.is_training()
	if at == game.ply() and game.is_over():
		var loser: int = game.loser()
		_eval_bar.set_score(0 if loser < 0 else (-EngineLine.MATE_SCORE if loser == ChessRules.WHITE else EngineLine.MATE_SCORE))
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
	var ask_danger: bool = _is_live() and _focus == Focus.NONE and _controller.can_ask_danger()
	if ask_danger and _danger_open:
		_render_danger()
	if _is_story():
		_render_story()
	elif _focus == Focus.PLAN:
		_render_plan()
	elif _focus == Focus.OPENING:
		_render_opening_plan()
	elif _focus == Focus.LESSONS:
		_render_lessons()
	elif _controller.is_training():
		_render_training()
	elif _controller.is_hunting() and _is_live():
		_render_hunt()
	elif _controller.blitz and _controller.state != GameController.State.OVER:
		_render_blitz()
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
	if ask_danger:
		_coach.add_action(&"danger", "Скрыть угрозу" if _danger_open else "Что грозит?")


## Раскрывается только по кнопке: сначала ученик ищет угрозу сам.
func _render_danger() -> void:
	var threat: Insight = _controller.danger()
	_coach.add_subheading("Что грозит", Palette.THREAT if threat != null and not threat.good else Palette.TEXT)
	_coach.add_text(threat.text if threat != null else "Ещё считаю, секунду…")
	_coach.add_gap()


func _render_story() -> void:
	_coach.add_heading("Почему не мой ход?")
	var words: PackedStringArray = _story.steps_until(_frame)
	if _frame == 0:
		_coach.add_text("Оранжевая стрелка — твой ход, зелёная — лучший. Сейчас покажу, чем твой ход наказывают.")
	for i: int in words.size():
		_coach.add_text("%d. %s" % [i + 1, words[i]])
	if _frame == _story.last_index():
		_coach.add_subheading(_story.verdict, Palette.THREAT)
		_coach.add_text(_story.better)
		var is_last: bool = _controller.is_training() or _subject() == _controller.session.last_hero_review()
		if _controller.can_retry() and is_last:
			_coach.add_action(&"retry", "Ещё раз" if _controller.is_training() else "Переиграть ход", true)
		_coach.add_action(&"replay", "Показать снова")
	_coach.add_action(&"back", "Назад к разбору")


func _render_opening_plan() -> void:
	_coach.add_heading("Дебют позади. План")
	for item: Insight in _opening_plan:
		_coach.add_point(item)
	_coach.add_action(&"back", "Понятно", true)


func _render_welcome() -> void:
	if _controller.ending:
		_coach.add_heading("Доигрываем окончание")
		_coach.add_text("Это позиция из твоей партии. Выигрывай лучшую, спасай худшую: нарочно ошибаться я не буду.")
		_coach.add_text("Начни с короля: в окончании он сильная фигура, веди его к центру.", true)
		return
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
			_coach.add_caption("Зелёная стрелка — лучший ход, оранжевая — твой.")
		_:
			if _hunt_note != "" and _is_live():
				_coach.add_subheading(_hunt_note, _hunt_note_color)
			if _retry_note != "" and _is_live():
				_coach.add_subheading(_retry_note, Palette.IDEA)
			_coach.add_text(review.explanation)
			if review.is_hero:
				_render_four_blocks(review)
				_render_lines(review)
			_render_reply(review)
	_review_actions(review)


## Четыре блока после каждого хода ученика — всегда, не только после ошибок.
func _render_four_blocks(review: MoveReview) -> void:
	if review.better_text == "" and review.facts_text == "":
		return
	_coach.add_gap(10.0)
	_coach.add_subheading("1) Куда было лучше пойти:", Palette.IDEA)
	_coach.add_text(review.better_text)
	_coach.add_subheading("2) Почему там лучше (конкретные факты на доске):")
	_coach.add_text(review.facts_text)
	_coach.add_subheading("3) Что будет дальше (проверка на 2–3 полухода):")
	_coach.add_text(review.next_text)
	_coach.add_subheading("4) Что проверить перед следующим ходом:", Palette.NOTE)
	_coach.add_text(review.check_text)


## «Сравнить 3 линии»: клик по линии показывает её стрелками и объясняет разницу простым языком.
func _render_lines(review: MoveReview) -> void:
	if not _lines_open or review.lines_before.is_empty():
		return
	_coach.add_gap(10.0)
	_coach.add_subheading("Три линии Stockfish 2500")
	_coach.add_caption("Зелёная стрелка — главный ход линии, оранжевая — ответ соперника. Нажми на линию, чтобы увидеть её на доске.")
	var before: ChessRules = ChessRules.new(review.before_fen)
	for i: int in review.lines_before.size():
		var line: EngineLine = review.lines_before[i]
		var first: int = before.move_from_uci(line.best_move())
		var spoken: String = RuText.describe_move(before, first, _controller.session.hero) if first != 0 else line.best_move()
		var mark: String = " ●" if i == _compare_line else ""
		_coach.add_action(&"line%d" % i, "Линия %d%s: %s (%s)" % [i + 1, mark, spoken, EngineLine.format_score(line.score())])
	if _compare_line >= 0 and _compare_line < review.lines_before.size():
		var chosen: EngineLine = review.lines_before[_compare_line]
		var intent: Insight = _controller.coach.line_intent(before, chosen.best_move())
		_coach.add_subheading("Линия %d: %s" % [_compare_line + 1, intent.title.to_lower()],
			Palette.IDEA if _compare_line == 0 else Palette.TEXT)
		_coach.add_text(intent.text)
		var route: String = RuText.describe_line(before, chosen.pv, _controller.session.hero, 3)
		if route != "":
			_coach.add_text("Дальше по линии: %s." % route)


func _review_heading(review: MoveReview) -> void:
	var who: String = "" if review.is_hero else "Мой ход: "
	_coach.add_heading(who + (RezzxrCoach.TITLES[review.category].to_lower() if not review.is_hero else RezzxrCoach.TITLES[review.category]),
			Palette.category(review.category), review.score_change_text(),
			"Оценка до и после хода в пешках, со стороны того, кто ходил.\nГлубина расчёта: %d. Шансы: %d%% → %d%%." % [
			review.depth, roundi(review.win_before), roundi(review.win_after)])
	_coach.add_caption("Ход %d" % review.move_number())


## Ответ rezzxr показывается под разбором хода ученика, чтобы одно не стирало другое.
func _render_reply(review: MoveReview) -> void:
	var game: GameSession = _controller.active()
	if not _is_live() or not review.is_hero or review.ply != game.ply() - 2:
		return
	_coach.add_gap()
	var at: int = game.ply() - 1
	if game.reviews.has(at):
		var reply: MoveReview = game.reviews[at]
		_coach.add_subheading("Мой ответ")
		_coach.add_text(reply.explanation, true)
	else:
		_coach.add_subheading("Мой ответ")
		_coach.add_text(_spoken_move(game, at), true)


## «Мой конь прыгнул с g8 на f6.»
static func _spoken_move(game: GameSession, at: int) -> String:
	return RuText.capitalize_first(RuText.describe_move(game.position_at(at), game.moves[at], game.hero)) + "."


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
	if not review.lines_before.is_empty() and _focus == Focus.NONE:
		_coach.add_action(&"lines", "Скрыть линии" if _lines_open else "Сравнить 3 линии")
	if paused:
		_coach.add_action(&"continue", "Играть дальше")


func _render_retry() -> void:
	var review: MoveReview = _controller.retry
	_coach.add_heading("Переиграй ход")
	_coach.add_caption("%s: %s." % [RezzxrCoach.TITLES[review.category], review.spoken])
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


## До ответа — ни темы, ни оценки, ни намёка, ошибка здесь была или спокойная игра.
func _render_training() -> void:
	var item: Dictionary = _xp.mistakes[_controller.training_index]
	var quiet: bool = _xp.is_quiet(_controller.training_index)
	var review: MoveReview = _controller.training.reviews.get(0)
	if _controller.state == GameController.State.HERO_TURN:
		_coach.add_heading("Найди лучший ход")
		_coach.add_caption("%s. Ты играл %s." % [MistakesPage.describe(item), "белыми" if _controller.training.hero == ChessRules.WHITE else "чёрными"])
		if _focus == Focus.ANSWER or _controller.training_answer_shown:
			_render_answer(item["fen"])
		else:
			_coach.add_text("Здесь может быть удар, а может быть обычная спокойная игра. Реши сам, как за доской.")
			_coach.add_action(&"answer", "Показать ответ")
	elif review == null:
		_coach.add_heading("Проверяю ход")
	else:
		var solved: bool = _controller.state == GameController.State.SOLVED
		_coach.add_heading(_training_result, Palette.IDEA if solved else Palette.THREAT, review.score_change_text())
		match _focus:
			Focus.THREAT:
				_coach.add_text(review.threat_text)
			Focus.WHY:
				_coach.add_text(review.why)
			_:
				_coach.add_text(review.explanation)
				if solved:
					_coach.add_text(_training_story(item, quiet), true)
		if _controller.state == GameController.State.PAUSED:
			_coach.add_action(&"retry", "Ещё раз", true)
			if not review.threat_arrows.is_empty():
				_coach.add_action(&"threat", "Показать угрозу")
			_coach.add_action(&"why", "Почему не мой ход?")
		elif solved:
			if _next_mistake() >= 0:
				_coach.add_action(&"next_mistake", "Следующая позиция", true)
			if not quiet and item.has("refutation") and str(item.get("played", "")) != review.uci:
				_coach.add_action(&"old_mistake", "Чем это кончилось в партии")
	_coach.add_action(&"leave", "В меню" if _is_mistakes_mode() else "Вернуться к партии")


func _training_story(item: Dictionary, quiet: bool) -> String:
	if quiet:
		return "Это была спокойная позиция: ошибки ты здесь не делал, подходило несколько ходов."
	var pos: ChessRules = ChessRules.new(item["fen"])
	var played: int = pos.move_from_uci(str(item.get("played", "")))
	var category: int = item["category"]
	return "" if played == 0 else "В партии здесь было хуже. %s: %s." % [RezzxrCoach.TITLES[category], RuText.describe_move(pos, played, pos.turn)]


func _render_plan() -> void:
	_coach.add_heading("План на эту позицию")
	for item: Insight in _controller.plan():
		_coach.add_point(item)
	_coach.add_action(&"back", "Назад")


func _render_game_over() -> void:
	var game: GameSession = _controller.session
	_coach.add_heading(game.result_text())
	_coach.add_counts(game.category_counts())
	if _controller.is_postgame_running():
		_render_postgame()
		return
	var last: MoveReview = game.last_hero_review()
	if last != null and not game.resigned and not _controller.blitz:
		_coach.add_subheading("Твой последний ход")
		_coach.add_text(last.explanation, true)
	if not game.hero_history.is_empty():
		_coach.add_action(&"lessons", "Разобрать партию", true)
	_coach.add_action(&"new_game", "Новая партия", game.hero_history.is_empty())
	if _controller.can_retry():
		_coach.add_action(&"retry", "Переиграть ход")
	if game.ply() > 0:
		_coach.add_action(&"copy", "Запись скопирована" if _record_copied else "Скопировать запись")


func _render_lessons() -> void:
	_coach.add_heading("Три урока партии")
	_coach.add_counts(_controller.session.category_counts())
	var ending: int = _controller.session.ending_ply()
	if ending >= 0:
		_coach.add_caption("Окончание началось на ходу %d: его можно сыграть заново." % _controller.session.position_at(ending).fullmove)
	else:
		_coach.add_gap()
	for item: Insight in _lessons:
		var at: int = item.squares[0] if not item.squares.is_empty() else -1
		var on_board: bool = at >= 0 and _controller.session.reviews.has(at) \
				and item.text.contains(_controller.session.reviews[at].spoken)
		_coach.add_point(item, "На доске" if on_board else "")
	if ending >= 0:
		_coach.add_action(&"ending", "Доиграть окончание отсюда" if ending > 0 else "Начать окончание заново", true)
	_coach.add_action(&"new_game", "Новая партия", ending < 0)
	if _xp.open_mistakes() > 0:
		_coach.add_action(&"next_mistake", "Решать мои ошибки")
	_coach.add_action(&"back", "К итогу партии")


# --- Действия --------------------------------------------------------------

# --- Движок: красная плашка с причиной, перезапуск, телеметрия -------------

## Большая красная панель поверх игры: точная причина отказа Stockfish и журнал путей.
func _build_engine_panel() -> void:
	_engine_panel = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("6e1b12")
	style.border_color = Palette.THREAT
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	style.content_margin_top = 14.0
	style.content_margin_bottom = 14.0
	_engine_panel.add_theme_stylebox_override("panel", style)
	_engine_panel.anchor_left = 0.5
	_engine_panel.anchor_right = 0.5
	_engine_panel.offset_left = -420.0
	_engine_panel.offset_right = 420.0
	_engine_panel.offset_top = 14.0
	_engine_panel.offset_bottom = 14.0
	_engine_panel.custom_minimum_size = Vector2(840, 0)
	_engine_panel.visible = false
	_engine_panel.z_index = 50
	add_child(_engine_panel)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_engine_panel.add_child(box)
	_engine_panel_title = CoachPanel.make_label("Stockfish не отвечает", &"TitleLabel")
	_engine_panel_title.add_theme_color_override("font_color", Color.WHITE)
	box.add_child(_engine_panel_title)
	_engine_panel_text = CoachPanel.make_label("", &"")
	_engine_panel_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_engine_panel_text.add_theme_color_override("font_color", Color("f6e3dc"))
	box.add_child(_engine_panel_text)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var restart_button: Button = Button.new()
	restart_button.text = "Перезапустить движок"
	restart_button.pressed.connect(_on_engine_restart)
	row.add_child(restart_button)
	_engine_download = Button.new()
	_engine_download.text = "Скачать Stockfish"
	_engine_download.pressed.connect(func() -> void: _services.installer.start())
	row.add_child(_engine_download)
	_telemetry = CoachPanel.make_label("", &"MutedLabel")
	_telemetry.clip_text = true
	var board_column: VBoxContainer = get_node("Margin/Columns/BoardColumn") as VBoxContainer
	board_column.add_child(_telemetry)
	_update_engine_panel()


func _update_engine_panel() -> void:
	if _engine_panel == null:
		return
	var bridge: StockfishBridge = _services.bridge
	var st: EngineStatus = bridge.status
	var broken: bool = st.link in [EngineStatus.Link.MISSING, EngineStatus.Link.BROKEN]
	_engine_panel.visible = broken
	if not broken:
		return
	_engine_panel_title.text = "Stockfish не найден" if st.link == EngineStatus.Link.MISSING else "Stockfish не отвечает"
	var lines: PackedStringArray = PackedStringArray()
	if st.note != "":
		lines.append(st.note)
	lines.append("Диагностика по каждому пути:")
	var shown: PackedStringArray = bridge.diagnostics.slice(maxi(0, bridge.diagnostics.size() - 18))
	for entry: String in shown:
		lines.append("• " + entry)
	_engine_panel_text.text = "\n".join(lines)
	_engine_download.visible = st.link == EngineStatus.Link.MISSING and StockfishInstaller.is_supported()
	_update_telemetry()


func _on_bridge_status(_status: EngineStatus) -> void:
	_update_engine_panel()
	_update_board_input()
	_update_telemetry()


func _on_engine_failed(_note: String) -> void:
	_update_engine_panel()
	_sfx.play(&"attention")


func _on_engine_restart() -> void:
	_controller.restart_engine(_services.engine_path())


## Живая строка телеметрии из статуса моста: имя, PID, глубина, оценка, сырой bestmove.
func _update_telemetry() -> void:
	if _telemetry == null or _services == null:
		return
	var text: String = _services.bridge.status.telemetry()
	if text != _telemetry.text:
		_telemetry.text = text


func _on_action(id: StringName) -> void:
	var key: String = String(id)
	if key in ["line0", "line1", "line2"]:
		_compare_line = key[4].to_int()
		_render()
		return
	match id:
		&"lines":
			_lines_open = not _lines_open
			if not _lines_open:
				_compare_line = -1
			_render()
		&"threat":
			_set_focus(Focus.THREAT)
		&"why":
			var review: MoveReview = _subject()
			if review != null and review.is_bad():
				_open_story(_controller.coach.refute(review.before_fen, review.uci, review.reply_line, review.best_line, review.score_after))
			else:
				_set_focus(Focus.WHY)
		&"old_mistake":
			var item: Dictionary = _xp.mistakes[_controller.training_index]
			_open_story(_controller.coach.refute(item["fen"], item["played"], PackedStringArray(item.get("refutation", [])),
					PackedStringArray(item.get("best_line", [])), int(item.get("score_after", 0))))
		&"replay":
			_open_story(_story)
		&"danger":
			_danger_open = not _danger_open
			_render()
		&"ending":
			_play_ending()
		&"back":
			_focus = Focus.NONE
			if _plan_waiting and _is_live() and _controller.can_move():
				_plan_waiting = false
				_on_opening_plan_ready()
			else:
				_render()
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
			_open_new_game_dialog()
		&"copy":
			DisplayServer.clipboard_set(_controller.session.pgn())
			_record_copied = true
			_render_coach()
		&"leave":
			if _is_mistakes_mode():
				_services.open_menu()
			else:
				_controller.leave_training()
				_show_clocks()
		&"next_mistake":
			var index: int = _next_mistake()
			if index >= 0:
				_on_solve_requested(index)


## Следующая позиция для решения: ошибки идут вперемешку со спокойными. -1 — ошибок не осталось.
func _next_mistake() -> int:
	return _xp.next_training(_controller.training_index)


## Разыгрывает наказание с первого кадра. Любой другой экран тренера останавливает показ.
func _open_story(story: Refutation) -> void:
	_story = story
	_frame = 0
	_focus = Focus.REFUTE
	_render()
	_story_ticket += 1
	var ticket: int = _story_ticket
	while _frame < _story.last_index():
		await get_tree().create_timer(STORY_SECONDS).timeout
		if ticket != _story_ticket or not _is_story():
			return
		_frame += 1
		_render_board(true)
		_render_coach()
		_sfx.play(&"move")


func _on_opening_plan_ready() -> void:
	if not _is_live() or _focus not in [Focus.NONE, Focus.OPENING]:
		_plan_waiting = true
		return
	_opening_plan = _controller.opening_plan()
	_set_focus(Focus.OPENING)


func _on_danger_ready() -> void:
	if _danger_open and _is_live() and _focus == Focus.NONE:
		_render()


# --- Отмена хода -----------------------------------------------------------

func _undo() -> void:
	if _controller.can_undo():
		_board.clear_premoves()
		_controller.undo()


## Всё, что говорило об отменённом ходе, убирается с доски и из карточки.
func _on_undone() -> void:
	_story = null
	_lines_open = false
	_compare_line = -1
	_retry_note = ""
	_hunt_note = ""
	_plan_waiting = false
	_record_copied = false
	_lessons.clear()
	_hunt_box.hide()
	_attention.hide()
	_board.clear_user_marks()
	_sfx.play(&"premove_cancel")


func _on_point(insight: Insight) -> void:
	if not insight.squares.is_empty():
		_go_to(insight.squares[0] + 1)


func _on_move_requested(move: int) -> void:
	_focus = Focus.NONE
	_retry_note = ""
	_hunt_note = ""
	_attention.hide()
	_controller.play_move(move)


func _on_solve_requested(index: int) -> void:
	_tabs.current_tab = 0
	_board.clear_premoves()
	_controller.start_training(index)
	_show_clocks()


func _open_new_game_dialog() -> void:
	_new_game_dialog.open(_time, _controller.blitz)


func _on_new_game_confirmed(hero: int, fen: String, time: String) -> void:
	_tabs.current_tab = 0
	if _is_mistakes_mode():
		_services.setup.mode = GameSetup.Mode.FREE
	_start_game(hero, fen, time)


## Выход посреди партии — тоже в два нажатия.
func _on_menu_pressed() -> void:
	var playing: bool = not _is_mistakes_mode() and not _controller.session.is_over() and _controller.session.ply() > 0
	if (playing or _controller.is_postgame_running()) and not _menu_armed:
		_menu_armed = true
		_menu_button.text = "Бросить партию?" if playing else "Бросить разбор?"
		await get_tree().create_timer(2.5).timeout
		_menu_armed = false
		_menu_button.text = "Меню"
		return
	_services.open_menu()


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
	_controller.restart_engine(path)


func _on_setting_changed(key: String) -> void:
	_apply_settings()
	if key == "board_theme":
		_render_board(false)


# --- События партии --------------------------------------------------------

func _on_state_changed(state: GameController.State) -> void:
	_undo_button.disabled = not _controller.can_undo()
	_resign_button.disabled = _controller.is_training() or state == GameController.State.OVER
	# В тренировке план выдал бы тему позиции.
	_plan_button.disabled = state != GameController.State.HERO_TURN or _controller.active().is_over() or _controller.is_training()
	if not _is_live():
		_update_turn_line()
		return
	_render_coach()
	_update_board_input()
	_update_turn_line()
	if state == GameController.State.HERO_TURN and not _board.premoves.is_empty():
		_fire_premove.call_deferred()


## Ответ rezzxr пришёл: первый премув играется сразу, если он ещё возможен.
func _fire_premove() -> void:
	if not _is_live() or not _controller.can_move() or _controller.is_training():
		return
	var move: int = _board.take_premove()
	if move == 0:
		return
	_firing_premove = true
	_on_move_requested(move)
	_firing_premove = false


func _update_turn_line() -> void:
	var text: String = ""
	if not _is_live():
		text = "Просмотр. Нажми на доску, чтобы вернуться"
	else:
		match _controller.state:
			GameController.State.HERO_TURN:
				text = "Твой ход"
				if _controller.is_hunting():
					text = "Найди наказание"
			GameController.State.CHECKING:
				text = "Проверяю твой ход…"
			GameController.State.PAUSED:
				text = "Пауза после ошибки"
			GameController.State.REPLYING:
				text = "Думаю над ответом…"
			GameController.State.SOLVED:
				text = "Решено"
			GameController.State.OVER:
				text = "Партия окончена"
	var queued: int = _board.premoves.items.size()
	if queued > 0 and _is_live():
		text = "Премувы: %d из %d" % [queued, PremoveQueue.LIMIT]
	_turn_line.text = text


func _on_position_changed(animated: bool) -> void:
	var game: GameSession = _controller.active()
	if game.ply() == 0 or not animated:
		_attention.hide()
	if game.ply() == 0:
		_board.set_flipped(game.hero == ChessRules.BLACK)
		_eval_bar.set_flipped(_board.flipped)
	_view_ply = game.ply()
	_danger_open = false
	_undo_button.disabled = not _controller.can_undo()
	# Мой ответ пришёл посреди показа наказания: досматриваем, доска обновится по кнопке «Назад».
	if not (_is_story() and animated and game.is_hero_turn()):
		_focus = Focus.NONE
	_render(animated)
	if animated:
		_board.clear_user_marks()
		_sfx.play(_move_sound(game))


func _move_sound(game: GameSession) -> StringName:
	var move: int = game.moves[-1]
	if game.position.in_check(game.position.turn):
		return &"check"
	if ChessRules.move_flag(move) == ChessRules.FLAG_CASTLE:
		return &"castle"
	var takes: bool = game.position_at(game.ply() - 1).board[ChessRules.move_to(move)] != 0 \
			or ChessRules.move_flag(move) == ChessRules.FLAG_EN_PASSANT
	if takes:
		return &"capture"
	return &"premove" if _firing_premove else &"move"


func _on_analysis_updated(at: int, result: EngineResult) -> void:
	if at == _board_ply() and not _eval_bar.masked:
		_show_score(at, result)


func _on_review_ready(review: MoveReview) -> void:
	if review.is_hero:
		_compare_line = -1
		if review.category == RezzxrCoach.Category.BRILLIANT:
			_sfx.play(&"brilliant")
		elif review.category == RezzxrCoach.Category.BLUNDER:
			_sfx.play(&"blunder")
		elif review.is_serious():
			_sfx.play(&"bad")
	if _is_live():
		_render_board(false)
		_render_coach()
		if not _is_hidden(review.ply) and not _is_story():
			_board.flash_badge(ChessRules.move_to(review.move), review.category)
	_show_moves()


func _on_attention(text: String) -> void:
	_attention_text.text = text
	_attention.show()
	_sfx.play(&"attention")


func _on_retry_started(_review: MoveReview) -> void:
	_board.clear_premoves()
	_hunt_box.hide()
	_hunt_note = ""
	_set_focus(Focus.NONE)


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


# --- Часы ------------------------------------------------------------------

func _show_clocks() -> void:
	var timed: bool = _controller.clock != null and not _controller.is_training()
	_opponent_clock.visible = timed
	_hero_clock.visible = timed
	_hunt_button.visible = not _controller.blitz
	_plan_button.visible = not _controller.blitz
	_update_clocks()


func _update_clocks() -> void:
	var clock: ChessClock = _controller.clock
	if clock == null or not _hero_clock.visible:
		return
	var hero: int = _controller.session.hero
	var side: int = _controller.running_side()
	_hero_clock.show_time(clock.remaining[hero], side == hero)
	_opponent_clock.show_time(clock.remaining[1 - hero], side == 1 - hero)
	if side == hero and not _low_time_warned and clock.remaining[hero] < ChessClock.LOW_TIME_MS:
		_low_time_warned = true
		_sfx.play(&"low_time")


func _process(_delta: float) -> void:
	_update_clocks()
	_update_telemetry()
	if _hunt_box.visible:
		_hunt_bar.value = _controller.hunt.time_left


# --- Охота на зевок --------------------------------------------------------

func _on_hunt_toggled(on: bool) -> void:
	_xp.set_setting("hunt", on)
	_controller.hunt_enabled = on


func _on_hunt_started() -> void:
	_hunt_text.text = "Накажи меня за %d секунд" % int(BlunderHunt.SECONDS)
	_hunt_bar.value = BlunderHunt.SECONDS
	_hunt_box.show()
	_attention.hide()
	_focus = Focus.NONE
	_sfx.play(&"hunt")
	_render()


func _on_hunt_expired() -> void:
	_hunt_text.text = "Время вышло, но наказать меня ещё можно"
	_sfx.play(&"attention")


func _on_hunt_finished(success: bool, in_time: bool, gained: int) -> void:
	_hunt_box.hide()
	if success and in_time:
		_hunt_note = "Поймал. +%d опыта" % gained
	elif success:
		_hunt_note = "Нашёл, но не уложился в %d секунд" % int(BlunderHunt.SECONDS)
	else:
		_hunt_note = "Я подставился нарочно, а ты прошёл мимо"
	_hunt_note_color = Palette.IDEA if success else Palette.NOTE
	if success:
		_sfx.play(&"good")
	_render_coach()


func _render_hunt() -> void:
	var game: GameSession = _controller.session
	_coach.add_heading("Охота на зевок", Palette.NOTE)
	_coach.add_caption(_spoken_move(game, game.ply() - 1))
	_coach.add_text("Этот ход — ошибка, и сделал я её нарочно. Посмотри, что он бросил без защиты, какую линию открыл и какой у тебя есть шах или взятие.")
	_coach.add_text("Оценку и подсказки я пока спрятал. Ответишь вовремя и точно — получишь %d опыта." % XPManager.XP_HUNT, true)


# --- Блиц ------------------------------------------------------------------

func _render_blitz() -> void:
	_coach.add_heading("Блиц %s" % _time)
	_coach.add_text("Играем всерьёз: до конца партии я молчу. Потом разберу каждый ход.")
	_coach.add_text("Пока думаю я, ставь премувы: перетащи фигуру заранее, в очереди до %d ходов. Правая кнопка или Esc отменяют всю очередь." % PremoveQueue.LIMIT, true)


func _render_postgame() -> void:
	_coach.add_subheading("Разбираю партию: ход %d из %d" % [_postgame_done, _controller.session.ply()])
	_coach.add_caption("Готовые ходы уже можно открыть в записи.")


func _on_postgame_progress(done: int, _total: int) -> void:
	_postgame_done = done
	if _controller.is_training():
		return
	_show_moves()
	if _is_live() and _focus == Focus.NONE:
		_render_coach()


## Разбор готов: сразу показываем три урока, ради них блиц и заканчивается разбором.
func _on_postgame_finished() -> void:
	_show_moves()
	if _is_live() and _focus == Focus.NONE and not _controller.session.hero_history.is_empty():
		_on_action(&"lessons")
	_player_bar.show_total(_xp.xp - _xp_before)


func _on_game_over() -> void:
	_record_copied = false
	_hunt_box.hide()
	_board.clear_premoves()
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
	if _is_undo_key(event as InputEventKey):
		_undo()
	elif event.is_action("ui_left"):
		_go_to(_view_ply - 1)
	elif event.is_action("ui_right"):
		_go_to(_view_ply + 1)
	elif event.is_action("ui_cancel"):
		if not _board.clear_premoves():
			_go_live()
	else:
		return
	get_viewport().set_input_as_handled()


## Ctrl+Z и Backspace. Удержание клавиши партию не разматывает: один шаг — одно нажатие.
## В русской раскладке клавиша Z называется иначе, поэтому смотрим и на её место.
static func _is_undo_key(key: InputEventKey) -> bool:
	if key.echo:
		return false
	if key.keycode == KEY_BACKSPACE:
		return true
	return key.is_command_or_control_pressed() and (key.keycode == KEY_Z or key.keycode > 127 and key.physical_keycode == KEY_Z)

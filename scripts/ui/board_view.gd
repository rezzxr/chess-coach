class_name BoardView
extends Control
## Доска: клетки, фигуры, перетаскивание и ход по двум кликам, премувы, анимация хода.
## Стрелки, значки и подсветку рисует дочерний BoardOverlay (Node2D).

signal move_requested(move: int)
## Клик по доске, когда ходить нельзя (просмотр истории, пауза).
signal blocked_click
signal premoves_changed(count: int)
## Очередь сброшена: игроком или потому, что ход стал невозможен.
signal premoves_cancelled

const SLIDE_TIME: float = 0.11
const DRAG_THRESHOLD: float = 6.0
const BADGE_TIME: float = 1.0
const BADGE_FADE: float = 0.18

class Arrow:
	extends RefCounted
	var squares: Vector2i = Vector2i.ZERO
	var color: Color = Color.WHITE
	var width: float = 0.17


## Значок категории на углу клетки.
class Badge:
	extends RefCounted
	var square: int = -1
	var category: RezzxrCoach.Category = RezzxrCoach.Category.GOOD
	var alpha: float = 1.0
	var scale: float = 1.0
	var tween: Tween


## Фигура в пути. ghost — съеденная фигура, которая тает на поле прибытия.
class Slide:
	extends RefCounted
	var from: int = 0
	var piece: int = 0
	var ghost: int = 0
	var progress: float = 0.0
	var tween: Tween


@onready var overlay: BoardOverlay = $Overlay

var pieces: PieceSet = PieceSet.new()
var position_rules: ChessRules = ChessRules.new()
var cell: float = 0.0
var flipped: bool = false
var last_move: int = 0
## Можно ходить прямо сейчас.
var interactive: bool = false:
	set(value):
		interactive = value
		_sync_selection()
## Цвет, для которого принимаются премувы, или -1.
var premove_color: int = -1:
	set(value):
		premove_color = value
		_sync_selection()
## При просмотре истории очередь не показываем: она относится к текущей позиции.
var premoves_visible: bool = true
var auto_queen: bool = true
var premoves: PremoveQueue = PremoveQueue.new()

# Данные для BoardOverlay.
var arrows: Array[Arrow] = []
var user_arrows: Array[Vector2i] = []
## Стрелка, которую ещё тянут правой кнопкой. x = -1 — нет.
var right_preview: Vector2i = Vector2i(-1, -1)
var marks: Dictionary[int, Color] = {}
var layer_attacks: Array[Vector2i] = []
var layer_defences: Array[Vector2i] = []
## Вертикаль -> true, если линия полуоткрытая.
var layer_files: Dictionary[int, bool] = {}
## Значки, которые сами гаснут через секунду, и значок хода из истории, который держится.
var badges: Dictionary[int, Badge] = {}
var pinned_badge: Badge
var promotion_moves: PackedInt32Array = PackedInt32Array()
var promotion_color: int = ChessRules.WHITE
var drag_piece: int = 0
var drag_position: Vector2 = Vector2.ZERO

var _selected: int = -1
var _selected_piece: int = 0
var _legal: PackedInt32Array = PackedInt32Array()
var _premove_targets: PackedInt32Array = PackedInt32Array()
var _pressed_at: Vector2 = Vector2.ZERO
var _drag_from: int = -1
var _was_selected: bool = false
var _right_from: int = -1
var _slides: Dictionary[int, Slide] = {}
## Что показано сейчас. position_rules меняется снаружи, поэтому прежняя расстановка хранится отдельно.
var _shown: PackedInt32Array = PackedInt32Array()
## Расстановка с учётом очереди премувов. Пусто — очереди нет.
var _planned: PackedInt32Array = PackedInt32Array()
var _recoil: Vector2 = Vector2.ZERO
var _recoil_tween: Tween
var _pulse: float = 1.0
var _pulse_tween: Tween
var _dropped: bool = false


func _ready() -> void:
	overlay.board = self
	resized.connect(_layout)
	mouse_exited.connect(_refresh)
	_layout()


func _layout() -> void:
	cell = floorf(minf(size.x, size.y) / 8.0)
	var scale_factor: float = get_viewport().get_screen_transform().get_scale().x if is_inside_tree() else 1.0
	pieces.prepare(int(ceilf(cell * maxf(scale_factor, 1.0))))
	_refresh()


func _refresh() -> void:
	queue_redraw()
	overlay.queue_redraw()


# --- Управление снаружи ----------------------------------------------------

## Показывает позицию. animated_move — ход, который к ней привёл: фигура проедет с поля на поле.
## instant — ход уже виден на доске (премув): фигуру не везём, но едущая фигура соперника доезжает.
func show_position(pos: ChessRules, move: int = 0, animated: bool = false, instant: bool = false) -> void:
	position_rules = pos
	var same: bool = move == last_move and pos.board == _shown
	if same:
		_replan()
		_refresh()
		return
	var previous: PackedInt32Array = _shown
	_shown = pos.board.duplicate()
	last_move = move
	promotion_moves = PackedInt32Array()
	_drop_stale_effects(animated and instant)
	if animated and move != 0:
		_animate_move(move, previous, instant or _dropped)
	_dropped = false
	_replan()
	# Начатый премув не бросаем: когда приходит ответ или срабатывает очередь, фигура остаётся
	# выбранной (или в руке), если она по-прежнему на своём поле.
	if _selected >= 0 and (premove_color < 0 and not instant or _visible_board()[_selected] != _selected_piece):
		_clear_selection()
	_update_check_pulse()
	_refresh()


func _drop_stale_effects(keep_slides: bool) -> void:
	for sq: int in _slides.keys():
		if not keep_slides or _shown[sq] != _slides[sq].piece:
			_slides[sq].tween.kill()
			_slides.erase(sq)
	# Значок живёт свою секунду, даже если соперник уже ответил, но не на чужой фигуре.
	for sq: int in badges.keys():
		if ChessRules.move_to(last_move) == sq or _shown[sq] == 0:
			_drop_badge(sq)


func _animate_move(move: int, previous: PackedInt32Array, instant: bool) -> void:
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var taken: int = previous[to] if previous.size() == 64 else 0
	if ChessRules.move_flag(move) == ChessRules.FLAG_CASTLE:
		if not instant:
			_start_slide(to, from, 0)
		_start_slide(to - 1 if to > from else to + 1, to + 1 if to > from else to - 2, 0)
	elif not instant:
		_start_slide(to, from, taken)
	var takes: bool = taken != 0 or ChessRules.move_flag(move) == ChessRules.FLAG_EN_PASSANT
	var checks: bool = position_rules.in_check(position_rules.turn)
	if takes or checks:
		var along: Vector2 = (square_center(to) - square_center(from)).normalized()
		_kick(along * cell * (0.055 if checks else 0.035), 0.0 if instant else SLIDE_TIME * 0.8)


func _start_slide(to: int, from: int, ghost: int) -> void:
	var slide: Slide = Slide.new()
	slide.from = from
	slide.piece = _shown[to]
	slide.ghost = ghost
	slide.tween = create_tween()
	slide.tween.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	slide.tween.tween_method(_move_slide.bind(slide), 0.0, 1.0, SLIDE_TIME)
	slide.tween.tween_callback(_end_slide.bind(to, slide))
	_slides[to] = slide


func _move_slide(value: float, slide: Slide) -> void:
	slide.progress = value
	queue_redraw()


func _end_slide(to: int, slide: Slide) -> void:
	if _slides.get(to) == slide:
		_slides.erase(to)
	queue_redraw()


## Лёгкая отдача доски: толчок по ходу фигуры и возврат.
func _kick(offset: Vector2, delay: float) -> void:
	if _recoil_tween != null:
		_recoil_tween.kill()
	_set_recoil(Vector2.ZERO)
	_recoil_tween = create_tween()
	if delay > 0.0:
		_recoil_tween.tween_interval(delay)
	_recoil_tween.tween_method(_set_recoil, Vector2.ZERO, offset, 0.03)
	_recoil_tween.tween_method(_set_recoil, offset, Vector2.ZERO, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _set_recoil(value: Vector2) -> void:
	_recoil = value
	overlay.position = value
	queue_redraw()


func _update_check_pulse() -> void:
	if _pulse_tween != null:
		_pulse_tween.kill()
		_pulse_tween = null
	_pulse = 1.0
	# На мате рамка горит ровно: партия окончена, торопить уже некого.
	if not position_rules.in_check(position_rules.turn) or not position_rules.has_legal_move():
		return
	_pulse_tween = create_tween().set_loops()
	_pulse_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_pulse_tween.tween_method(_set_pulse, 1.0, 0.25, 0.42)
	_pulse_tween.tween_method(_set_pulse, 0.25, 1.0, 0.42)


func _set_pulse(value: float) -> void:
	_pulse = value
	queue_redraw()


func clear_annotations() -> void:
	arrows.clear()
	marks.clear()
	pinned_badge = null
	_refresh()


func clear_user_marks() -> void:
	user_arrows.clear()
	overlay.queue_redraw()


func add_arrows(list: Array[Vector2i], color: Color, width: float = 0.17) -> void:
	for pair: Vector2i in list:
		var arrow: Arrow = Arrow.new()
		arrow.squares = pair
		arrow.color = color
		arrow.width = width
		arrows.append(arrow)
	_refresh()


func add_marks(squares: PackedInt32Array, color: Color) -> void:
	for sq: int in squares:
		if sq >= 0 and sq < 64:
			marks[sq] = color
	_refresh()


## Значок хода из истории: держится, пока открыта эта позиция.
func pin_badge(sq: int, category: RezzxrCoach.Category) -> void:
	pinned_badge = _new_badge(sq, category)
	overlay.queue_redraw()


## Значок только что сделанного хода: появился, секунду повисел, погас.
func flash_badge(sq: int, category: RezzxrCoach.Category) -> void:
	_drop_badge(sq)
	var badge: Badge = _new_badge(sq, category)
	badge.scale = 0.6
	badge.tween = create_tween()
	badge.tween.tween_method(_scale_badge.bind(badge), 0.6, 1.0, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	badge.tween.tween_interval(BADGE_TIME - 0.12 - BADGE_FADE)
	badge.tween.tween_method(_fade_badge.bind(badge), 1.0, 0.0, BADGE_FADE)
	badge.tween.tween_callback(_drop_badge.bind(sq))
	badges[sq] = badge
	overlay.queue_redraw()


func _new_badge(sq: int, category: RezzxrCoach.Category) -> Badge:
	var badge: Badge = Badge.new()
	badge.square = sq
	badge.category = category
	return badge


func _scale_badge(value: float, badge: Badge) -> void:
	badge.scale = value
	overlay.queue_redraw()


func _fade_badge(value: float, badge: Badge) -> void:
	badge.alpha = value
	overlay.queue_redraw()


func _drop_badge(sq: int) -> void:
	if badges.has(sq):
		badges[sq].tween.kill()
		badges.erase(sq)
		overlay.queue_redraw()


func set_layers(attacks: Array[Vector2i], defences: Array[Vector2i], files: Dictionary[int, bool]) -> void:
	layer_attacks = attacks
	layer_defences = defences
	layer_files = files
	_refresh()


func set_flipped(value: bool) -> void:
	flipped = value
	_refresh()


# --- Премувы ---------------------------------------------------------------

## Достаёт первый премув для пришедшей позиции. 0 — очереди нет или ход стал невозможен (тогда она сброшена вся).
func take_premove() -> int:
	if premoves.is_empty():
		return 0
	var move: int = premoves.take_next(position_rules)
	_after_premove_change()
	if move == 0:
		# Выбранная фигура могла стоять на этом поле только в планах.
		if _selected >= 0 and _visible_board()[_selected] != _selected_piece:
			_clear_selection()
		premoves_cancelled.emit()
	return move


## Сброс всей очереди. true — было что сбрасывать.
func clear_premoves() -> bool:
	if premoves.is_empty():
		return false
	premoves.clear()
	_clear_selection()
	_after_premove_change()
	premoves_cancelled.emit()
	return true


func _after_premove_change() -> void:
	_replan()
	premoves_changed.emit(premoves.items.size())
	_refresh()


func _replan() -> void:
	_planned = PackedInt32Array()
	if not premoves.is_empty() and premoves_visible:
		var color: int = premove_color if premove_color >= 0 else _queue_color()
		_planned = premoves.planned_board(position_rules, color)


## Цвет очереди, когда приём премувов уже закрыт (пауза, свой ход).
func _queue_color() -> int:
	var piece: int = position_rules.board[premoves.items[0].x]
	return piece >> 3 if piece != 0 else position_rules.turn


func _visible_board() -> PackedInt32Array:
	return _planned if not _planned.is_empty() else position_rules.board


# --- Геометрия -------------------------------------------------------------

func square_rect(sq: int) -> Rect2:
	var file: int = sq & 7
	var rank: int = sq >> 3
	var column: int = 7 - file if flipped else file
	var row: int = rank if flipped else 7 - rank
	return Rect2(Vector2(column, row) * cell, Vector2.ONE * cell)


func square_center(sq: int) -> Vector2:
	return square_rect(sq).get_center()


func square_at(point: Vector2) -> int:
	if point.x < 0.0 or point.y < 0.0 or point.x >= cell * 8.0 or point.y >= cell * 8.0:
		return -1
	var column: int = int(point.x / cell)
	var row: int = int(point.y / cell)
	return (row if flipped else 7 - row) * 8 + (7 - column if flipped else column)


## Столбик выбора фигуры начинается с поля превращения и идёт внутрь доски.
func promotion_rect(index: int) -> Rect2:
	var target: Rect2 = square_rect(ChessRules.move_to(promotion_moves[0]))
	var down: bool = target.position.y < cell * 4.0
	target.position.y += cell * float(index) * (1.0 if down else -1.0)
	return target


# --- Ввод ------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event
		if button.button_index == MOUSE_BUTTON_LEFT:
			if button.pressed:
				_press(button.position)
			else:
				_release(button.position)
			accept_event()
		elif button.button_index == MOUSE_BUTTON_RIGHT:
			_right_button(button)
			accept_event()
	elif event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		_motion(motion.position)


## Чьи фигуры сейчас можно брать, или -1.
func _movable_color() -> int:
	return position_rules.turn if interactive else premove_color


func _press(point: Vector2) -> void:
	user_arrows.clear()
	if not promotion_moves.is_empty():
		_pick_promotion(point)
		return
	var sq: int = square_at(point)
	if sq < 0:
		return
	if _movable_color() < 0:
		_clear_selection()
		blocked_click.emit()
		_refresh()
		return
	if _selected >= 0 and _try_target(_selected, sq):
		return
	var piece: int = _visible_board()[sq]
	if piece == 0 or (piece >> 3) != _movable_color():
		_clear_selection()
		_refresh()
		return
	_was_selected = _selected == sq
	_selected = sq
	_selected_piece = piece
	_sync_selection()
	_drag_from = sq
	_pressed_at = point
	_refresh()


## Пересчитывает цели выбранной фигуры: обычные ходы или премувы.
func _sync_selection() -> void:
	if _selected < 0:
		return
	_legal = PackedInt32Array()
	_premove_targets = PackedInt32Array()
	# Между своим ходом и приёмом премувов есть миг, когда ходить нельзя: выбор его переживает.
	if _movable_color() < 0:
		_refresh()
		return
	var piece: int = _visible_board()[_selected]
	if piece == 0 or (piece >> 3) != _movable_color():
		_clear_selection()
	elif interactive:
		_legal = position_rules.legal_moves_from(_selected)
	elif not premoves.is_full():
		_premove_targets = PremoveQueue.targets(position_rules, _visible_board(), _selected, premove_color)
	_refresh()


func _motion(point: Vector2) -> void:
	var over: int = square_at(point)
	if _drag_from >= 0:
		if drag_piece == 0 and point.distance_to(_pressed_at) > DRAG_THRESHOLD:
			drag_piece = _visible_board()[_drag_from]
		if drag_piece != 0:
			drag_position = point
			_refresh()
	elif _right_from >= 0:
		right_preview = Vector2i(_right_from, over) if over >= 0 else Vector2i(-1, -1)
		overlay.queue_redraw()
	elif not promotion_moves.is_empty():
		overlay.queue_redraw()
	var grabbable: bool = over >= 0 and _movable_color() >= 0 and _visible_board()[over] != 0 \
			and (_visible_board()[over] >> 3) == _movable_color()
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if grabbable else Control.CURSOR_ARROW


func _release(point: Vector2) -> void:
	if _drag_from < 0:
		return
	var from: int = _drag_from
	var dragged: bool = drag_piece != 0
	_drag_from = -1
	drag_piece = 0
	if dragged:
		var target: int = square_at(point)
		if target >= 0 and target != from and _try_target(from, target, true):
			return
	elif _was_selected:
		_clear_selection()
	_refresh()


func _try_target(from: int, to: int, dropped: bool = false) -> bool:
	return _try_move(from, to, dropped) if interactive else _try_premove(from, to)


func _try_move(from: int, to: int, dropped: bool) -> bool:
	var options: PackedInt32Array = PackedInt32Array()
	for move: int in _legal:
		if ChessRules.move_from(move) == from and ChessRules.move_to(move) == to:
			options.append(move)
	if options.is_empty():
		return false
	if options.size() > 1:
		promotion_moves = options
		promotion_color = position_rules.turn
		_clear_selection()
		_refresh()
		return true
	_clear_selection()
	_commit_move(options[0], dropped)
	return true


func _try_premove(from: int, to: int) -> bool:
	if not _premove_targets.has(to):
		return false
	_clear_selection()
	if not PremoveQueue.promotes(_visible_board(), from, to):
		_add_premove(from, to, ChessRules.NONE)
	elif auto_queen:
		_add_premove(from, to, ChessRules.QUEEN)
	else:
		promotion_color = premove_color
		for kind: int in [ChessRules.QUEEN, ChessRules.ROOK, ChessRules.BISHOP, ChessRules.KNIGHT] as Array[int]:
			promotion_moves.append(ChessRules.encode_move(from, to, kind))
		_refresh()
	return true


func _add_premove(from: int, to: int, promo: int) -> void:
	if premoves.add(from, to, promo):
		_after_premove_change()


func _pick_promotion(point: Vector2) -> void:
	for i: int in promotion_moves.size():
		if promotion_rect(i).has_point(point):
			var move: int = promotion_moves[i]
			promotion_moves = PackedInt32Array()
			if interactive:
				_commit_move(move, true)
			else:
				_add_premove(ChessRules.move_from(move), ChessRules.move_to(move), ChessRules.move_promo(move))
			return
	promotion_moves = PackedInt32Array()
	_refresh()


func _commit_move(move: int, dropped: bool) -> void:
	# Перетащенная фигура уже стоит на месте, повторно везти её через доску не нужно.
	_dropped = dropped
	move_requested.emit(move)
	_dropped = false
	_refresh()


func _clear_selection() -> void:
	_selected = -1
	_drag_from = -1
	drag_piece = 0
	_legal = PackedInt32Array()
	_premove_targets = PackedInt32Array()


## Правая кнопка: сначала отменяет начатое (премувы, фигуру в руке), а если отменять нечего —
## ставит метку на поле или стрелку между полями.
func _right_button(button: InputEventMouseButton) -> void:
	if button.pressed:
		_right_from = -1
		if not promotion_moves.is_empty():
			promotion_moves = PackedInt32Array()
			_refresh()
		elif clear_premoves():
			return
		elif drag_piece != 0:
			_clear_selection()
			_refresh()
		else:
			_right_from = square_at(button.position)
		return
	var to: int = square_at(button.position)
	if _right_from >= 0 and to >= 0:
		var pair: Vector2i = Vector2i(_right_from, to)
		if user_arrows.has(pair):
			user_arrows.erase(pair)
		else:
			user_arrows.append(pair)
	_right_from = -1
	right_preview = Vector2i(-1, -1)
	overlay.queue_redraw()


# --- Рисование -------------------------------------------------------------

func _draw() -> void:
	if cell <= 0.0:
		return
	draw_set_transform(_recoil)
	var font: Font = get_theme_font("bold", "Board")
	var font_size: int = maxi(int(cell * 0.15), 9)
	var queued: PackedInt32Array = premoves.squares() if premoves_visible else PackedInt32Array()
	for sq: int in 64:
		var rect: Rect2 = square_rect(sq)
		var light: bool = ChessRules.is_light_square(sq)
		draw_rect(rect, Palette.board_light if light else Palette.board_dark)
		if last_move != 0 and (sq == ChessRules.move_from(last_move) or sq == ChessRules.move_to(last_move)):
			draw_rect(rect, Palette.LAST_MOVE)
		if queued.has(sq):
			draw_rect(rect, Palette.PREMOVE)
		if sq == _selected and _movable_color() >= 0:
			draw_rect(rect, Palette.SELECTED)
		var ink: Color = Color(Palette.board_dark.darkened(0.25) if light else Palette.board_light, 0.85)
		var pad: float = cell * 0.05
		if rect.position.x == 0.0:
			draw_string(font, rect.position + Vector2(pad, pad + font.get_ascent(font_size) * 0.86), str((sq >> 3) + 1),
					HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
		if rect.position.y >= cell * 7.0 - 0.5:
			draw_string(font, rect.end - Vector2(cell * 0.17, pad), "abcdefgh"[sq & 7], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
	_draw_check()
	_draw_pieces()
	_draw_targets()


## Красная рамка вокруг короля под шахом: толщина и яркость пульсируют.
func _draw_check() -> void:
	if not position_rules.in_check(position_rules.turn):
		return
	var rect: Rect2 = square_rect(position_rules.king_sq[position_rules.turn])
	draw_rect(rect, Color(Palette.CHECK, 0.16 + 0.3 * _pulse))
	var width: float = cell * (0.05 + 0.04 * _pulse)
	draw_rect(rect.grow(-width / 2.0), Color(Palette.CHECK, 0.45 + 0.55 * _pulse), false, width)


func _draw_pieces() -> void:
	var board: PackedInt32Array = _visible_board()
	var moving: PackedInt32Array = PackedInt32Array()
	for sq: int in 64:
		if _slides.has(sq) and board[sq] == _slides[sq].piece and not (drag_piece != 0 and sq == _drag_from):
			moving.append(sq)
			var ghost: Texture2D = pieces.texture(_slides[sq].ghost)
			if ghost != null:
				draw_texture_rect(ghost, square_rect(sq), false, Color(1, 1, 1, 1.0 - _slides[sq].progress))
		elif board[sq] != 0 and not (drag_piece != 0 and sq == _drag_from):
			var texture: Texture2D = pieces.texture(board[sq])
			if texture != null:
				draw_texture_rect(texture, square_rect(sq), false)
	for sq: int in moving:
		var texture: Texture2D = pieces.texture(board[sq])
		if texture != null:
			var rect: Rect2 = square_rect(sq)
			rect.position = square_rect(_slides[sq].from).position.lerp(rect.position, _slides[sq].progress)
			draw_texture_rect(texture, rect, false)


func _draw_targets() -> void:
	for move: int in _legal:
		var to: int = ChessRules.move_to(move)
		_draw_target(to, position_rules.board[to] != 0 or ChessRules.move_flag(move) == ChessRules.FLAG_EN_PASSANT, Palette.LEGAL)
	for to: int in _premove_targets:
		_draw_target(to, _visible_board()[to] != 0, Color(Palette.PREMOVE, 0.55))


func _draw_target(to: int, occupied: bool, color: Color) -> void:
	if occupied:
		draw_arc(square_center(to), cell * 0.44, 0.0, TAU, 48, color, cell * 0.07, true)
	else:
		draw_circle(square_center(to), cell * 0.14, color, true, -1.0, true)

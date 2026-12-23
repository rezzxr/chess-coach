class_name BoardView
extends Control
## Доска: клетки, фигуры, перетаскивание и ход по двум кликам, анимация хода.
## Стрелки и подсветку рисует дочерний BoardOverlay (Node2D).

signal move_requested(move: int)
## Клик по доске, когда ходить нельзя (просмотр истории, чужой ход).
signal blocked_click

const SLIDE_TIME: float = 0.17
const DRAG_THRESHOLD: float = 6.0

class Arrow:
	extends RefCounted
	var squares: Vector2i = Vector2i.ZERO
	var color: Color = Color.WHITE
	var width: float = 0.17


@onready var overlay: BoardOverlay = $Overlay

var pieces: PieceSet = PieceSet.new()
var position_rules: ChessRules = ChessRules.new()
var cell: float = 0.0
var flipped: bool = false
var interactive: bool = false
var last_move: int = 0

# Данные для BoardOverlay.
var arrows: Array[Arrow] = []
var user_arrows: Array[Vector2i] = []
var marks: Dictionary[int, Color] = {}
var layer_attacks: Array[Vector2i] = []
var layer_defences: Array[Vector2i] = []
## Вертикаль -> true, если линия полуоткрытая.
var layer_files: Dictionary[int, bool] = {}
var badge_square: int = -1
var badge_text: String = ""
var badge_color: Color = Color.WHITE
var promotion_moves: PackedInt32Array = PackedInt32Array()
var drag_piece: int = 0
var drag_position: Vector2 = Vector2.ZERO

var _selected: int = -1
var _legal: PackedInt32Array = PackedInt32Array()
var _pressed_at: Vector2 = Vector2.ZERO
var _drag_from: int = -1
var _was_selected: bool = false
var _right_from: int = -1
var _slides: Dictionary[int, int] = {}
var _slide_progress: float = 1.0
var _fading_piece: int = 0
var _fading_square: int = -1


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
func show_position(pos: ChessRules, move: int = 0, animated: bool = false) -> void:
	var previous: PackedInt32Array = position_rules.board.duplicate()
	position_rules = pos
	last_move = move
	_clear_selection()
	promotion_moves = PackedInt32Array()
	_slides.clear()
	_fading_piece = 0
	if animated and move != 0:
		var from: int = ChessRules.move_from(move)
		var to: int = ChessRules.move_to(move)
		_slides[to] = from
		if ChessRules.move_flag(move) == ChessRules.FLAG_CASTLE:
			_slides[to - 1 if to > from else to + 1] = to + 1 if to > from else to - 2
		_fading_piece = previous[to] if previous[from] != 0 else 0
		_fading_square = to
		_slide_progress = 0.0
	else:
		_slide_progress = 1.0
	set_process(_slide_progress < 1.0)
	_refresh()


func clear_annotations() -> void:
	arrows.clear()
	user_arrows.clear()
	marks.clear()
	badge_square = -1
	_refresh()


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


func set_badge(sq: int, text: String, color: Color) -> void:
	badge_square = sq
	badge_text = text
	badge_color = color
	_refresh()


func set_layers(attacks: Array[Vector2i], defences: Array[Vector2i], files: Dictionary[int, bool]) -> void:
	layer_attacks = attacks
	layer_defences = defences
	layer_files = files
	_refresh()


func set_flipped(value: bool) -> void:
	flipped = value
	_refresh()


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


func _press(point: Vector2) -> void:
	user_arrows.clear()
	if not promotion_moves.is_empty():
		_pick_promotion(point)
		return
	var sq: int = square_at(point)
	if sq < 0:
		return
	if not interactive:
		blocked_click.emit()
		_refresh()
		return
	if _selected >= 0 and _try_move(_selected, sq):
		return
	var piece: int = position_rules.board[sq]
	if piece == 0 or (piece >> 3) != position_rules.turn:
		_clear_selection()
		_refresh()
		return
	_was_selected = _selected == sq
	_selected = sq
	_legal = position_rules.legal_moves_from(sq)
	_drag_from = sq
	_pressed_at = point
	_refresh()


func _motion(point: Vector2) -> void:
	if _drag_from >= 0:
		if drag_piece == 0 and point.distance_to(_pressed_at) > DRAG_THRESHOLD:
			drag_piece = position_rules.board[_drag_from]
		if drag_piece != 0:
			drag_position = point
			_refresh()
	elif not promotion_moves.is_empty():
		overlay.queue_redraw()
	var over: int = square_at(point)
	var grabbable: bool = interactive and over >= 0 and position_rules.board[over] != 0 \
			and (position_rules.board[over] >> 3) == position_rules.turn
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
		if target >= 0 and target != from and _try_move(from, target, true):
			return
	elif _was_selected:
		_clear_selection()
	_refresh()


func _try_move(from: int, to: int, dropped: bool = false) -> bool:
	var options: PackedInt32Array = PackedInt32Array()
	for move: int in _legal:
		if ChessRules.move_from(move) == from and ChessRules.move_to(move) == to:
			options.append(move)
	if options.is_empty():
		return false
	if options.size() > 1:
		promotion_moves = options
		_clear_selection()
		_refresh()
		return true
	_clear_selection()
	_commit_move(options[0], dropped)
	return true


func _pick_promotion(point: Vector2) -> void:
	for i: int in promotion_moves.size():
		if promotion_rect(i).has_point(point):
			var move: int = promotion_moves[i]
			promotion_moves = PackedInt32Array()
			_commit_move(move, true)
			return
	promotion_moves = PackedInt32Array()
	_refresh()


func _commit_move(move: int, dropped: bool) -> void:
	# Перетащенная фигура уже стоит на месте, повторно везти её через доску не нужно.
	move_requested.emit(move)
	if dropped:
		_slide_progress = 1.0
		_fading_piece = 0
		set_process(false)
	_refresh()


func _clear_selection() -> void:
	_selected = -1
	_drag_from = -1
	drag_piece = 0
	_legal = PackedInt32Array()


## Правая кнопка: своя пометка на поле или стрелка между полями.
func _right_button(button: InputEventMouseButton) -> void:
	if button.pressed:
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
	overlay.queue_redraw()


# --- Рисование -------------------------------------------------------------

func _process(delta: float) -> void:
	_slide_progress = minf(_slide_progress + delta / SLIDE_TIME, 1.0)
	if _slide_progress >= 1.0:
		set_process(false)
		_fading_piece = 0
	queue_redraw()


func _draw() -> void:
	if cell <= 0.0:
		return
	var font: Font = get_theme_font("bold", "Board")
	var font_size: int = maxi(int(cell * 0.15), 9)
	for sq: int in 64:
		var rect: Rect2 = square_rect(sq)
		var light: bool = ChessRules.is_light_square(sq)
		draw_rect(rect, Palette.BOARD_LIGHT if light else Palette.BOARD_DARK)
		if last_move != 0 and (sq == ChessRules.move_from(last_move) or sq == ChessRules.move_to(last_move)):
			draw_rect(rect, Palette.LAST_MOVE)
		if sq == _selected:
			draw_rect(rect, Palette.SELECTED)
		var ink: Color = Color(Palette.BOARD_DARK.darkened(0.25) if light else Palette.BOARD_LIGHT, 0.85)
		var pad: float = cell * 0.05
		if rect.position.x == 0.0:
			draw_string(font, rect.position + Vector2(pad, pad + font.get_ascent(font_size) * 0.86), str((sq >> 3) + 1),
					HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
		if rect.position.y >= cell * 7.0 - 0.5:
			draw_string(font, rect.end - Vector2(cell * 0.17, pad), "abcdefgh"[sq & 7], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
	_draw_check()
	_draw_pieces()
	_draw_legal()


func _draw_check() -> void:
	if not position_rules.in_check(position_rules.turn):
		return
	var center: Vector2 = square_center(position_rules.king_sq[position_rules.turn])
	for i: int in 5:
		draw_circle(center, cell * (0.5 - 0.06 * float(i)), Color(Palette.CHECK, 0.2), true, -1.0, true)


func _draw_pieces() -> void:
	if _fading_piece != 0 and _slide_progress < 1.0:
		var ghost: Texture2D = pieces.texture(_fading_piece)
		if ghost != null:
			draw_texture_rect(ghost, square_rect(_fading_square), false, Color(1, 1, 1, 1.0 - _slide_progress))
	var eased: float = 1.0 - pow(1.0 - _slide_progress, 3.0)
	var moving: PackedInt32Array = PackedInt32Array()
	for sq: int in 64:
		if position_rules.board[sq] == 0 or drag_piece != 0 and sq == _drag_from:
			continue
		if _slide_progress < 1.0 and _slides.has(sq):
			moving.append(sq)
			continue
		var texture: Texture2D = pieces.texture(position_rules.board[sq])
		if texture != null:
			draw_texture_rect(texture, square_rect(sq), false)
	for sq: int in moving:
		var texture: Texture2D = pieces.texture(position_rules.board[sq])
		if texture != null:
			var rect: Rect2 = square_rect(sq)
			rect.position = square_rect(_slides[sq]).position.lerp(rect.position, eased)
			draw_texture_rect(texture, rect, false)


func _draw_legal() -> void:
	for move: int in _legal:
		var to: int = ChessRules.move_to(move)
		if position_rules.board[to] != 0 or ChessRules.move_flag(move) == ChessRules.FLAG_EN_PASSANT:
			draw_arc(square_center(to), cell * 0.44, 0.0, TAU, 48, Palette.LEGAL, cell * 0.07, true)
		else:
			draw_circle(square_center(to), cell * 0.14, Palette.LEGAL, true, -1.0, true)

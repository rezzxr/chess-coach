class_name BoardOverlay
extends Node2D
## Слой над фигурами: стрелки, подсветка угроз, защит, линий и ключевых полей, значок категории,
## выбор фигуры при превращении и фигура, которую тянут мышью.

var board: BoardView


func _draw() -> void:
	if board == null or board.cell <= 0.0:
		return
	_draw_files()
	_draw_marks()
	for pair: Vector2i in board.layer_defences:
		_draw_arrow(pair, Palette.DEFENCE, 0.055, 0.75)
	for pair: Vector2i in board.layer_attacks:
		_draw_arrow(pair, Palette.THREAT, 0.055, 0.75)
	for arrow: BoardView.Arrow in board.arrows:
		_draw_arrow(arrow.squares, arrow.color, arrow.width, 0.92)
	if board.right_preview.x >= 0 and board.right_preview.x != board.right_preview.y:
		_draw_arrow(board.right_preview, Palette.NOTE, 0.13, 0.55)
	for pair: Vector2i in board.user_arrows:
		if pair.x == pair.y:
			_draw_ring(pair.x, Palette.NOTE)
		else:
			_draw_arrow(pair, Palette.NOTE, 0.13, 0.85)
	if board.pinned_badge != null:
		_draw_badge(board.pinned_badge)
	for sq: int in board.badges:
		_draw_badge(board.badges[sq])
	_draw_promotion()
	if board.drag_piece != 0:
		var texture: Texture2D = board.pieces.texture(board.drag_piece)
		if texture != null:
			var size: Vector2 = Vector2.ONE * board.cell * 1.08
			draw_texture_rect(texture, Rect2(board.drag_position - size / 2.0, size), false)


func _draw_files() -> void:
	for file: int in board.layer_files:
		var half: bool = board.layer_files[file]
		var color: Color = Color(Palette.NOTE, 0.10 if half else 0.24)
		for rank: int in 8:
			draw_rect(board.square_rect(rank * 8 + file), color)


func _draw_marks() -> void:
	for sq: int in board.marks:
		_draw_ring(sq, board.marks[sq])


func _draw_ring(sq: int, color: Color) -> void:
	var width: float = maxf(board.cell * 0.055, 2.0)
	draw_arc(board.square_center(sq), board.cell * 0.46 - width / 2.0, 0.0, TAU, 48, Color(color, 0.95), width, true)


func _draw_arrow(pair: Vector2i, color: Color, width: float, alpha: float) -> void:
	var from: Vector2 = board.square_center(pair.x)
	var to: Vector2 = board.square_center(pair.y)
	var along: Vector2 = (to - from).normalized()
	var side: Vector2 = along.orthogonal()
	var half: float = board.cell * width * 0.5
	var head: float = board.cell * maxf(width * 1.9, 0.17)
	var start: Vector2 = from + along * board.cell * 0.30
	var tip: Vector2 = to - along * board.cell * 0.10
	var neck: Vector2 = tip - along * head
	# Один многоугольник: у полупрозрачной стрелки не видно стыка древка и наконечника.
	var shape: PackedVector2Array = PackedVector2Array([
		start + side * half, neck + side * half, neck + side * head * 0.62, tip,
		neck - side * head * 0.62, neck - side * half, start - side * half])
	draw_colored_polygon(shape, Color(color, alpha))
	shape.append(shape[0])
	draw_polyline(shape, Color(0.05, 0.07, 0.06, 0.35), 1.0, true)


func _draw_badge(badge: BoardView.Badge) -> void:
	var rect: Rect2 = board.square_rect(badge.square)
	var radius: float = board.cell * 0.18 * badge.scale
	var center: Vector2 = rect.position + Vector2(rect.size.x - radius * 0.7, radius * 0.7)
	center = center.clamp(Vector2(radius, radius), board.size - Vector2(radius, radius))
	var ink: Color = Color("141917", badge.alpha)
	draw_circle(center, radius, Color(Palette.category(badge.category), badge.alpha), true, -1.0, true)
	draw_arc(center, radius, 0.0, TAU, 40, Color(0.08, 0.1, 0.09, 0.9 * badge.alpha), 1.5, true)
	match badge.category:
		RezzxrCoach.Category.BOOK:
			_draw_book(center, radius, ink)
		RezzxrCoach.Category.GOOD:
			draw_polyline(PackedVector2Array([center + Vector2(-0.42, 0.02) * radius, center + Vector2(-0.1, 0.34) * radius,
					center + Vector2(0.44, -0.32) * radius]), ink, radius * 0.2, true)
		_:
			_draw_mark(center, radius, RezzxrCoach.MARKS[badge.category], ink)


func _draw_mark(center: Vector2, radius: float, text: String, ink: Color) -> void:
	var font: Font = board.get_theme_font("bold", "Board")
	var font_size: int = maxi(int(radius * 1.15), 1)
	var text_size: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var baseline: Vector2 = center + Vector2(-text_size.x / 2.0, font.get_ascent(font_size) - text_size.y / 2.0)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)


## Раскрытая книга: две страницы и корешок.
func _draw_book(center: Vector2, radius: float, ink: Color) -> void:
	for side: float in [-1.0, 1.0] as Array[float]:
		var page: PackedVector2Array = PackedVector2Array([
			center + Vector2(0.06 * side, -0.24) * radius, center + Vector2(0.52 * side, -0.4) * radius,
			center + Vector2(0.52 * side, 0.26) * radius, center + Vector2(0.06 * side, 0.42) * radius])
		draw_colored_polygon(page, ink)


func _draw_promotion() -> void:
	if board.promotion_moves.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, board.size), Color(0.06, 0.08, 0.07, 0.55))
	for i: int in board.promotion_moves.size():
		var rect: Rect2 = board.promotion_rect(i)
		var hovered: bool = rect.has_point(board.get_local_mouse_position())
		draw_rect(rect, Palette.board_light.lightened(0.35) if hovered else Palette.board_light)
		draw_rect(rect, Color("1b2220"), false, 1.5)
		var kind: int = ChessRules.move_promo(board.promotion_moves[i])
		var texture: Texture2D = board.pieces.texture(kind + board.promotion_color * ChessRules.BLACK_BIT)
		if texture != null:
			draw_texture_rect(texture, rect, false)

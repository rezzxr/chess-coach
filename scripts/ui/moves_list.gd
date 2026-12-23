class_name MovesList
extends RichTextLabel
## Запись партии словами и полями. Клик по ходу показывает позицию после него.

signal ply_selected(count: int)


func _ready() -> void:
	bbcode_enabled = true
	meta_clicked.connect(_on_meta_clicked)


## hidden_ply — ход, о разборе которого пока молчим (охота на зевок), или -1.
func show_game(game: GameSession, view_ply: int, hidden_ply: int = -1) -> void:
	clear()
	if game.moves.is_empty():
		push_color(Palette.FAINT)
		add_text("Здесь появится запись партии.")
		pop()
		return
	push_table(3)
	set_table_column_expand(0, false)
	set_table_column_expand(1, true)
	set_table_column_expand(2, true)
	var pos: ChessRules = ChessRules.new(game.base_fen)
	var rows: int = 0
	var current_row: int = 0
	for i: int in game.moves.size():
		if pos.turn == ChessRules.WHITE or i == 0:
			_number_cell(pos.fullmove)
			rows += 1
			if pos.turn == ChessRules.BLACK:
				_empty_cell()
		_move_cell(game, pos, i, view_ply == i + 1, i != hidden_ply)
		if view_ply == i + 1:
			current_row = rows - 1
		pos.make_move(game.moves[i])
	if pos.turn == ChessRules.BLACK:
		_empty_cell()
	pop()
	_scroll_to_row.call_deferred(current_row, rows)


## Таблица для RichTextLabel — одна строка, поэтому прокручиваем сами, по высоте рядов.
func _scroll_to_row(row: int, rows: int) -> void:
	var height: float = float(get_content_height()) / float(maxi(rows, 1))
	var top: float = height * float(row)
	var bar: VScrollBar = get_v_scroll_bar()
	if row == rows - 1:
		bar.value = bar.max_value
	elif top < bar.value:
		bar.value = top
	elif top + height > bar.value + size.y:
		bar.value = top + height - size.y


func _number_cell(number: int) -> void:
	push_cell()
	set_cell_padding(Rect2(2, 2, 10, 2))
	push_color(Palette.FAINT)
	add_text("%d" % number)
	pop()
	pop()


func _empty_cell() -> void:
	push_cell()
	pop()


func _move_cell(game: GameSession, pos: ChessRules, at: int, current: bool, reviewed: bool) -> void:
	push_cell()
	set_cell_padding(Rect2(6, 2, 6, 2))
	if current:
		set_cell_row_background_color(Color("33413c"), Color("33413c"))
	push_meta(at + 1, RichTextLabel.META_UNDERLINE_ON_HOVER)
	push_color(Palette.TEXT if current else Palette.TEXT.darkened(0.12))
	add_text(RuText.move_label(pos, game.moves[at]))
	pop()
	if reviewed and game.reviews.has(at):
		var review: MoveReview = game.reviews[at]
		var mark: String = RezzxrCoach.MARKS[review.category]
		if mark != "":
			push_color(Palette.category(review.category))
			push_bold()
			add_text(" " + mark)
			pop()
			pop()
	pop()
	pop()


func _on_meta_clicked(meta: Variant) -> void:
	ply_selected.emit(int(str(meta)))

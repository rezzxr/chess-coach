class_name MiniBoard
extends Control
## Маленькая неподвижная доска для списка ошибок.

static var _pieces: PieceSet

var _position: ChessRules
var _flipped: bool = false
var _move: int = 0


func setup(fen: String, played_uci: String) -> void:
	_position = ChessRules.new(fen)
	_flipped = _position.turn == ChessRules.BLACK
	_move = _position.move_from_uci(played_uci)
	if _pieces == null:
		_pieces = PieceSet.new()
		_pieces.prepare(32)
	queue_redraw()


func _draw() -> void:
	if _position == null:
		return
	var cell: float = floorf(minf(size.x, size.y) / 8.0)
	for sq: int in 64:
		var column: int = 7 - (sq & 7) if _flipped else sq & 7
		var row: int = sq >> 3 if _flipped else 7 - (sq >> 3)
		var rect: Rect2 = Rect2(Vector2(column, row) * cell, Vector2.ONE * cell)
		draw_rect(rect, Palette.BOARD_LIGHT if ChessRules.is_light_square(sq) else Palette.BOARD_DARK)
		if _move != 0 and (sq == ChessRules.move_from(_move) or sq == ChessRules.move_to(_move)):
			draw_rect(rect, Color(Palette.THREAT, 0.45))
		if _position.board[sq] != 0:
			draw_texture_rect(_pieces.texture(_position.board[sq]), rect, false)

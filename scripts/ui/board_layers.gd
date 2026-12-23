class_name BoardLayers
extends RefCounted
## Считает слои подсветки для позиции: атаки, защиты, висячие фигуры, открытые линии, ключевые поля.

const ATTACKS: StringName = &"attacks"
const DEFENCES: StringName = &"defences"
const HANGING: StringName = &"hanging"
const FILES: StringName = &"files"
const KEY_SQUARES: StringName = &"key_squares"


static func apply(view: BoardView, pos: ChessRules, enabled: Dictionary[StringName, bool], hero: int) -> void:
	var attacks: Array[Vector2i] = []
	var defences: Array[Vector2i] = []
	var files: Dictionary[int, bool] = {}
	for sq: int in 64:
		var piece: int = pos.board[sq]
		if piece == 0:
			continue
		var attackers: PackedInt32Array = pos.attackers_of(sq, 1 - (piece >> 3))
		if attackers.is_empty():
			continue
		if enabled.get(ATTACKS, false):
			for from: int in attackers:
				attacks.append(Vector2i(from, sq))
		# Защитники показаны только там, где фигуру реально атакуют: иначе доска тонет в линиях.
		if enabled.get(DEFENCES, false):
			for from: int in pos.attackers_of(sq, piece >> 3):
				defences.append(Vector2i(from, sq))
	if enabled.get(FILES, false):
		for file: int in 8:
			if PositionFeatures.is_open_file(pos, file):
				files[file] = false
			elif PositionFeatures.is_half_open_file(pos, file, hero):
				files[file] = true
	view.set_layers(attacks, defences, files)
	if enabled.get(HANGING, false):
		for color: int in 2:
			for sq: int in pos.hanging_pieces(color):
				view.add_marks(PackedInt32Array([sq]), Palette.THREAT if color == hero else Palette.IDEA)
	if enabled.get(KEY_SQUARES, false):
		view.add_marks(key_squares(pos), Palette.NOTE)


## В пешечном окончании — ключевые поля проходных, раньше — форпосты обеих сторон.
static func key_squares(pos: ChessRules) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	for color: int in 2:
		if PositionFeatures.phase_of(pos) == PositionFeatures.Phase.ENDGAME:
			for pawn: int in PositionFeatures.passed_pawns(pos, color):
				found.append_array(PositionFeatures.key_squares(pawn, color))
		else:
			for sq: int in range(16, 48):
				if PositionFeatures.is_outpost(pos, sq, color):
					found.append(sq)
	return found

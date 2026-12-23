class_name TacticsDetector
extends RefCounted
## Распознаёт тактические мотивы хода по доске и по линии движка.
## Каждый мотив проверяется геометрией и подсчётом размена, а не догадкой.

class Pin:
	extends RefCounted
	var slider: int = 0
	var pinned: int = 0
	var behind: int = 0
	## Связка к королю: сойти с линии запрещают правила.
	var absolute: bool = false
	## Полная: фигура не может сделать ни одного хода. Неполная — может ходить вдоль линии.
	var full: bool = false

	func same_as(other: Pin) -> bool:
		return pinned == other.pinned and behind == other.behind and slider == other.slider


## Цвет ученика: от него зависит, где писать «твой», а где «мой».
var hero: int = ChessRules.WHITE


## Мотивы хода move. reply_pv — что движок считает дальше, начиная с ответа соперника.
func detect(before: ChessRules, move: int, after: ChessRules, reply_pv: PackedStringArray) -> Array[Insight]:
	var found: Array[Insight] = []
	var us: int = before.turn
	var to: int = ChessRules.move_to(move)
	if after.in_check(after.turn) and not after.has_legal_move():
		found.append(_mate_pattern(after, move, us))
		return found
	_capture_of_loose_piece(before, move, found)
	_fork(before, move, after, found)
	_discovered(before, move, after, found)
	_pins(before, after, found)
	_skewer(before, move, after, found)
	_removed_defender(before, move, after, found)
	_interference(before, move, after, found)
	_trapped_piece(before, after, found)
	_intermediate_move(before, move, after, reply_pv, found)
	if reply_pv.size() >= 2:
		_lure_and_deflect(before, move, after, reply_pv, found)
	if _count_real_threats(after, us) >= 2 and not _has(found, &"fork") and not _has(found, &"double_attack") \
			and _count_real_threats(before, us) < 2 and after.capture_gain(to, 1 - us) == 0:
		var targets: PackedInt32Array = _threat_squares(after, us)
		found.append(Insight.create(&"double_attack", "Двойной удар",
				"сразу две угрозы — под боем %s, а отбить обе одним ходом трудно" % _targets_text(after, targets),
				Insight.TACTICS, true, 7.0, targets))
	return found


static func _has(list: Array[Insight], id: StringName) -> bool:
	for item: Insight in list:
		if item.id == id:
			return true
	return false


func _owned(pos: ChessRules, sq: int, form: RuText.Case = RuText.Case.NOM) -> String:
	return RuText.owned_at(pos, sq, hero, form)


func _targets_text(pos: ChessRules, squares: PackedInt32Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for sq: int in squares.slice(0, 3):
		parts.append(RuText.piece_at(pos, sq))
	return RuText.join(parts)


# --- Мат -------------------------------------------------------------------

func _mate_pattern(after: ChessRules, move: int, us: int) -> Insight:
	var king: int = after.king_sq[1 - us]
	var to: int = ChessRules.move_to(move)
	var kind: int = after.board[to] & 7
	var squares: PackedInt32Array = PackedInt32Array([to, king])
	var boxed: bool = true
	for sq: int in ChessRules.king_targets[king]:
		if after.board[sq] == 0 or (after.board[sq] >> 3) == us:
			boxed = false
	if kind == ChessRules.KNIGHT and boxed:
		return Insight.create(&"smothered_mate", "Спёртый мат",
				"королю некуда идти: все поля вокруг заняты его же фигурами, а конь бьёт через них",
				Insight.TACTICS, true, 12.0, squares)
	if (kind == ChessRules.ROOK or kind == ChessRules.QUEEN) and PositionFeatures.rel_rank(king, 1 - us) == 0 \
			and (to >> 3) == (king >> 3):
		return Insight.create(&"back_rank", "Мат на последней горизонтали",
				"король заперт своими же пешками и не может уйти с последней горизонтали",
				Insight.TACTICS, true, 12.0, squares)
	return Insight.create(&"mate", "Мат", "у короля не осталось ни одного поля", Insight.TACTICS, true, 12.0, squares)


# --- Прямые удары ----------------------------------------------------------

func _capture_of_loose_piece(before: ChessRules, move: int, found: Array[Insight]) -> void:
	var to: int = ChessRules.move_to(move)
	if before.board[to] == 0:
		return
	var last: int = before.last_move()
	# Соперник только что взял на этом поле: это конец размена, а не чужая оплошность.
	if last != 0 and before.last_move_was_capture() and ChessRules.move_to(last) == to:
		var given: int = before.last_captured() & 7
		var taken: int = before.board[to] & 7
		# Соперник отдал больше, чем взял, и вернуть это на том же поле не сможет.
		var profit: int = before.see(move) - ChessRules.PIECE_VALUES[given]
		if profit >= 150:
			found.append(Insight.create(&"recapture", "Взятие в ответ",
					"я взял %s, а отдал %s: ты выиграл материал" % [RuText.piece(given, RuText.Case.ACC), RuText.piece(taken, RuText.Case.ACC)] \
					if before.turn == hero else "я отыграл больше, чем отдал: %s за %s" % [RuText.piece(taken, RuText.Case.ACC), RuText.piece(given, RuText.Case.ACC)],
					Insight.TACTICS, true, 5.0 if before.turn == hero else 2.5, PackedInt32Array([to])))
		elif profit <= -150:
			found.append(Insight.create(&"recapture", "Взятие в ответ",
					("вернул только часть: я взял %s, а ты в ответ %s" if before.turn == hero else "я вернул только часть: ты взял %s, а я в ответ %s") \
					% [RuText.piece(given, RuText.Case.ACC), RuText.piece(taken, RuText.Case.ACC)],
					Insight.TACTICS, true, 2.5, PackedInt32Array([to])))
		else:
			found.append(Insight.create(&"recapture", "Взятие в ответ", "размен завершён, фигура отыграна",
					Insight.TACTICS, true, 2.5, PackedInt32Array([to])))
		return
	var gain: int = before.see(move)
	if gain >= 200:
		found.append(Insight.create(&"hanging", "Незащищённая фигура",
				"%s стоял%s без достаточной защиты, и этот размен выигрывает материал" % [
					_owned(before, to), "а" if RuText.feminine(before.board[to] & 7) else ""],
				Insight.TACTICS, true, 6.0, PackedInt32Array([to])))


## Цели, которые фигура с поля from действительно может выгодно побить (король — всегда цель).
func _real_targets(pos: ChessRules, from: int) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	var us: int = pos.board[from] >> 3
	for sq: int in pos.attacks_from(from):
		var piece: int = pos.board[sq]
		if piece == 0 or (piece >> 3) == us:
			continue
		if (piece & 7) == ChessRules.KING:
			found.append(sq)
		elif pos.see(ChessRules.encode_move(from, sq)) > 0 and pos._piece_may_reach(from, sq, us):
			found.append(sq)
	return found


func _fork(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var us: int = before.turn
	if after.capture_gain(to, 1 - us) > 0:
		return
	var targets: PackedInt32Array = _real_targets(after, to)
	if targets.size() < 2 or _real_targets(before, from).size() >= 2:
		return
	var valuable: int = 0
	for sq: int in targets:
		if (after.board[sq] & 7) != ChessRules.PAWN:
			valuable += 1
	if valuable == 0:
		return
	var arrows: Array[Vector2i] = []
	for sq: int in targets:
		arrows.append(Vector2i(to, sq))
	var kind: int = after.board[to] & 7
	var names: PackedStringArray = PackedStringArray()
	for sq: int in targets.slice(0, 3):
		names.append(RuText.piece_at(after, sq, RuText.Case.ACC))
	var is_fork: bool = kind == ChessRules.KNIGHT or kind == ChessRules.PAWN or kind == ChessRules.KING
	var weight: float = 9.0 if valuable >= 2 else 6.5
	found.append(Insight.create(&"fork" if is_fork else &"double_attack", "Вилка" if is_fork else "Двойной удар",
			"%s с поля %s одновременно нападает на %s" % [RuText.piece(kind), ChessRules.square_name(to), RuText.join(names)],
			Insight.TACTICS, true, weight, targets, arrows))


func _threat_squares(pos: ChessRules, us: int) -> PackedInt32Array:
	var found: PackedInt32Array = PackedInt32Array()
	var loose: Dictionary[int, int] = pos.hanging_pieces(1 - us)
	for sq: int in loose:
		if loose[sq] >= 200:
			found.append(sq)
	return found


func _count_real_threats(pos: ChessRules, us: int) -> int:
	return _threat_squares(pos, us).size()


func _discovered(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var from: int = ChessRules.move_from(move)
	var to: int = ChessRules.move_to(move)
	var us: int = before.turn
	if ChessRules.move_flag(move) == ChessRules.FLAG_CASTLE:
		return
	for slider: int in after.attackers_of(from, us):
		var kind: int = after.board[slider] & 7
		if slider == to or kind < ChessRules.BISHOP or kind > ChessRules.QUEEN:
			continue
		var direction: int = _direction(slider, from)
		if direction < 0:
			continue
		for sq: int in ChessRules.rays[from * 8 + direction]:
			var piece: int = after.board[sq]
			if piece == 0:
				continue
			if (piece >> 3) == us:
				break
			var arrow: Array[Vector2i] = [Vector2i(slider, sq)]
			if (piece & 7) == ChessRules.KING:
				var double: bool = after.attacks_from(to).has(sq)
				found.append(Insight.create(&"discovered_check", "Двойной шах" if double else "Вскрытый шах",
						"фигура ушла с дороги — шах даёт %s%s" % [RuText.piece_at(after, slider),
							", и ходившая фигура тоже бьёт короля" if double else ""],
						Insight.TACTICS, true, 8.5, PackedInt32Array([slider, sq]), arrow))
			elif after.see(ChessRules.encode_move(slider, sq)) >= 200:
				found.append(Insight.create(&"discovered_attack", "Вскрытое нападение",
						"фигура ушла с дороги, и теперь %s бьёт на %s" % [RuText.piece_at(after, slider),
							RuText.piece_at(after, sq, RuText.Case.ACC)],
						Insight.TACTICS, true, 7.0, PackedInt32Array([slider, sq]), arrow))
			break


## Номер направления луча от a к b или -1, если они не на одной линии.
static func _direction(a: int, b: int) -> int:
	for d: int in 8:
		if ChessRules.rays[a * 8 + d].has(b):
			return d
	return -1


# --- Связка и сквозной удар ------------------------------------------------

func find_pins(pos: ChessRules, us: int) -> Array[Pin]:
	var pins: Array[Pin] = []
	for slider: int in 64:
		var piece: int = pos.board[slider]
		var kind: int = piece & 7
		if piece == 0 or (piece >> 3) != us or kind < ChessRules.BISHOP or kind > ChessRules.QUEEN:
			continue
		for d: int in range(4 if kind == ChessRules.BISHOP else 0, 4 if kind == ChessRules.ROOK else 8):
			var first: int = -1
			for sq: int in ChessRules.rays[slider * 8 + d]:
				var target: int = pos.board[sq]
				if target == 0:
					continue
				if (target >> 3) == us:
					break
				if first < 0:
					first = sq
					if (target & 7) == ChessRules.KING:
						break
					continue
				var front_value: int = ChessRules.PIECE_VALUES[pos.board[first] & 7]
				var back_value: int = ChessRules.PIECE_VALUES[target & 7]
				var to_king: bool = (target & 7) == ChessRules.KING
				if to_king or back_value > front_value and back_value > ChessRules.PIECE_VALUES[kind] and front_value >= 300:
					var pin: Pin = Pin.new()
					pin.slider = slider
					pin.pinned = first
					pin.behind = sq
					pin.absolute = to_king
					pin.full = to_king and _has_no_moves(pos, first)
					pins.append(pin)
				break
	return pins


static func _has_no_moves(pos: ChessRules, sq: int) -> bool:
	var color: int = pos.board[sq] >> 3
	for to: int in pos.attacks_from(sq):
		var target: int = pos.board[to]
		if target != 0 and (target >> 3) == color:
			continue
		if (pos.board[sq] & 7) == ChessRules.PAWN and target == 0:
			continue
		if pos._piece_may_reach(sq, to, color):
			return false
	if (pos.board[sq] & 7) == ChessRules.PAWN:
		var step: int = sq + PositionFeatures.forward(color)
		return pos.board[step] != 0 or not pos._piece_may_reach(sq, step, color)
	return true


func _pins(before: ChessRules, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var old: Array[Pin] = find_pins(before, us)
	for pin: Pin in find_pins(after, us):
		var known: bool = false
		for earlier: Pin in old:
			known = known or pin.same_as(earlier)
		if known or after.capture_gain(pin.slider, 1 - us) > 0:
			continue
		var kind: int = after.board[pin.pinned] & 7
		if kind == ChessRules.PAWN and not pin.absolute:
			continue
		var text: String = ""
		if pin.absolute and pin.full:
			text = "%s связан%s с королём полностью: двигаться нельзя совсем" % [_owned(after, pin.pinned), "а" if RuText.feminine(kind) else ""]
		elif pin.absolute:
			text = "%s связан%s с королём: сойти с линии нельзя, можно ходить только вдоль неё" % [_owned(after, pin.pinned), "а" if RuText.feminine(kind) else ""]
		else:
			text = "%s связан%s: если уйдёт, под боем окажется %s" % [_owned(after, pin.pinned),
					"а" if RuText.feminine(kind) else "", RuText.piece_at(after, pin.behind)]
		var title: String = "Связка"
		if pin.absolute:
			title = "Полная связка" if pin.full else "Неполная связка"
		found.append(Insight.create(&"pin", title, text, Insight.TACTICS, true,
				5.5 if kind != ChessRules.PAWN else 2.5, PackedInt32Array([pin.slider, pin.pinned, pin.behind]),
				[Vector2i(pin.slider, pin.behind)] as Array[Vector2i]))
		return


func _skewer(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var slider: int = ChessRules.move_to(move)
	var kind: int = after.board[slider] & 7
	if kind < ChessRules.BISHOP or kind > ChessRules.QUEEN or after.capture_gain(slider, 1 - us) > 0:
		return
	for d: int in range(4 if kind == ChessRules.BISHOP else 0, 4 if kind == ChessRules.ROOK else 8):
		var front: int = -1
		for sq: int in ChessRules.rays[slider * 8 + d]:
			var piece: int = after.board[sq]
			if piece == 0:
				continue
			if (piece >> 3) == us:
				break
			if front < 0:
				front = sq
				continue
			var front_kind: int = after.board[front] & 7
			var must_move: bool = front_kind == ChessRules.KING \
					or ChessRules.PIECE_VALUES[front_kind] > ChessRules.PIECE_VALUES[kind]
			var back_value: int = ChessRules.PIECE_VALUES[piece & 7]
			if must_move and (piece & 7) != ChessRules.KING and back_value >= 300 \
					and back_value <= ChessRules.PIECE_VALUES[front_kind] \
					and (back_value > ChessRules.PIECE_VALUES[kind] or _undefended_behind(after, sq, front, us)):
				found.append(Insight.create(&"skewer", "Сквозной удар",
						"%s бьёт насквозь: %s обязан%s уйти, а за %s стоит %s" % [RuText.piece(kind),
							_owned(after, front), "а" if RuText.feminine(front_kind) else "",
							"ней" if RuText.feminine(front_kind) else "ним", RuText.piece_at(after, sq)],
						Insight.TACTICS, true, 8.0, PackedInt32Array([front, sq]),
						[Vector2i(slider, sq)] as Array[Vector2i]))
			break


static func _undefended_behind(pos: ChessRules, sq: int, front: int, us: int) -> bool:
	for from: int in pos.attackers_of(sq, 1 - us):
		if from != front:
			return false
	return true


# --- Работа с защитниками --------------------------------------------------

func _removed_defender(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var to: int = ChessRules.move_to(move)
	var victim: int = before.board[to]
	if victim == 0 or (victim & 7) == ChessRules.PAWN:
		return
	for sq: int in before.attacks_from(to):
		var guarded: int = before.board[sq]
		if guarded == 0 or (guarded >> 3) == us or (guarded & 7) == ChessRules.KING:
			continue
		if before.capture_gain(sq, us) == 0 and after.capture_gain(sq, us) >= 100:
			found.append(Insight.create(&"remove_defender", "Уничтожение защитника",
					"%s защищал%s %s — теперь этой защиты нет" % [RuText.piece_at(before, to),
						"а" if RuText.feminine(victim & 7) else "", RuText.piece_at(before, sq, RuText.Case.ACC)],
					Insight.TACTICS, true, 7.5, PackedInt32Array([to, sq])))
			return


func _interference(before: ChessRules, move: int, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	var to: int = ChessRules.move_to(move)
	if before.board[to] != 0:
		return
	for guard: int in after.attackers_of(to, 1 - us) + before.attackers_of(to, 1 - us):
		var kind: int = before.board[guard] & 7
		if kind < ChessRules.BISHOP or kind > ChessRules.QUEEN:
			continue
		var direction: int = _direction(guard, to)
		if direction < 0:
			continue
		for sq: int in ChessRules.rays[to * 8 + direction]:
			var piece: int = after.board[sq]
			if piece == 0:
				continue
			if (piece >> 3) != us and (piece & 7) != ChessRules.KING and before.board[sq] == piece \
					and before.capture_gain(sq, us) == 0 and after.capture_gain(sq, us) >= 200:
				found.append(Insight.create(&"interference", "Перекрытие",
						"ход на %s перекрыл линию: %s больше не защищает %s" % [ChessRules.square_name(to),
							RuText.piece_at(before, guard), RuText.piece_at(after, sq, RuText.Case.ACC)],
						Insight.TACTICS, true, 7.5, PackedInt32Array([guard, to, sq])))
				return
			break


func _trapped_piece(before: ChessRules, after: ChessRules, found: Array[Insight]) -> void:
	var us: int = before.turn
	if after.in_check(1 - us):
		return
	var loose: Dictionary[int, int] = after.hanging_pieces(1 - us)
	for sq: int in loose:
		var kind: int = after.board[sq] & 7
		if kind == ChessRules.PAWN or loose[sq] < 200 or before.board[sq] != after.board[sq]:
			continue
		var can_escape: bool = false
		for reply: int in after.legal_moves_from(sq):
			if after.see(reply) >= 0:
				can_escape = true
				break
		if not can_escape and not _was_trapped(before, sq, us):
			found.append(Insight.create(&"trapped", "Пойманная фигура",
					"%s под боем, и безопасных полей для отхода нет" % _owned(after, sq),
					Insight.TACTICS, true, 7.8, PackedInt32Array([sq])))
			return


static func _was_trapped(before: ChessRules, sq: int, us: int) -> bool:
	return before.capture_gain(sq, us) >= 200


## Вместо ожидаемого взятия — шах или более сильная угроза, а взять можно и потом.
func _intermediate_move(before: ChessRules, move: int, after: ChessRules, reply_pv: PackedStringArray, found: Array[Insight]) -> void:
	var last: int = before.last_move()
	if last == 0 or reply_pv.size() < 2:
		return
	var expected: int = ChessRules.move_to(last)
	if ChessRules.move_to(move) == expected or before.halfmove != 0 or (before.board[expected] & 7) == ChessRules.PAWN:
		return
	if before.capture_gain(expected, before.turn) < 200:
		return
	var later: int = ChessRules.square_index(reply_pv[1].substr(2, 2))
	if later == expected and (after.in_check(after.turn) or _count_real_threats(after, before.turn) >= 1):
		found.append(Insight.create(&"intermediate", "Промежуточный ход",
				"забрать на %s можно и следующим ходом, а сначала — ход, на который обязаны отвечать" % ChessRules.square_name(expected),
				Insight.TACTICS, true, 8.0, PackedInt32Array([expected])))


func _lure_and_deflect(before: ChessRules, move: int, after: ChessRules, pv: PackedStringArray, found: Array[Insight]) -> void:
	var us: int = before.turn
	var to: int = ChessRules.move_to(move)
	var offered: int = ChessRules.PIECE_VALUES[after.board[to] & 7]
	if before.see(move) > -100 or offered < 300:
		return
	var reply: int = after.move_from_uci(pv[0])
	if reply == 0:
		return
	var responder: int = ChessRules.move_from(reply)
	var landed: int = ChessRules.move_to(reply)
	if landed != to:
		return
	var second: ChessRules = after.clone()
	second.make_move(reply)
	var follow: int = second.move_from_uci(pv[1])
	if follow == 0:
		return
	var strike: int = ChessRules.move_to(follow)
	var third: ChessRules = second.clone()
	third.make_move(follow)
	var mates: bool = third.in_check(third.turn) and not third.has_legal_move()
	var responder_kind: int = after.board[responder] & 7
	var who: String = _owned(after, responder)
	var wins_target: bool = second.board[strike] != 0 and second.see(follow) >= 200
	if strike != landed and after.attacks_from(responder).has(strike) and not second.attacks_from(landed).has(strike) \
			and (mates or wins_target):
		found.append(Insight.create(&"deflection", "Отвлечение",
				"%s вынужден%s взять на %s и бросает поле %s, за которое отвечал%s" % [who,
					"а" if RuText.feminine(responder_kind) else "", ChessRules.square_name(to),
					ChessRules.square_name(strike), "а" if RuText.feminine(responder_kind) else ""],
				Insight.TACTICS, true, 9.5, PackedInt32Array([responder, to, strike]),
				[Vector2i(responder, to)] as Array[Vector2i]))
	elif mates or strike == landed and second.see(follow) > offered - 100 or _hits_after(third, strike, landed, us):
		found.append(Insight.create(&"decoy", "Завлечение",
				"жертва заманивает %s на поле %s, где по %s и приходится удар" % [_owned(after, responder, RuText.Case.ACC),
					ChessRules.square_name(to), "ней" if RuText.feminine(responder_kind) else "нему"],
				Insight.TACTICS, true, 9.5, PackedInt32Array([responder, to]),
				[Vector2i(responder, to)] as Array[Vector2i]))


func _hits_after(pos: ChessRules, striker: int, landed: int, us: int) -> bool:
	if pos.board[striker] == 0 or (pos.board[striker] >> 3) != us:
		return false
	var targets: PackedInt32Array = _real_targets(pos, striker)
	return targets.size() >= 2 and targets.has(landed)

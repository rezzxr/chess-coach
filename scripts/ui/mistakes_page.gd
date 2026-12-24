class_name MistakesPage
extends VBoxContainer
## Вкладка «Мои ошибки»: позиции из своих партий. Нерешённые идут без темы, без сыгранного хода
## и вперемешку со спокойными: за доской тоже никто не подскажет, что сейчас тактика.

signal solve_requested(index: int)

@onready var _summary: Label = $Summary
@onready var _list: VBoxContainer = $Scroll/List

var _xp: XPManager


func setup(xp: XPManager) -> void:
	_xp = xp
	visibility_changed.connect(refresh)


func refresh() -> void:
	if not is_visible_in_tree():
		return
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var total: int = _xp.total_mistakes()
	if total == 0:
		_summary.text = "Пока пусто. Сюда сами попадут позиции, где ты ошибся, зевнул или упустил победу."
		return
	var open: int = _xp.open_mistakes()
	var order: PackedInt32Array = _xp.training_order()
	if open == 0:
		_summary.text = "Все свои ошибки ты уже решил."
	else:
		_summary.text = "Ошибок осталось: %d из %d. За решённую %d опыта. %s" % [open, total, XPManager.XP_MISTAKE_SOLVED,
				"Среди них спрятаны спокойные позиции из твоих же партий: где именно ошибка, не скажу." if order.size() > open
				else "Спокойные позиции из твоих партий подмешаются, когда ты сыграешь ещё."]
	for index: int in order:
		_list.add_child(_row(index, false))
	for i: int in _xp.mistakes.size():
		if _xp.mistakes[i]["solved"] == true and not _xp.is_quiet(i):
			_list.add_child(_row(i, true))


func _row(index: int, solved: bool) -> Control:
	var item: Dictionary = _xp.mistakes[index]
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var board: MiniBoard = MiniBoard.new()
	board.custom_minimum_size = Vector2(112, 112)
	board.setup(item["fen"], str(item.get("played", "")) if solved else "")
	row.add_child(board)

	var words: VBoxContainer = VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var theme_text: String = str(item.get("theme", "Расчёт вариантов"))
	var title: Label = CoachPanel.make_label(theme_text if solved else describe(item), &"HeadingLabel")
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(title)
	var attempts: int = item["attempts"]
	var detail: String = ""
	if solved:
		var pos: ChessRules = ChessRules.new(item["fen"])
		var played: int = pos.move_from_uci(str(item.get("played", "")))
		var category: int = item["category"]
		detail = "%s · решено" % RezzxrCoach.TITLES[category]
		if played != 0:
			detail += ". Тогда %s" % RuText.describe_move(pos, played, pos.turn)
	else:
		detail = "Твой ход, ты играл %s" % ("белыми" if ChessRules.new(item["fen"]).turn == ChessRules.WHITE else "чёрными")
		if attempts > 0:
			detail += " · попыток: %d" % attempts
	var note: Label = CoachPanel.make_label(detail, &"MutedLabel")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(note)
	row.add_child(words)

	var solve: Button = Button.new()
	solve.text = "Повторить" if solved else "Решить"
	if not solved:
		solve.theme_type_variation = &"PrimaryButton"
	solve.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	solve.pressed.connect(solve_requested.emit.bind(index))
	row.add_child(solve)
	return row


## «Партия от 23.12.2026, ход 14» — одинаково для ошибок и спокойных позиций.
static func describe(item: Dictionary) -> String:
	var parts: PackedStringArray = str(item.get("date", "")).split("-")
	var when: String = " от %s.%s.%s" % [parts[2], parts[1], parts[0]] if parts.size() == 3 else ""
	return "Партия%s, ход %s" % [when, str(item["fen"]).get_slice(" ", 5)]

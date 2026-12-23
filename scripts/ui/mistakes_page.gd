class_name MistakesPage
extends VBoxContainer
## Вкладка «Мои ошибки»: позиции из своих партий, где был найден плохой ход.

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
	if _xp.mistakes.is_empty():
		_summary.text = "Пока пусто. Сюда сами попадут позиции, где ты ошибся, зевнул или упустил победу."
		return
	var open: int = _xp.open_mistakes()
	_summary.text = "Все свои ошибки ты уже решил." if open == 0 else "Осталось решить: %d из %d. За решение без подсказки ответа — %d опыта." % [
			open, _xp.mistakes.size(), XPManager.XP_MISTAKE_SOLVED]
	for solved: bool in [false, true] as Array[bool]:
		for i: int in _xp.mistakes.size():
			if _xp.mistakes[i]["solved"] == solved:
				_list.add_child(_row(i))


func _row(index: int) -> Control:
	var item: Dictionary = _xp.mistakes[index]
	var solved: bool = item["solved"]
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var board: MiniBoard = MiniBoard.new()
	board.custom_minimum_size = Vector2(112, 112)
	board.setup(item["fen"], str(item.get("played", "")))
	row.add_child(board)

	var words: VBoxContainer = VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var category: int = item["category"]
	var title: Label = CoachPanel.make_label(str(item.get("theme", "Расчёт вариантов")), &"HeadingLabel")
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(title)
	var kind: Label = CoachPanel.make_label(RezzxrCoach.TITLES[category] + (" · решено" if solved else ""), &"")
	kind.add_theme_color_override("font_color", Palette.FAINT if solved else Palette.CATEGORIES[category])
	words.add_child(kind)
	var attempts: int = item["attempts"]
	var detail: String = "Ты сыграл: %s" % str(item.get("played_label", item.get("played", "")))
	if attempts > 0:
		detail += " · попыток: %d" % attempts
	var played: Label = CoachPanel.make_label(detail, &"MutedLabel")
	played.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(played)
	row.add_child(words)

	var solve: Button = Button.new()
	solve.text = "Повторить" if solved else "Решить"
	if not solved:
		solve.theme_type_variation = &"PrimaryButton"
	solve.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	solve.pressed.connect(solve_requested.emit.bind(index))
	row.add_child(solve)
	return row

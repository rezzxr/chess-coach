class_name ProgressPage
extends VBoxContainer
## Вкладка «Прогресс»: уровень, четыре навыка и за что даётся опыт.

@onready var _level: Label = $Level
@onready var _bar: ProgressBar = $Bar
@onready var _next: Label = $Next
@onready var _skills: GridContainer = $Skills
@onready var _totals: Label = $Totals

var _xp: XPManager
var _bars: Dictionary[StringName, ProgressBar] = {}
var _values: Dictionary[StringName, Label] = {}
var _counts: Dictionary[StringName, Label] = {}


func setup(xp: XPManager) -> void:
	_xp = xp
	for skill: StringName in XPManager.SKILLS:
		_skills.add_child(CoachPanel.make_label(XPManager.SKILL_TITLES[skill], &"HeadingLabel"))
		var bar: ProgressBar = ProgressBar.new()
		bar.show_percentage = false
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.custom_minimum_size.y = 10
		_skills.add_child(bar)
		_bars[skill] = bar
		_values[skill] = CoachPanel.make_label("", &"HeadingLabel")
		_values[skill].custom_minimum_size.x = 36
		_values[skill].horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_skills.add_child(_values[skill])
		_counts[skill] = CoachPanel.make_label("", &"MutedLabel")
		_skills.add_child(_counts[skill])
	xp.changed.connect(refresh)
	refresh()


func refresh() -> void:
	var level: int = _xp.level()
	_level.text = "Уровень %d · %s" % [level, _xp.level_title()]
	_bar.value = _xp.level_progress() * 100.0
	_next.text = "До следующего уровня: %d опыта. Всего набрано %d." % [XPManager.xp_for_level(level + 1) - _xp.xp, _xp.xp]
	for skill: StringName in XPManager.SKILLS:
		_bars[skill].value = _xp.skills[skill]
		_values[skill].text = str(roundi(_xp.skills[skill]))
		_counts[skill].text = "найдено %d, упущено %d" % [_xp.skill_found[skill], _xp.skill_missed[skill]]
	var solved: int = _xp.total_mistakes() - _xp.open_mistakes()
	_totals.text = "Разобрано партий: %d\nЛучшая серия ходов без ошибок: %d\nРешено своих ошибок: %d из %d" % [
			_xp.games_finished, _xp.best_streak, solved, _xp.total_mistakes()]

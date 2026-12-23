class_name PlayerBar
extends HBoxContainer
## Строка под доской: уровень, опыт, серия и только что полученная награда.

@onready var _level: Label = $Level
@onready var _bar: ProgressBar = $Bar
@onready var _amount: Label = $Amount
@onready var _toast: Label = $Toast
@onready var _streak: Label = $Streak

var _fade: Tween


func setup(xp: XPManager) -> void:
	xp.changed.connect(refresh.bind(xp))
	xp.xp_gained.connect(_on_gained)
	refresh(xp)


func refresh(xp: XPManager) -> void:
	var level: int = xp.level()
	_level.text = "Уровень %d · %s" % [level, xp.level_title()]
	_bar.value = xp.level_progress() * 100.0
	_amount.text = "%d / %d" % [xp.xp, XPManager.xp_for_level(level + 1)]
	_streak.visible = xp.streak >= 3
	_streak.text = "Серия %d · ×%.1f" % [xp.streak, XPManager.streak_multiplier(xp.streak)]


## Итог блица вместо награды за последний ход.
func show_total(amount: int) -> void:
	if amount > 0:
		_show_toast("+%d за партию" % amount)


func _on_gained(amount: int, reason: String) -> void:
	_show_toast("+%d · %s" % [amount, reason])


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	if _fade != null:
		_fade.kill()
	_fade = create_tween()
	_fade.tween_interval(2.6)
	_fade.tween_property(_toast, "modulate:a", 0.0, 0.5)

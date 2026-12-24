class_name StrengthControl
extends HBoxContainer
## Ползунок силы ответов. Число рядом честно говорит, что именно оно значит для текущего движка.

signal changed(elo: int)

@onready var _slider: HSlider = $Slider
@onready var _value: Label = $Value

var _services: AppServices


func setup(services: AppServices) -> void:
	_services = services
	_slider.set_value_no_signal(float(services.xp.settings["opponent_elo"]))
	_slider.value_changed.connect(_on_value_changed)
	_slider.drag_ended.connect(func(_moved: bool) -> void: _save())
	_slider.focus_exited.connect(_save)
	services.bridge.status_changed.connect(func(_status: EngineStatus) -> void: _refresh())
	_refresh()


func elo() -> int:
	return int(_slider.value)


func _save() -> void:
	if int(_services.xp.settings["opponent_elo"]) != elo():
		_services.xp.set_setting("opponent_elo", elo())


func _on_value_changed(_new_value: float) -> void:
	_refresh()
	changed.emit(elo())


func _refresh() -> void:
	if _services.bridge.ready_for_work and not _services.bridge.status.is_stockfish:
		# Резервный движок никто не измерял, поэтому числа Elo рядом с ним не показываем.
		_value.text = "мягко" if elo() < 900 else ("средне" if elo() < 1400 else "в полную силу")
		_slider.tooltip_text = "Играет резервный движок. Его сила не измерена в Elo."
	elif elo() < 1320:
		_value.text = "мягко, ~%d" % elo()
		_slider.tooltip_text = "Ниже 1320 Stockfish не опускается. Здесь он намеренно выбирает не лучшие ходы, число условное."
	else:
		_value.text = "%d Elo" % elo()
		_slider.tooltip_text = "Сила моих ответов. Разбор твоих ходов всегда идёт на полной силе."

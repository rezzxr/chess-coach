class_name NewGameDialog
extends Control
## Новая партия: цвет, часы и, если нужно, своя позиция.

signal confirmed(hero: int, fen: String, time: String)

@onready var _white: Button = $Center/Panel/Box/Colors/White
@onready var _black: Button = $Center/Panel/Box/Colors/Black
@onready var _random: Button = $Center/Panel/Box/Colors/Random
@onready var _time: ChoiceRow = $Center/Panel/Box/Time
@onready var _fen_label: Label = $Center/Panel/Box/FenLabel
@onready var _fen: LineEdit = $Center/Panel/Box/Fen
@onready var _error: Label = $Center/Panel/Box/Error
@onready var _start: Button = $Center/Panel/Box/Buttons/Start
@onready var _cancel: Button = $Center/Panel/Box/Buttons/Cancel


func _ready() -> void:
	hide()
	var group: ButtonGroup = ButtonGroup.new()
	for button: Button in [_white, _black, _random] as Array[Button]:
		button.button_group = group
	_white.button_pressed = true
	_start.pressed.connect(_confirm)
	_cancel.pressed.connect(hide)
	_fen.text_submitted.connect(func(_text: String) -> void: _confirm())


## В блице часы обязательны, а начальная позиция всегда обычная.
func open(time: String, blitz: bool) -> void:
	(_time.get_child(0) as Button).visible = not blitz
	_fen_label.visible = not blitz
	_fen.visible = not blitz
	_time.select(time)
	_error.text = ""
	_fen.text = ""
	show()
	_start.grab_focus()


func _confirm() -> void:
	var fen: String = _fen.text.strip_edges()
	if fen == "":
		fen = ChessRules.START_FEN
	else:
		var probe: ChessRules = ChessRules.new()
		if not probe.load_fen(fen):
			_error.text = probe.last_error
			return
		if probe.outcome() != ChessRules.Outcome.ONGOING:
			_error.text = "В этой позиции партия уже закончена."
			return
		fen = probe.to_fen()
	hide()
	var hero: int = ChessRules.WHITE
	if _black.button_pressed:
		hero = ChessRules.BLACK
	elif _random.button_pressed:
		hero = randi() % 2
	confirmed.emit(hero, fen, _time.value())


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()

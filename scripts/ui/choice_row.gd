class_name ChoiceRow
extends HBoxContainer
## Ряд кнопок, из которых нажата ровно одна. Значение кнопки хранится в её метаданных value.

signal chosen(value: String)

var _group: ButtonGroup = ButtonGroup.new()


func _ready() -> void:
	for child: Node in get_children():
		var button: Button = child
		button.toggle_mode = true
		button.button_group = _group
		button.pressed.connect(func() -> void: chosen.emit(value()))


func select(wanted: String) -> void:
	for child: Node in get_children():
		if str(child.get_meta("value")) == wanted:
			(child as Button).set_pressed_no_signal(true)
			return
	(get_child(0) as Button).set_pressed_no_signal(true)


func value() -> String:
	var pressed: BaseButton = _group.get_pressed_button()
	return str(pressed.get_meta("value")) if pressed != null else ""

class_name SettingsPage
extends VBoxContainer
## Вкладка «Настройки»: движок, паузы, сигналы, звук.

signal engine_path_changed(path: String)
signal option_changed(key: String, value: bool)

@onready var _status: Label = $Status
@onready var _details: Label = $Details
@onready var _path: LineEdit = $PathRow/Path
@onready var _browse: Button = $PathRow/Browse
@onready var _apply: Button = $PathRow/Apply
@onready var _pause: CheckButton = $Pause
@onready var _attention: CheckButton = $Attention
@onready var _sound: CheckButton = $Sound
@onready var _dialog: FileDialog = $EngineDialog


func setup(xp: XPManager) -> void:
	_path.text = str(xp.settings["engine_path"])
	_pause.button_pressed = xp.settings["pause_on_mistakes"]
	_attention.button_pressed = xp.settings["attention"]
	_sound.button_pressed = xp.settings["sound"]
	_pause.toggled.connect(func(on: bool) -> void: option_changed.emit("pause_on_mistakes", on))
	_attention.toggled.connect(func(on: bool) -> void: option_changed.emit("attention", on))
	_sound.toggled.connect(func(on: bool) -> void: option_changed.emit("sound", on))
	_browse.pressed.connect(func() -> void: _dialog.popup_centered(Vector2i(900, 600)))
	_dialog.file_selected.connect(_on_file_selected)
	_apply.pressed.connect(func() -> void: engine_path_changed.emit(_path.text.strip_edges()))
	_path.text_submitted.connect(func(text: String) -> void: engine_path_changed.emit(text.strip_edges()))


func _on_file_selected(path: String) -> void:
	_path.text = path
	engine_path_changed.emit(path)


func show_connecting() -> void:
	_status.text = "Запускаю движок…"
	_details.text = ""


func show_status(status: EngineStatus) -> void:
	_status.text = status.headline()
	_status.add_theme_color_override("font_color", Palette.IDEA if status.is_stockfish else Palette.NOTE)
	_details.text = status.details()
	if not status.is_stockfish:
		_details.text += "\nЧтобы включить Stockfish: скачай сборку для Windows с stockfishchess.org, положи файл в папку bin проекта под именем stockfish.exe и нажми «Подключить»."

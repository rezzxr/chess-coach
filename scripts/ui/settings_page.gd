class_name SettingsPage
extends ScrollContainer
## Настройки: движок, звук, доска, поведение тренера. Одна и та же страница в меню и во вкладке партии.

## Настройка сохранена и применена к общим службам. Экрану партии остаётся обновить своё.
signal changed(key: String)
signal engine_path_changed(path: String)

@onready var _badge: EngineBadge = $Box/Badge
@onready var _details: Label = $Box/Details
@onready var _path: LineEdit = $Box/PathRow/Path
@onready var _browse: Button = $Box/PathRow/Browse
@onready var _apply: Button = $Box/PathRow/Apply
@onready var _volume: HSlider = $Box/VolumeRow/Volume
@onready var _volume_value: Label = $Box/VolumeRow/Value
@onready var _themes: ChoiceRow = $Box/ThemeRow/Themes
@onready var _auto_queen: CheckButton = $Box/AutoQueen
@onready var _pause: CheckButton = $Box/Pause
@onready var _attention: CheckButton = $Box/Attention
@onready var _dialog: FileDialog = $EngineDialog

var _services: AppServices


func setup(services: AppServices) -> void:
	_services = services
	_badge.setup(services)
	services.bridge.status_changed.connect(_show_status)
	_show_status(services.bridge.status)
	visibility_changed.connect(_load_values)
	_load_values()
	_volume.value_changed.connect(_on_volume_changed)
	_volume.drag_ended.connect(func(_moved: bool) -> void: _services.sfx.play(&"move"))
	_themes.chosen.connect(func(value: String) -> void: _store("board_theme", value))
	_auto_queen.toggled.connect(func(on: bool) -> void: _store("auto_queen", on))
	_pause.toggled.connect(func(on: bool) -> void: _store("pause_on_mistakes", on))
	_attention.toggled.connect(func(on: bool) -> void: _store("attention", on))
	_browse.pressed.connect(func() -> void: _dialog.popup_centered(Vector2i(900, 600)))
	_dialog.file_selected.connect(_choose_path)
	_apply.pressed.connect(func() -> void: _choose_path(_path.text.strip_edges()))
	_path.text_submitted.connect(func(text: String) -> void: _choose_path(text.strip_edges()))


func _load_values() -> void:
	var settings: Dictionary[String, Variant] = _services.xp.settings
	_path.text = str(settings["engine_path"])
	_volume.set_value_no_signal(float(settings["volume"]) * 100.0)
	_volume_value.text = "%d%%" % roundi(_volume.value)
	_themes.select(str(settings["board_theme"]))
	_auto_queen.set_pressed_no_signal(settings["auto_queen"] == true)
	_pause.set_pressed_no_signal(settings["pause_on_mistakes"] == true)
	_attention.set_pressed_no_signal(settings["attention"] == true)


func _store(key: String, value: Variant) -> void:
	_services.xp.set_setting(key, value)
	_services.apply_settings()
	changed.emit(key)


func _on_volume_changed(value: float) -> void:
	_volume_value.text = "%d%%" % roundi(value)
	_store("volume", value / 100.0)


func _choose_path(path: String) -> void:
	_path.text = path
	_services.xp.set_setting("engine_path", path)
	engine_path_changed.emit(path)


func _show_status(status: EngineStatus) -> void:
	_details.text = status.details()
	_details.visible = _details.text != ""
	if status.link == EngineStatus.Link.MISSING:
		_details.text += "\nЧтобы включить Stockfish, нажми «Скачать Stockfish» или положи свой файл в папку bin под именем stockfish.exe."

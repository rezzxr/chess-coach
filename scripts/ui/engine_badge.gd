class_name EngineBadge
extends VBoxContainer
## Честный значок движка и кнопка, которая скачивает официальный Stockfish.

var _services: AppServices
var _dot: Panel
var _text: Label
var _install: Button
var _note: Label
var _dot_style: StyleBoxFlat = StyleBoxFlat.new()


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	add_child(row)
	_dot = Panel.new()
	_dot.custom_minimum_size = Vector2(10, 10)
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dot_style.set_corner_radius_all(5)
	_dot.add_theme_stylebox_override("panel", _dot_style)
	row.add_child(_dot)
	_text = CoachPanel.make_label("", &"HeadingLabel")
	_text.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_text)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	_install = Button.new()
	_install.add_theme_font_size_override("font_size", 15)
	_install.pressed.connect(_on_install_pressed)
	row.add_child(_install)
	_note = CoachPanel.make_label("", &"MutedLabel")
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.hide()
	add_child(_note)


func setup(services: AppServices) -> void:
	_services = services
	services.bridge.status_changed.connect(show_status)
	services.installer.stage_changed.connect(_on_stage)
	services.installer.progress_changed.connect(_on_progress)
	services.installer.failed.connect(_on_failed)
	services.installer.installed.connect(func(_path: String) -> void: _show_note(""))
	show_status(services.bridge.status)


func show_status(status: EngineStatus) -> void:
	_text.text = status.badge()
	_text.tooltip_text = status.details()
	_text.add_theme_color_override("font_color", status.badge_color())
	_dot_style.bg_color = status.badge_color()
	_show_note("")


func _refresh_button(status: EngineStatus) -> void:
	_install.visible = StockfishInstaller.is_supported() \
			and status.link in [EngineStatus.Link.MISSING, EngineStatus.Link.BROKEN]
	if _services.installer.stage == StockfishInstaller.Stage.DOWNLOADING:
		_install.text = "Отменить"
	else:
		_install.text = "Скачать Stockfish, %d МБ" % roundi(float(StockfishInstaller.RELEASE_SIZE) / 1_000_000.0)
	_install.disabled = _services.installer.stage == StockfishInstaller.Stage.UNPACKING


func _on_install_pressed() -> void:
	if _services.installer.is_busy():
		_services.installer.cancel()
	else:
		_services.installer.start()


func _on_stage(text: String) -> void:
	_show_note(text)


func _on_progress(done: int, total: int) -> void:
	_show_note("Скачиваю %s: %d из %d МБ" % [StockfishInstaller.VERSION, roundi(float(done) / 1_000_000.0), roundi(float(total) / 1_000_000.0)])


func _on_failed(reason: String) -> void:
	_show_note(reason, Palette.THREAT.lightened(0.2))


## Пока загрузчику сказать нечего, на этом месте стоит честное предупреждение о движке.
func _show_note(text: String, color: Color = Palette.MUTED) -> void:
	_note.text = text if text != "" else _services.bridge.status.warning()
	_note.visible = _note.text != ""
	_note.add_theme_color_override("font_color", color)
	_refresh_button(_services.bridge.status)

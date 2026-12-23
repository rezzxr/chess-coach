class_name MainMenu
extends Control
## Главное меню: режим слева, его настройки справа. Выбор уходит в GameSetup, партию ведёт main.tscn.

const PANES: Dictionary[StringName, StringName] = {
	&"Free": &"FreePane", &"Blitz": &"BlitzPane", &"Mistakes": &"MistakesPane", &"Settings": &"SettingsPane"}

@onready var _level: Label = %Level
@onready var _bar: ProgressBar = %Bar
@onready var _amount: Label = %Amount
@onready var _badge: EngineBadge = %Badge
@onready var _mistakes_button: Button = %Mistakes
@onready var _free_color: ChoiceRow = %FreeColor
@onready var _free_time: ChoiceRow = %FreeTime
@onready var _free_strength: StrengthControl = %FreeStrength
@onready var _hunt: CheckButton = %Hunt
@onready var _blitz_color: ChoiceRow = %BlitzColor
@onready var _blitz_time: ChoiceRow = %BlitzTime
@onready var _blitz_strength: StrengthControl = %BlitzStrength
@onready var _mistakes_list: MistakesPage = %MistakesList
@onready var _settings_page: SettingsPage = %SettingsPage

var _services: AppServices


func _ready() -> void:
	_services = AppServices.shared(self)
	_badge.setup(_services)
	_free_strength.setup(_services)
	_blitz_strength.setup(_services)
	_mistakes_list.setup(_services.xp)
	_settings_page.setup(_services)
	_services.xp.changed.connect(_refresh_progress)
	_services.installer.installed.connect(func(_path: String) -> void: _services.bridge.restart(_services.engine_path()))
	_settings_page.engine_path_changed.connect(func(path: String) -> void: _services.bridge.restart(path))
	_mistakes_list.solve_requested.connect(_solve)
	var group: ButtonGroup = ButtonGroup.new()
	for item: StringName in PANES:
		var button: Button = get_node("%" + String(item))
		button.button_group = group
		button.pressed.connect(_open_pane.bind(item))
	%Quit.pressed.connect(_services.quit_game)
	%FreeStart.pressed.connect(_start_free)
	%BlitzStart.pressed.connect(_start_blitz)
	_load_choices()
	_refresh_progress()
	_open_pane(&"Mistakes" if _services.setup.mode == GameSetup.Mode.MISTAKES else (
			&"Blitz" if _services.setup.mode == GameSetup.Mode.BLITZ else &"Free"))


func _load_choices() -> void:
	var settings: Dictionary[String, Variant] = _services.xp.settings
	_free_color.select(str(settings["color"]))
	_blitz_color.select(str(settings["color"]))
	_free_time.select(str(settings["time"]))
	_blitz_time.select(str(settings["blitz_time"]))
	_hunt.set_pressed_no_signal(settings["hunt"] == true)


func _open_pane(item: StringName) -> void:
	for other: StringName in PANES:
		(get_node("%" + String(PANES[other])) as Control).visible = other == item
		(get_node("%" + String(other)) as Button).set_pressed_no_signal(other == item)


func _refresh_progress() -> void:
	var xp: XPManager = _services.xp
	var level: int = xp.level()
	_level.text = "Уровень %d · %s" % [level, xp.level_title()]
	_bar.value = xp.level_progress() * 100.0
	_amount.text = "%d опыта, до следующего уровня %d" % [xp.xp, XPManager.xp_for_level(level + 1) - xp.xp]
	var open: int = xp.open_mistakes()
	_mistakes_button.text = "Мои ошибки · %d" % open if open > 0 else "Мои ошибки"


# --- Начало игры -----------------------------------------------------------

func _start_free() -> void:
	_store({"color": _free_color.value(), "time": _free_time.value(),
			"opponent_elo": _free_strength.elo(), "hunt": _hunt.button_pressed})
	_open(GameSetup.Mode.FREE, _free_color.value(), _free_time.value())


func _start_blitz() -> void:
	_store({"color": _blitz_color.value(), "blitz_time": _blitz_time.value(), "opponent_elo": _blitz_strength.elo()})
	_open(GameSetup.Mode.BLITZ, _blitz_color.value(), _blitz_time.value())


func _store(choices: Dictionary) -> void:
	for key: String in choices:
		_services.xp.set_setting(key, choices[key])


func _open(mode: GameSetup.Mode, color: String, time: String) -> void:
	_services.setup.mode = mode
	_services.setup.hero = GameSetup.hero_for(color)
	_services.setup.time = time
	_services.setup.fen = ChessRules.START_FEN
	_services.open_game()


func _solve(index: int) -> void:
	_services.setup.mode = GameSetup.Mode.MISTAKES
	_services.mistake_index = index
	_services.open_game()

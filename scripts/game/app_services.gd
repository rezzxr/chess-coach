class_name AppServices
extends Node
## То, что живёт дольше одного экрана: движок, прогресс, звук, загрузка Stockfish и выбор из меню.
## Создаётся первым открытым экраном и висит под корнем дерева, поэтому при переходе
## из меню в партию Stockfish не перезапускается.

const MENU_SCENE: String = "res://scenes/main_menu.tscn"
const GAME_SCENE: String = "res://scenes/main.tscn"

static var _instance: AppServices

var xp: XPManager = XPManager.new()
var bridge: StockfishBridge = StockfishBridge.new()
var sfx: Sfx = Sfx.new()
var installer: StockfishInstaller = StockfishInstaller.new()
var setup: GameSetup = GameSetup.new()
## Какую свою ошибку решать, когда setup.mode == MISTAKES.
var mistake_index: int = -1


static func shared(from: Node) -> AppServices:
	if _instance == null:
		_instance = AppServices.new()
		_instance.name = "AppServices"
		# Корень в этот момент ещё собирает сцену, поэтому добавляемся чуть позже.
		from.get_tree().root.add_child.call_deferred(_instance)
	return _instance


func _init() -> void:
	xp.load_progress()
	for part: Node in [xp, bridge, sfx, installer] as Array[Node]:
		add_child(part)
	apply_settings()
	# Скачанный файл важнее прежнего пути: старый мог указывать на неработающую программу.
	installer.installed.connect(func(path: String) -> void: xp.set_setting("engine_path", path))
	bridge.start(engine_path())


func _ready() -> void:
	get_tree().auto_accept_quit = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()


## Выход одним путём для крестика и кнопки: звук замолкает и успевает освободиться.
func quit_game() -> void:
	sfx.stop_all()
	xp.save_progress()
	await get_tree().create_timer(0.08).timeout
	get_tree().quit()


func _exit_tree() -> void:
	# Дочерний мост сам остановит поток и процесс в своём _exit_tree.
	if _instance == self:
		_instance = null


func engine_path() -> String:
	return str(xp.settings["engine_path"])


func apply_settings() -> void:
	# В прежней версии звук был переключателем: выключенный превращаем в нулевую громкость.
	if xp.settings["sound"] == false:
		xp.settings["sound"] = true
		xp.settings["volume"] = 0.0
	sfx.volume = clampf(float(xp.settings["volume"]), 0.0, 1.0)
	Palette.use_board_theme(str(xp.settings["board_theme"]))


func open_game() -> void:
	get_tree().change_scene_to_file(GAME_SCENE)


func open_menu() -> void:
	get_tree().change_scene_to_file(MENU_SCENE)

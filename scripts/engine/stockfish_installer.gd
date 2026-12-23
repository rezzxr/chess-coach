class_name StockfishInstaller
extends Node
## Скачивает официальный Stockfish одной кнопкой: архив с GitHub, проверка SHA-256, распаковка, проверка PE.
## Готовый файл лежит в user://stockfish/stockfish.exe, там его находит StockfishBridge.

signal progress_changed(done_bytes: int, total_bytes: int)
signal stage_changed(text: String)
signal installed(path: String)
signal failed(reason: String)

enum Stage { IDLE, DOWNLOADING, UNPACKING }

const VERSION: String = "Stockfish 19"
const RELEASE_URL: String = "https://github.com/official-stockfish/Stockfish/releases/download/sf_19/stockfish-windows-x86-64-universal.zip"
## Размер и контрольная сумма архива из официального релиза sf_19.
const RELEASE_SIZE: int = 81_431_614
const RELEASE_SHA256: String = "3c8bf1f9ea66a09350a40df4f632288285ac206d99f33ab5842c408fc30b48a7"
const FOLDER: String = "user://stockfish"
const TARGET: String = "user://stockfish/stockfish.exe"
const MIN_EXE_SIZE: int = 1_000_000
const PE_MACHINE_X64: int = 0x8664

## Меняются только в тестах.
var url: String = RELEASE_URL
var expected_size: int = RELEASE_SIZE
var expected_sha256: String = RELEASE_SHA256
var target: String = TARGET

var stage: Stage = Stage.IDLE

var _request: HTTPRequest
var _thread: Thread
var _shown_bytes: int = -1


func _ready() -> void:
	set_process(false)


## Программа для Windows запускается только на Windows, в других системах скачивать её незачем.
static func is_supported() -> bool:
	return OS.get_name() == "Windows"


func is_busy() -> bool:
	return stage != Stage.IDLE


func start() -> void:
	if is_busy():
		return
	var error: Error = DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if error != OK:
		_fail("Не могу создать папку для движка: %s." % error_string(error))
		return
	_request = HTTPRequest.new()
	_request.use_threads = true
	_request.download_file = _archive_path()
	_request.timeout = 0.0
	add_child(_request)
	_request.request_completed.connect(_on_downloaded)
	error = _request.request(url, PackedStringArray(["User-Agent: rezzxr-chess-academy"]))
	if error != OK:
		_fail("Не удалось начать загрузку: %s." % error_string(error))
		return
	stage = Stage.DOWNLOADING
	_shown_bytes = -1
	set_process(true)
	stage_changed.emit("Скачиваю %s…" % VERSION)


func cancel() -> void:
	if stage != Stage.DOWNLOADING:
		return
	_request.cancel_request()
	_fail("Загрузка отменена.")


func _process(_delta: float) -> void:
	if stage != Stage.DOWNLOADING:
		return
	var done: int = _request.get_downloaded_bytes()
	if done == _shown_bytes:
		return
	_shown_bytes = done
	progress_changed.emit(done, _request.get_body_size() if _request.get_body_size() > 0 else expected_size)


func _on_downloaded(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		_fail(_network_reason(result))
		return
	if code != 200:
		_fail("Сервер ответил кодом %d вместо файла." % code)
		return
	_drop_request()
	stage = Stage.UNPACKING
	set_process(false)
	stage_changed.emit("Проверяю и распаковываю…")
	# Архив большой: хеш и распаковка идут в потоке, чтобы игра не замирала.
	_thread = Thread.new()
	_thread.start(_unpack.bind(_archive_path(), target, expected_size, expected_sha256))


static func _network_reason(result: int) -> String:
	match result:
		HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CONNECTION_ERROR:
			return "Нет связи с GitHub. Проверь интернет и попробуй ещё раз."
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "Защищённое соединение с GitHub не установилось. Его может блокировать сеть или антивирус."
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "Не могу записать файл на диск. Проверь свободное место."
	return "Загрузка оборвалась (код %d). Попробуй ещё раз." % result


## Работает в потоке. Пустая строка — готово, иначе причина отказа.
func _unpack(archive: String, to_path: String, size: int, sha256: String) -> void:
	var reason: String = unpack_archive(archive, to_path, size, sha256)
	DirAccess.remove_absolute(archive)
	_on_unpacked.call_deferred(reason)


static func unpack_archive(archive: String, to_path: String, size: int, sha256: String) -> String:
	var file: FileAccess = FileAccess.open(archive, FileAccess.READ)
	if file == null:
		return "Скачанный архив не открывается."
	var actual: int = file.get_length()
	file.close()
	if size > 0 and actual != size:
		return "Архив скачался не полностью: %d из %d байт." % [actual, size]
	if sha256 != "" and FileAccess.get_sha256(archive) != sha256:
		return "Контрольная сумма архива не совпала с официальной. Файл удалён."
	var zip: ZIPReader = ZIPReader.new()
	if zip.open(archive) != OK:
		return "Скачанный файл — не архив ZIP."
	var program: String = ""
	var license: String = ""
	for entry: String in zip.get_files():
		var entry_name: String = entry.get_file().to_lower()
		if entry_name.begins_with("stockfish") and entry_name.ends_with(".exe"):
			program = entry
		elif entry_name in ["copying.txt", "copying"]:
			license = entry
	if program == "":
		zip.close()
		return "В архиве нет программы stockfish."
	var bytes: PackedByteArray = zip.read_file(program)
	var license_bytes: PackedByteArray = zip.read_file(license) if license != "" else PackedByteArray()
	zip.close()
	var flaw: String = exe_problem(bytes)
	if flaw != "":
		return flaw
	# Пишем рядом и переименовываем: недописанный файл никогда не окажется под рабочим именем.
	var temporary: String = to_path + ".part"
	var out: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if out == null or not out.store_buffer(bytes):
		return "Не могу записать программу на диск. Проверь свободное место."
	out.close()
	if FileAccess.file_exists(to_path):
		DirAccess.remove_absolute(to_path)
	if DirAccess.rename_absolute(temporary, to_path) != OK:
		return "Не могу заменить старый файл движка. Закрой программы, которые им пользуются."
	if not license_bytes.is_empty():
		var copy: FileAccess = FileAccess.open(to_path.get_base_dir().path_join("Copying.txt"), FileAccess.WRITE)
		if copy != null:
			copy.store_buffer(license_bytes)
	return ""


## Настоящая ли это 64-битная программа Windows. Пустая строка — да.
static func exe_problem(bytes: PackedByteArray) -> String:
	if bytes.size() < MIN_EXE_SIZE:
		return "Файл программы слишком мал: %d байт." % bytes.size()
	if bytes[0] != 0x4D or bytes[1] != 0x5A:
		return "Это не программа Windows: нет подписи MZ."
	var header: int = bytes.decode_u32(0x3C)
	if header + 6 > bytes.size() or bytes.decode_u32(header) != 0x00004550:
		return "Это не программа Windows: нет заголовка PE."
	if bytes.decode_u16(header + 4) != PE_MACHINE_X64:
		return "Программа собрана не для 64-битного процессора x86."
	return ""


func _on_unpacked(reason: String) -> void:
	_join_thread()
	if reason != "":
		_fail(reason)
		return
	stage = Stage.IDLE
	installed.emit(ProjectSettings.globalize_path(target))


func _fail(reason: String) -> void:
	_drop_request()
	DirAccess.remove_absolute(_archive_path())
	stage = Stage.IDLE
	set_process(false)
	failed.emit(reason)


func _archive_path() -> String:
	return target.get_base_dir().path_join("stockfish.zip.part")


func _drop_request() -> void:
	if _request != null:
		_request.queue_free()
		_request = null


func _join_thread() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


func _exit_tree() -> void:
	if _request != null:
		_request.cancel_request()
	_join_thread()

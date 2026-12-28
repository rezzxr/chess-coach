class_name StockfishBridge
extends Node
## Мост к Stockfish: отдельный поток Thread, настоящий процесс через OS.execute_with_pipe, протокол UCI.
## Никакого запасного перебора: если процесс не запустился или не отвечает, в статус пишется
## точная поломка, задания умирают без результата, а выдуманный ход не подставляется никогда.
##
## Канал открывается неблокирующим: поток сам пишет и сам читает, поэтому отмена поиска
## и выход из игры не могут повиснуть на чтении от зависшего процесса. После каждой команды —
## обязательный flush(): без него Stockfish может так и не увидеть команду в канале.

signal status_changed(status: EngineStatus)
## Промежуточный результат: очередная глубина готова.
signal progress(result: EngineResult)
signal finished(result: EngineResult)

## Единственная сила в игре: и ответы rezzxr, и проверка каждого хода ученика. Выбора в интерфейсе нет.
const FIXED_ELO: int = 2500
const LINES: int = 3
const THREADS: int = 2
const HASH_MB: int = 128
const REPLY_DEPTH: int = 14
const REPLY_TIME_MS: int = 900
const THREAT_DEPTH: int = 14
const THREAT_TIME_MS: int = 600
const HANDSHAKE_TIMEOUT_MS: int = 15_000
const SEARCH_TIMEOUT_MS: int = 60_000
const POLL_DELAY_MS: int = 2
const EXIT_GRACE_MS: int = 400
const SURVEY_DEPTH: int = 12
const SURVEY_TIME_MS: int = 900
const SURVEY_LINES: int = 16

var status: EngineStatus = EngineStatus.new()
var ready_for_work: bool = false
## Журнал диагностики: строка на каждый проверенный путь и каждую поломку, по порядку.
var diagnostics: PackedStringArray = PackedStringArray()

var _thread: Thread
var _mutex: Mutex = Mutex.new()
var _wake: Semaphore = Semaphore.new()
var _queue: Array[EngineJob] = []
var _next_id: int = 1
## Задания с номером меньше этого считаются устаревшими.
var _valid_from: int = 1
## Отдельные задания, которые больше не нужны.
var _dropped: Dictionary[int, bool] = {}
## Не 0 — текущий анализ можно закончить досрочно, как только достигнута эта глубина.
var _hurry_depth: int = 0
var _quit: bool = false
var _custom_path: String = ""
## Ошибка уже показана в статусе: второй плашки про то же самое не нужно.
var _error_reported: bool = false

# Дальше — только для рабочего потока.
var _pipe: FileAccess
var _err_pipe: FileAccess
var _pid: int = -1
var _rx: PackedByteArray = PackedByteArray()
var _rx_lines: PackedStringArray = PackedStringArray()
var _sent_options: Dictionary[String, String] = {}
var _restarts: int = 0
var _worker_uses_stockfish: bool = false
## Точная формулировка последней поломки для статуса и журнала.
var _failure_reason: String = ""
## Всё, что отправлено движку до первого задания: этим подтверждается, на какой силе он запущен.
var _startup_commands: PackedStringArray = PackedStringArray()


func start(custom_path: String = "") -> void:
	if _thread != null:
		return
	_custom_path = custom_path
	_quit = false
	_thread = Thread.new()
	var error: Error = _thread.start(_worker)
	if error != OK:
		push_error("Не удалось запустить поток движка: %s" % error_string(error))
		_thread = null


## Останавливает поток и процесс движка. Безопасно вызывать повторно.
func stop() -> void:
	if _thread == null:
		return
	_mutex.lock()
	_quit = true
	_queue.clear()
	_mutex.unlock()
	_wake.post()
	_thread.wait_to_finish()
	_thread = null
	ready_for_work = false


func restart(custom_path: String) -> void:
	stop()
	_restarts = 0
	_error_reported = false
	status = EngineStatus.new()
	status_changed.emit(status)
	start(custom_path)


func _exit_tree() -> void:
	stop()


# --- Вызовы из главного потока --------------------------------------------

func analyse(base_fen: String, moves: PackedStringArray, kind: EngineJob.Kind = EngineJob.Kind.ANALYSIS,
		depth: int = 18, movetime_ms: int = 1600, multipv: int = LINES) -> int:
	var job: EngineJob = EngineJob.new()
	job.kind = kind
	job.base_fen = base_fen
	job.moves = moves.duplicate()
	job.depth = depth
	job.movetime_ms = movetime_ms
	job.multipv = multipv
	return _push(job)


## Широкий просмотр: много линий, чтобы среди них нашлась правдоподобная ошибка.
func survey(base_fen: String, moves: PackedStringArray) -> int:
	return analyse(base_fen, moves, EngineJob.Kind.MISTAKE, SURVEY_DEPTH, SURVEY_TIME_MS, SURVEY_LINES)


## Что сделает соперник в позиции, где ученик пропустил ход.
func probe_threat(passed_fen: String) -> int:
	return analyse(passed_fen, PackedStringArray(), EngineJob.Kind.THREAT, THREAT_DEPTH, THREAT_TIME_MS)


## Ответ rezzxr: движку уходит ровно «go movetime 900». time_limit_ms интерфейс больше не диктует,
## но параметр оставлен, чтобы не ломать вызовы из контроллера.
func request_reply(base_fen: String, moves: PackedStringArray, time_limit_ms: int = 0) -> int:
	return analyse(base_fen, moves, EngineJob.Kind.REPLY, REPLY_DEPTH,
			mini(REPLY_TIME_MS, time_limit_ms) if time_limit_ms > 0 else REPLY_TIME_MS)


func _push(job: EngineJob) -> int:
	_mutex.lock()
	job.id = _next_id
	_next_id += 1
	_queue.append(job)
	_mutex.unlock()
	_wake.post()
	return job.id


## Все поставленные ранее задания становятся устаревшими: очередь чистится, идущему поиску поток
## тут же отправляет stop, а запоздавший ответ отбрасывается по номеру задания.
func cancel_all() -> void:
	_mutex.lock()
	_queue.clear()
	_dropped.clear()
	_valid_from = _next_id
	_hurry_depth = 0
	_mutex.unlock()


## Одно задание стало ненужным: остальная очередь остаётся.
func drop(id: int) -> void:
	_mutex.lock()
	_dropped[id] = true
	_mutex.unlock()


## Игрок уже сходил: дальше ждать нечего, хватит указанной глубины.
func hurry(min_depth: int) -> void:
	_mutex.lock()
	_hurry_depth = min_depth
	_mutex.unlock()


func _is_stale(id: int) -> bool:
	_mutex.lock()
	var stale: bool = _quit or id < _valid_from or _dropped.has(id)
	_mutex.unlock()
	return stale


func _get_hurry() -> int:
	_mutex.lock()
	var depth: int = _hurry_depth
	_mutex.unlock()
	return depth


func _deliver(result: EngineResult) -> void:
	if result.job_id < _valid_from or _dropped.has(result.job_id):
		return
	if result.finished:
		finished.emit(result)
	else:
		progress.emit(result)


func _apply_status(new_status: EngineStatus) -> void:
	status = new_status
	# Готов к работе мост ровно тогда, когда настоящий Stockfish ответил по UCI.
	ready_for_work = new_status.link == EngineStatus.Link.STOCKFISH
	status_changed.emit(status)


## Пишет строку в журнал диагностики и в консоль: видно, какой путь проверяли и что не так.
func _log_diag(text: String) -> void:
	_mutex.lock()
	diagnostics.append(text)
	if diagnostics.size() > 300:
		diagnostics.remove_at(0)
	_mutex.unlock()
	print("Stockfish: " + text)


## Показывает поломку без приукрашивания. Задания после этого просто умирают: результата нет,
## и никто не придумывает ход за настоящий движок.
func _report_error(note: String, link: EngineStatus.Link) -> void:
	_worker_uses_stockfish = false
	_error_reported = true
	_log_diag(note)
	var broken: EngineStatus = EngineStatus.new()
	broken.link = link
	broken.is_stockfish = status.is_stockfish
	broken.engine_name = status.engine_name if status.engine_name != "" else "Stockfish"
	broken.path = status.path
	broken.pid = status.pid
	broken.note = note
	broken.diagnostics = diagnostics.duplicate()
	_apply_status.call_deferred(broken)


## Поломку заметил контроллер (например, движок вернул недопустимый ход): показываем её честно.
func fail(note: String) -> void:
	cancel_all()
	_report_error(note, EngineStatus.Link.BROKEN)


# --- Рабочий поток ---------------------------------------------------------

func _worker() -> void:
	_open_engine()
	while true:
		_wake.wait()
		_mutex.lock()
		var quitting: bool = _quit
		var job: EngineJob = _queue.pop_front() if not _queue.is_empty() else null
		_mutex.unlock()
		if quitting:
			break
		if job != null and not _is_stale(job.id):
			_execute(job)
	_close_engine()


func _execute(job: EngineJob) -> void:
	var result: EngineResult = null
	if _worker_uses_stockfish:
		result = _run_stockfish(job)
		if result == null and not _is_stale(job.id):
			# Процесс умер посреди работы или не дал ответа: одна попытка поднять его заново.
			var reason: String = _failure_reason
			_close_engine()
			_restarts += 1
			if _restarts <= 1 and _open_engine() and _worker_uses_stockfish:
				result = _run_stockfish(job)
			if result == null and not _is_stale(job.id) and not _error_reported:
				_report_error("Stockfish не выполнил задание%s." % (": " + reason if reason != "" else ""), EngineStatus.Link.BROKEN)
	if result == null or _is_stale(job.id):
		# Подделок не делаем: без настоящего Stockfish результата просто нет.
		return
	if job.kind == EngineJob.Kind.ANALYSIS:
		_mutex.lock()
		_hurry_depth = 0
		_mutex.unlock()
	result.finished = true
	_deliver.call_deferred(result)


## Ищет файл по всем кандидатам (каждый путь пишется в журнал), запускает и здоровается по UCI.
## true — настоящий Stockfish на связи и готов к заданиям.
func _open_engine() -> bool:
	_failure_reason = ""
	var candidates: PackedStringArray = candidate_paths(_custom_path)
	var path: String = ""
	for candidate: String in candidates:
		var exists: bool = FileAccess.file_exists(candidate)
		_log_diag("путь %s: %s" % [candidate, "найден" if exists else "файла нет"])
		if exists and path == "":
			path = candidate
	if path == "":
		_report_error("stockfish.exe не найден ни по одному из проверенных путей. Без настоящего файла игра не работает: запасного движка больше нет.", EngineStatus.Link.MISSING)
		return false
	var opened: Dictionary = OS.execute_with_pipe(path, PackedStringArray(), false)
	if opened.is_empty():
		_report_error("Файл %s найден, но OS.execute_with_pipe не открыл pipe: процесс не запустился." % path, EngineStatus.Link.BROKEN)
		return false
	_pipe = opened["stdio"]
	_err_pipe = opened["stderr"]
	_pid = opened["pid"]
	_log_diag("процесс запущен: %s, PID %d" % [path, _pid])
	_rx.clear()
	_rx_lines.clear()
	_sent_options.clear()
	_startup_commands.clear()
	var found: EngineStatus = _handshake(path)
	if found == null:
		var pid: int = _pid
		var reason: String = _failure_reason
		_close_engine()
		_report_error("Файл %s запустился (PID %d), но протокол UCI не состоялся: %s" % [path, pid, reason], EngineStatus.Link.BROKEN)
		return false
	_worker_uses_stockfish = true
	_error_reported = false
	_apply_status.call_deferred(found)
	return true


func _handshake(path: String) -> EngineStatus:
	var info: EngineStatus = EngineStatus.new()
	info.is_stockfish = true
	info.link = EngineStatus.Link.STOCKFISH
	info.path = path
	info.engine_name = path.get_file()
	info.pid = _pid
	_send("uci")
	var deadline: int = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MS
	var last_lines: PackedStringArray = PackedStringArray()
	while true:
		var line: String = _read_line(deadline)
		if line == "":
			_failure_reason = "не пришёл uciok за %d мс; последние строки движка: %s" % [
				HANDSHAKE_TIMEOUT_MS, " | ".join(last_lines) if not last_lines.is_empty() else "(пусто)"]
			return null
		last_lines.append(line)
		if last_lines.size() > 4:
			last_lines.remove_at(0)
		if line.begins_with("id name "):
			info.engine_name = line.trim_prefix("id name ").strip_edges()
		elif line == "uciok":
			break
	# Сила, таблица и потоки выставляются один раз и больше не меняются до выхода из игры.
	_set_option("Threads", str(THREADS))
	_set_option("Hash", str(HASH_MB))
	_set_option("MultiPV", str(LINES))
	_set_option("UCI_LimitStrength", "true")
	_set_option("UCI_Elo", str(FIXED_ELO))
	info.elo = FIXED_ELO
	_send("ucinewgame")
	_send("isready")
	deadline = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MS
	while true:
		var line: String = _read_line(deadline)
		if line == "":
			_failure_reason = "не пришёл readyok за %d мс после команд запуска" % HANDSHAKE_TIMEOUT_MS
			return null
		if line == "readyok":
			info.startup_commands = _startup_commands.duplicate()
			info.diagnostics = diagnostics.duplicate()
			return info
	return null


func _set_option(option_name: String, value: String) -> void:
	if _sent_options.get(option_name, "") == value:
		return
	_sent_options[option_name] = value
	_send("setoption name %s value %s" % [option_name, value])


func _run_stockfish(job: EngineJob) -> EngineResult:
	# Шире трёх линий смотрит только охота на зевок, сила при этом та же.
	_set_option("MultiPV", str(job.multipv))
	var position: String = "position fen " + job.base_fen
	if not job.moves.is_empty():
		position += " moves " + " ".join(job.moves)
	_send(position)
	# Ответ соперника — по времени, разбор хода ученика — по глубине, просмотр охоты — и то и другое.
	var go: String = ""
	match job.kind:
		EngineJob.Kind.REPLY:
			go = "go movetime %d" % REPLY_TIME_MS  # ровно: go movetime 900
		EngineJob.Kind.MISTAKE:
			go = "go depth %d movetime %d" % [job.depth, job.movetime_ms]
		_:
			go = "go depth %d" % job.depth  # разбор хода ученика: go depth 14 (job.depth задаёт контроллер)
	_send(go)

	var result: EngineResult = EngineResult.new()
	result.job_id = job.id
	result.kind = job.kind
	result.from_stockfish = true
	var by_rank: Dictionary[int, EngineLine] = {}
	var stop_sent: bool = false
	var budget_ms: int = SEARCH_TIMEOUT_MS
	if job.kind == EngineJob.Kind.MISTAKE or job.kind == EngineJob.Kind.REPLY:
		budget_ms = job.movetime_ms + 15_000
	var deadline: int = Time.get_ticks_msec() + budget_ms
	while true:
		if not stop_sent:
			var hurry_depth: int = _get_hurry() if job.kind == EngineJob.Kind.ANALYSIS else 0
			if _is_stale(job.id) or hurry_depth > 0 and result.depth >= hurry_depth:
				_send("stop")
				stop_sent = true
		if not _pump():
			_failure_reason = "процесс Stockfish завершился во время поиска (последняя глубина %d)" % result.depth
			return null
		if _rx_lines.is_empty():
			if Time.get_ticks_msec() > deadline:
				_failure_reason = "не пришёл bestmove за отведённое время (последняя глубина %d)" % result.depth
				return null
			OS.delay_msec(POLL_DELAY_MS)
			continue
		var line: String = _rx_lines[0]
		_rx_lines.remove_at(0)
		if line.begins_with("info ") and line.contains(" pv ") and not line.contains("bound"):
			var rank: int = _parse_info(line, by_rank)
			var parsed: EngineLine = by_rank[rank]
			status.depth = parsed.depth
			if rank == 1:
				status.score_text = EngineLine.format_score(parsed.score())
			if rank == job.multipv or rank == by_rank.size():
				var complete: Array[EngineLine] = _sorted_lines(by_rank)
				# Прерванный на полпути проход смешивает глубины, его оценкам верить нельзя.
				var same_depth: bool = complete[0].depth == complete[-1].depth
				if not stop_sent and (same_depth or result.lines.is_empty()) and complete.size() >= mini(job.multipv, maxi(result.lines.size(), 1)):
					result.lines = complete
					result.depth = complete[0].depth
					if rank == job.multipv and job.kind == EngineJob.Kind.ANALYSIS:
						_deliver.call_deferred(_snapshot(result))
		elif line.begins_with("bestmove"):
			status.last_bestmove = line
			var words: PackedStringArray = line.split(" ", false)
			result.best_move = words[1] if words.size() > 1 and words[1] != "(none)" else ""
			if result.best_move == "" and job.kind == EngineJob.Kind.REPLY:
				_failure_reason = "пустой bestmove в живой позиции: «%s»" % line
				return null
			break
	return result


func _snapshot(result: EngineResult) -> EngineResult:
	var copy: EngineResult = EngineResult.new()
	copy.job_id = result.job_id
	copy.kind = result.kind
	copy.lines = result.lines.duplicate()
	copy.depth = result.depth
	copy.from_stockfish = result.from_stockfish
	return copy


func _sorted_lines(by_rank: Dictionary[int, EngineLine]) -> Array[EngineLine]:
	var lines: Array[EngineLine] = []
	var depth: int = by_rank[1].depth if by_rank.has(1) else 0
	for rank: int in range(1, by_rank.size() + 1):
		# Линии с прошлой глубины рядом с новой дают ложный отрыв — берём только ровные.
		if by_rank.has(rank) and by_rank[rank].depth >= depth - 1:
			lines.append(by_rank[rank])
	return lines


## Разбирает «info depth 12 ... multipv 2 score cp 35 ... pv e2e4 ...» и возвращает номер линии.
static func _parse_info(text: String, by_rank: Dictionary[int, EngineLine]) -> int:
	var words: PackedStringArray = text.split(" ", false)
	var line: EngineLine = EngineLine.new()
	var rank: int = 1
	var i: int = 1
	while i < words.size():
		match words[i]:
			"depth":
				line.depth = words[i + 1].to_int()
				i += 1
			"multipv":
				rank = words[i + 1].to_int()
				i += 1
			"score":
				if words[i + 1] == "mate":
					line.mate = words[i + 2].to_int()
				else:
					line.cp = words[i + 2].to_int()
				i += 2
			"pv":
				line.pv = words.slice(i + 1)
				break
		i += 1
	by_rank[rank] = line
	return rank


# --- Обмен с процессом -----------------------------------------------------

func _send(command: String) -> void:
	if _pipe == null:
		return
	if not _worker_uses_stockfish:
		_startup_commands.append(command)
	_pipe.store_string(command + "\n")
	_pipe.flush()


## Забирает из канала всё накопившееся. false — процесс завершился.
func _pump() -> bool:
	if _pipe == null or not OS.is_process_running(_pid):
		return false
	var waiting: int = _pipe.get_length()
	if waiting > 0:
		_rx.append_array(_pipe.get_buffer(waiting))
		var cut: int = _rx.rfind(10)
		if cut >= 0:
			var text: String = _rx.slice(0, cut + 1).get_string_from_ascii()
			_rx = _rx.slice(cut + 1)
			for line: String in text.split("\n", false):
				var clean: String = line.strip_edges()
				if clean != "":
					_rx_lines.append(clean)
	var errors: int = _err_pipe.get_length()
	if errors > 0:
		_err_pipe.get_buffer(errors)
	return true


## Ждёт строку до срока. Пустая строка — срок вышел, процесс умер или игра закрывается.
func _read_line(deadline_ms: int) -> String:
	while _rx_lines.is_empty():
		_mutex.lock()
		var quitting: bool = _quit
		_mutex.unlock()
		if quitting or Time.get_ticks_msec() > deadline_ms or not _pump():
			return ""
		if _rx_lines.is_empty():
			OS.delay_msec(POLL_DELAY_MS)
	var line: String = _rx_lines[0]
	_rx_lines.remove_at(0)
	return line


func _close_engine() -> void:
	_worker_uses_stockfish = false
	status.pid = 0
	if _pid > 0 and OS.is_process_running(_pid):
		_send("stop")
		_send("quit")
		var deadline: int = Time.get_ticks_msec() + EXIT_GRACE_MS
		while OS.is_process_running(_pid) and Time.get_ticks_msec() < deadline:
			OS.delay_msec(5)
		if OS.is_process_running(_pid):
			OS.kill(_pid)
	if _pipe != null:
		_pipe.close()
	if _err_pipe != null:
		_err_pipe.close()
	_pipe = null
	_err_pipe = null
	_pid = -1


# --- Поиск исполняемого файла ----------------------------------------------

## Все пути, где может лежать настоящий Stockfish, по порядку проверки: сначала заданный вручную,
## потом папки из search_folders() (res://bin, скачанный, корень, папка с игрой и её bin).
## В каждой папке — точное имя и любой файл stockfish*.exe.
static func candidate_paths(custom_path: String = "") -> PackedStringArray:
	var candidates: PackedStringArray = PackedStringArray()
	if custom_path != "":
		candidates.append(custom_path)
	var windows: bool = OS.get_name() == "Windows"
	var exe_names: PackedStringArray = PackedStringArray(["stockfish.exe"]) \
			if windows else PackedStringArray(["stockfish", "stockfish.exe"])
	for folder: String in search_folders():
		for exe_name: String in exe_names:
			var candidate: String = folder.path_join(exe_name).simplify_path()
			if not candidates.has(candidate):
				candidates.append(candidate)
		# Любой .exe внутри папки — на случай stockfish-windows-x86-64-avx2.exe и подобных имён.
		if not DirAccess.dir_exists_absolute(folder):
			continue
		var files: PackedStringArray = DirAccess.get_files_at(folder)
		files.sort()
		for file: String in files:
			if file.begins_with("stockfish") and (file.ends_with(".exe") or file.get_extension() == ""):
				var found_file: String = folder.path_join(file).simplify_path()
				if not candidates.has(found_file):
					candidates.append(found_file)
		# И вообще любой .exe в папке — вдруг файл назвали совсем иначе.
		for file: String in files:
			if file.ends_with(".exe"):
				var any_exe: String = folder.path_join(file).simplify_path()
				if not candidates.has(any_exe):
					candidates.append(any_exe)
	return candidates


## Первый существующий путь из candidate_paths. "" — не найден нигде.
static func find_engine(custom_path: String = "") -> String:
	for candidate: String in candidate_paths(custom_path):
		if FileAccess.file_exists(candidate):
			return candidate
	return ""


static func search_folders() -> PackedStringArray:
	var folders: PackedStringArray = PackedStringArray()
	if OS.has_feature("editor") or not OS.has_feature("template"):
		folders.append(ProjectSettings.globalize_path("res://bin"))
	folders.append(ProjectSettings.globalize_path(StockfishInstaller.FOLDER))
	if OS.has_feature("editor") or not OS.has_feature("template"):
		folders.append(ProjectSettings.globalize_path("res://"))
		folders.append(ProjectSettings.globalize_path("res://").path_join(".."))
	var game_dir: String = OS.get_executable_path().get_base_dir()
	folders.append(game_dir.path_join("bin"))
	folders.append(game_dir)
	return folders

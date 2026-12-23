class_name StockfishBridge
extends Node
## Мост к Stockfish: отдельный поток Thread, настоящий процесс через OS.execute_with_pipe, протокол UCI.
## Если исполняемого файла нет или он не отвечает, тот же поток считает резервным движком SimpleEngine.
##
## Канал открывается неблокирующим: поток сам пишет и сам читает, поэтому отмена поиска
## и выход из игры не могут повиснуть на чтении от зависшего процесса.

signal status_changed(status: EngineStatus)
## Промежуточный результат: очередная глубина готова.
signal progress(result: EngineResult)
signal finished(result: EngineResult)

const COACH_ELO: int = 3000
const HANDSHAKE_TIMEOUT_MS: int = 15_000
const POLL_DELAY_MS: int = 2
const EXIT_GRACE_MS: int = 400
const MAX_FALLBACK_ANALYSIS_MS: int = 1400
const SURVEY_DEPTH: int = 12
const SURVEY_TIME_MS: int = 900
const SURVEY_LINES: int = 16

var status: EngineStatus = EngineStatus.new()
var ready_for_work: bool = false

var _thread: Thread
var _mutex: Mutex = Mutex.new()
var _wake: Semaphore = Semaphore.new()
var _queue: Array[EngineJob] = []
var _next_id: int = 1
## Задания с номером меньше этого считаются устаревшими.
var _valid_from: int = 1
## Не 0 — текущий анализ можно закончить досрочно, как только достигнута эта глубина.
var _hurry_depth: int = 0
var _quit: bool = false
var _custom_path: String = ""

# Дальше — только для рабочего потока.
var _pipe: FileAccess
var _err_pipe: FileAccess
var _pid: int = -1
var _rx: PackedByteArray = PackedByteArray()
var _rx_lines: PackedStringArray = PackedStringArray()
var _sent_options: Dictionary[String, String] = {}
var _max_elo: int = 0
var _min_elo: int = 1320
var _restarts: int = 0
var _worker_uses_stockfish: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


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
	status = EngineStatus.new()
	status_changed.emit(status)
	start(custom_path)


func _exit_tree() -> void:
	stop()


# --- Вызовы из главного потока --------------------------------------------

func analyse(base_fen: String, moves: PackedStringArray, kind: EngineJob.Kind = EngineJob.Kind.ANALYSIS,
		depth: int = 18, movetime_ms: int = 1600, multipv: int = 3) -> int:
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


## time_limit_ms — сколько можно думать над ответом, 0 — по уровню силы.
func request_reply(base_fen: String, moves: PackedStringArray, elo: int, time_limit_ms: int = 0) -> int:
	var job: EngineJob = EngineJob.new()
	job.kind = EngineJob.Kind.REPLY
	job.base_fen = base_fen
	job.moves = moves.duplicate()
	job.elo = elo
	job.time_limit_ms = time_limit_ms
	return _push(job)


func _push(job: EngineJob) -> int:
	_mutex.lock()
	job.id = _next_id
	_next_id += 1
	_queue.append(job)
	_mutex.unlock()
	_wake.post()
	return job.id


## Все поставленные ранее задания становятся устаревшими: очередь чистится, идущий поиск прерывается.
func cancel_all() -> void:
	_mutex.lock()
	_queue.clear()
	_valid_from = _next_id
	_hurry_depth = 0
	_mutex.unlock()


## Игрок уже сходил: дальше ждать нечего, хватит указанной глубины.
func hurry(min_depth: int) -> void:
	_mutex.lock()
	_hurry_depth = min_depth
	_mutex.unlock()


func _is_stale(id: int) -> bool:
	_mutex.lock()
	var stale: bool = _quit or id < _valid_from
	_mutex.unlock()
	return stale


func _get_hurry() -> int:
	_mutex.lock()
	var depth: int = _hurry_depth
	_mutex.unlock()
	return depth


func _deliver(result: EngineResult) -> void:
	if result.job_id < _valid_from:
		return
	if result.finished:
		finished.emit(result)
	else:
		progress.emit(result)


func _apply_status(new_status: EngineStatus) -> void:
	status = new_status
	ready_for_work = true
	status_changed.emit(status)


# --- Рабочий поток ---------------------------------------------------------

func _worker() -> void:
	_rng.randomize()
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
			# Процесс умер посреди работы: одна попытка поднять его, дальше — резерв.
			_close_engine()
			_restarts += 1
			if _restarts <= 1:
				_open_engine()
			else:
				_use_fallback("Stockfish дважды аварийно завершился, поэтому анализ ведёт запасной движок.", EngineStatus.Link.BROKEN)
			if _worker_uses_stockfish:
				result = _run_stockfish(job)
	if result == null and not _is_stale(job.id):
		result = _run_fallback(job)
	if result == null or _is_stale(job.id):
		return
	if job.kind == EngineJob.Kind.ANALYSIS:
		_mutex.lock()
		_hurry_depth = 0
		_mutex.unlock()
	result.finished = true
	_deliver.call_deferred(result)


func _open_engine() -> void:
	var path: String = find_engine(_custom_path)
	if path == "":
		_use_fallback("Файл stockfish.exe не найден ни в папке bin, ни среди скачанных." if _custom_path == ""
				else "Файл %s не найден, в папке bin и среди скачанных тоже пусто." % _custom_path, EngineStatus.Link.MISSING)
		return
	var opened: Dictionary = OS.execute_with_pipe(path, PackedStringArray(), false)
	if opened.is_empty():
		_use_fallback("Файл %s найден, но не запускается." % path, EngineStatus.Link.BROKEN)
		return
	_pipe = opened["stdio"]
	_err_pipe = opened["stderr"]
	_pid = opened["pid"]
	_rx.clear()
	_rx_lines.clear()
	_sent_options.clear()
	var found: EngineStatus = _handshake(path)
	if found == null:
		_close_engine()
		_use_fallback("Файл %s запустился, но не ответил по протоколу UCI." % path, EngineStatus.Link.BROKEN)
		return
	_worker_uses_stockfish = true
	_apply_status.call_deferred(found)


func _use_fallback(note: String, link: EngineStatus.Link) -> void:
	_worker_uses_stockfish = false
	var fallback: EngineStatus = EngineStatus.new()
	fallback.engine_name = EngineStatus.BADGE_FALLBACK
	fallback.link = link
	fallback.note = note
	_apply_status.call_deferred(fallback)


func _handshake(path: String) -> EngineStatus:
	var info: EngineStatus = EngineStatus.new()
	info.is_stockfish = true
	info.link = EngineStatus.Link.STOCKFISH
	info.path = path
	info.engine_name = path.get_file()
	_max_elo = 0
	_send("uci")
	var deadline: int = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MS
	while true:
		var line: String = _read_line(deadline)
		if line == "":
			return null
		if line.begins_with("id name "):
			info.engine_name = line.trim_prefix("id name ").strip_edges()
		elif line.begins_with("option name UCI_Elo "):
			var words: PackedStringArray = line.split(" ", false)
			_min_elo = words[words.find("min") + 1].to_int()
			_max_elo = words[words.find("max") + 1].to_int()
		elif line == "uciok":
			break
	# Анализ занимает не все ядра, чтобы интерфейс и система оставались отзывчивыми.
	_set_option("Threads", str(clampi(OS.get_processor_count() / 2, 1, 6)))
	_set_option("Hash", "64")
	_set_option("MultiPV", "3")
	if _max_elo > 0:
		info.elo = mini(COACH_ELO, _max_elo)
		_set_strength(info.elo)
	_send("ucinewgame")
	_send("isready")
	while true:
		var line: String = _read_line(deadline)
		if line == "":
			return null
		if line == "readyok":
			return info
	return null


func _set_strength(elo: int) -> void:
	if _max_elo <= 0:
		return
	_set_option("UCI_LimitStrength", "true")
	_set_option("UCI_Elo", str(clampi(elo, _min_elo, _max_elo)))


func _set_option(option_name: String, value: String) -> void:
	if _sent_options.get(option_name, "") == value:
		return
	_sent_options[option_name] = value
	_send("setoption name %s value %s" % [option_name, value])


func _run_stockfish(job: EngineJob) -> EngineResult:
	var depth: int = job.depth
	var movetime: int = job.movetime_ms
	var multipv: int = job.multipv
	var weakened: bool = false
	if job.kind == EngineJob.Kind.REPLY:
		multipv = 1
		weakened = job.elo < _min_elo or _max_elo <= 0 and job.elo < COACH_ELO
		if weakened:
			# Ниже минимального UCI_Elo Stockfish опускаться не умеет: берём неглубокий
			# анализ нескольких ходов и выбираем среди них с ошибкой, зависящей от уровня.
			multipv = 8
			depth = 6
			movetime = 300
			_set_strength(COACH_ELO)
		else:
			_set_strength(job.elo)
			depth = 18 if job.elo >= 2600 else 14
			movetime = 1500 if job.elo >= 2600 else 500
		if job.time_limit_ms > 0:
			movetime = mini(movetime, job.time_limit_ms)
	else:
		_set_strength(COACH_ELO)
	_set_option("MultiPV", str(multipv))
	var position: String = "position fen " + job.base_fen
	if not job.moves.is_empty():
		position += " moves " + " ".join(job.moves)
	_send(position)
	_send("go depth %d movetime %d" % [depth, movetime])

	var result: EngineResult = EngineResult.new()
	result.job_id = job.id
	result.kind = job.kind
	result.from_stockfish = true
	var by_rank: Dictionary[int, EngineLine] = {}
	var stop_sent: bool = false
	var deadline: int = Time.get_ticks_msec() + movetime + 10_000
	while true:
		if not stop_sent:
			var hurry_depth: int = _get_hurry() if job.kind == EngineJob.Kind.ANALYSIS else 0
			if _is_stale(job.id) or hurry_depth > 0 and result.depth >= hurry_depth:
				_send("stop")
				stop_sent = true
		if not _pump():
			return null
		if _rx_lines.is_empty():
			if Time.get_ticks_msec() > deadline:
				return null
			OS.delay_msec(POLL_DELAY_MS)
			continue
		var line: String = _rx_lines[0]
		_rx_lines.remove_at(0)
		if line.begins_with("info ") and line.contains(" pv ") and not line.contains("bound"):
			var rank: int = _parse_info(line, by_rank)
			if rank == multipv or rank == by_rank.size():
				var complete: Array[EngineLine] = _sorted_lines(by_rank)
				# Прерванный на полпути проход смешивает глубины, его оценкам верить нельзя.
				var same_depth: bool = complete[0].depth == complete[-1].depth
				if not stop_sent and (same_depth or result.lines.is_empty()) and complete.size() >= mini(multipv, maxi(result.lines.size(), 1)):
					result.lines = complete
					result.depth = complete[0].depth
					if rank == multipv and job.kind == EngineJob.Kind.ANALYSIS:
						_deliver.call_deferred(_snapshot(result))
		elif line.begins_with("bestmove"):
			var words: PackedStringArray = line.split(" ", false)
			result.best_move = words[1] if words.size() > 1 and words[1] != "(none)" else ""
			break
	if weakened and not result.lines.is_empty():
		result.best_move = _pick_weakened(result.lines, job.elo)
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


func _run_fallback(job: EngineJob) -> EngineResult:
	var position: ChessRules = ChessRules.new(job.base_fen)
	for uci: String in job.moves:
		position.make_move(position.move_from_uci(uci))
	var result: EngineResult = EngineResult.new()
	result.job_id = job.id
	result.kind = job.kind
	var engine: SimpleEngine = SimpleEngine.new()
	engine.should_stop = func() -> bool:
		if _is_stale(job.id):
			return true
		var hurry_depth: int = _get_hurry() if job.kind == EngineJob.Kind.ANALYSIS else 0
		return hurry_depth > 0 and result.depth >= 3
	var depth: int = 8
	var movetime: int = mini(job.movetime_ms, MAX_FALLBACK_ANALYSIS_MS)
	var multipv: int = job.multipv
	if job.kind == EngineJob.Kind.REPLY:
		movetime = int(remap(float(job.elo), 400.0, 3000.0, 250.0, 1600.0))
		if job.time_limit_ms > 0:
			movetime = mini(movetime, job.time_limit_ms)
		multipv = 6 if job.elo < 1400 else 1
		depth = 2 if job.elo < 900 else (3 if job.elo < 1400 else 8)
	var on_depth: Callable = func(lines: Array[EngineLine], reached: int) -> void:
		result.lines = lines
		result.depth = reached
		if job.kind == EngineJob.Kind.ANALYSIS:
			_deliver.call_deferred(_snapshot(result))
	result.lines = engine.search(position, depth, movetime, multipv, on_depth)
	if result.has_lines():
		result.best_move = result.lines[0].best_move()
		if job.kind == EngineJob.Kind.REPLY and job.elo < 1400:
			result.best_move = _pick_weakened(result.lines, job.elo)
	return result


## Чем ниже уровень, тем чаще выбирается не лучший ход. Это учебное ослабление, а не измеренный рейтинг.
func _pick_weakened(lines: Array[EngineLine], elo: int) -> String:
	var temperature: float = remap(float(clampi(elo, 400, 1400)), 400.0, 1400.0, 260.0, 35.0)
	var best: int = lines[0].score()
	var weights: PackedFloat32Array = PackedFloat32Array()
	for line: EngineLine in lines:
		var loss: float = minf(float(best - line.score()), 2500.0)
		weights.append(exp(-loss / temperature))
	return lines[_rng.rand_weighted(weights)].best_move()


# --- Обмен с процессом -----------------------------------------------------

func _send(command: String) -> void:
	if _pipe != null:
		_pipe.store_string(command + "\n")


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

## Порядок: путь из настроек, res://bin, скачанный в user://stockfish, корень проекта, папка с игрой и её bin.
## "" — не найден.
static func find_engine(custom_path: String = "") -> String:
	if custom_path != "" and FileAccess.file_exists(custom_path):
		return custom_path
	var windows: bool = OS.get_name() == "Windows"
	for folder: String in search_folders():
		var exact: String = folder.path_join("stockfish.exe" if windows else "stockfish")
		if FileAccess.file_exists(exact):
			return exact.simplify_path()
		# Скачанный с сайта файл называется иначе, например stockfish-windows-x86-64-universal.exe.
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for file: String in DirAccess.get_files_at(folder):
			if file.begins_with("stockfish") and (file.ends_with(".exe") if windows else file.get_extension() == ""):
				return folder.path_join(file).simplify_path()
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

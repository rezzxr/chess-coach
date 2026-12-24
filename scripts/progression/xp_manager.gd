class_name XPManager
extends Node
## Опыт, уровни, четыре навыка и список «Мои ошибки». Всё хранится в одном файле user://progress.json.
## Опыт даётся только за учебные действия. Ни за время, ни за деньги его получить нельзя.

signal xp_gained(amount: int, reason: String)
signal level_up(level: int, title: String)
signal changed

const SAVE_PATH: String = "user://progress.json"
const FORMAT_VERSION: int = 1

const XP_BRILLIANT: int = 60
const XP_EXCELLENT: int = 8
const XP_GOOD: int = 4
const XP_BOOK: int = 3
const XP_TAKEBACK: int = 25
const XP_MISTAKE_SOLVED: int = 30
## Охота на зевок: вдвое больше, чем за исправленную ошибку.
const XP_HUNT: int = XP_TAKEBACK * 2
const XP_GAME_REVIEWED: int = 40
## За короткие сданные партии базовый опыт не начисляется.
const MIN_PLIES_FOR_GAME_XP: int = 20
const MAX_MISTAKES: int = 200
## Спокойные позиции из своих партий, которые подмешиваются к ошибкам.
const MAX_QUIET: int = 40

const SKILLS: Array[StringName] = [&"opening", &"tactics", &"position", &"endgame"]
const SKILL_TITLES: Dictionary[StringName, String] = {
	&"opening": "Дебют", &"tactics": "Тактика", &"position": "Позиция", &"endgame": "Эндшпиль"}
const LEVEL_TITLES: Array[String] = ["Новичок", "Любитель", "Игрок кружка", "Третий разряд", "Второй разряд",
		"Первый разряд", "Кандидат", "Мастер кружка", "Мастер", "Спарринг-партнёр rezzxr"]
const SKILL_START: float = 20.0
const SKILL_STEP: float = 0.06

var save_path: String = SAVE_PATH
var xp: int = 0
var streak: int = 0
var best_streak: int = 0
var games_finished: int = 0
var skills: Dictionary[StringName, float] = {}
var skill_found: Dictionary[StringName, int] = {}
var skill_missed: Dictionary[StringName, int] = {}
## Элементы: fen, played, refutation, best, best_line, accepted, category, theme, skill, solved, attempts, date.
## quiet == true — не ошибка, а спокойная позиция из своей же партии: в счёт ошибок она не идёт.
var mistakes: Array[Dictionary] = []
var settings: Dictionary[String, Variant] = {}
var last_load_error: String = ""

var _loaded: bool = false


func _init(path: String = SAVE_PATH) -> void:
	save_path = path
	_reset()


func _ready() -> void:
	if not _loaded:
		load_progress()


func _reset() -> void:
	xp = 0
	streak = 0
	best_streak = 0
	games_finished = 0
	mistakes.clear()
	settings = {
		"pause_on_mistakes": true, "sound": true, "engine_path": "", "attention": true,
		"volume": 0.8, "board_theme": Palette.DEFAULT_THEME, "auto_queen": true, "hunt": false,
		"color": GameSetup.COLOR_WHITE, "time": GameSetup.TIME_NONE, "blitz_time": "3+2"}
	for skill: StringName in SKILLS:
		skills[skill] = SKILL_START
		skill_found[skill] = 0
		skill_missed[skill] = 0


# --- Уровни ----------------------------------------------------------------

## Сколько опыта всего нужно, чтобы получить уровень: 0, 100, 250, 450, 700...
static func xp_for_level(target: int) -> int:
	return 25 * (target - 1) * (target + 2)


func level() -> int:
	var current: int = 1
	while xp >= xp_for_level(current + 1):
		current += 1
	return current


func level_title(for_level: int = 0) -> String:
	var number: int = for_level if for_level > 0 else level()
	return LEVEL_TITLES[mini((number - 1) / 2, LEVEL_TITLES.size() - 1)]


## Доля пути к следующему уровню, 0..1.
func level_progress() -> float:
	var current: int = level()
	var from: int = xp_for_level(current)
	return float(xp - from) / float(xp_for_level(current + 1) - from)


static func streak_multiplier(length: int) -> float:
	return minf(1.0 + 0.1 * float(maxi(length - 2, 0)), 2.0)


# --- Начисление ------------------------------------------------------------

func _gain(amount: int, reason: String) -> int:
	var before: int = level()
	xp += amount
	xp_gained.emit(amount, reason)
	if level() > before:
		level_up.emit(level(), level_title())
	return amount


## Опыт и навыки за ход ученика. replayed — ход сделан после «Переиграть»: повторно за него не платим.
func register_move(review: MoveReview, replayed: bool = false) -> int:
	_update_skills(review)
	if review.is_bad():
		# Неточность серию не рвёт, но и не продлевает.
		if review.is_serious():
			streak = 0
		_commit()
		return 0
	streak += 1
	best_streak = maxi(best_streak, streak)
	var base: int = 0
	var reason: String = RezzxrCoach.TITLES[review.category]
	match review.category:
		RezzxrCoach.Category.BRILLIANT:
			base = XP_BRILLIANT
		RezzxrCoach.Category.EXCELLENT:
			base = XP_EXCELLENT
		RezzxrCoach.Category.GOOD:
			base = XP_GOOD
		RezzxrCoach.Category.BOOK:
			base = XP_BOOK
	if replayed:
		_commit()
		return 0
	var multiplier: float = streak_multiplier(streak)
	if multiplier > 1.0:
		reason += ", серия %d" % streak
	var gained: int = _gain(roundi(float(base) * multiplier), reason)
	_commit()
	return gained


## Исправление ошибки. Опыт — только за первую попытку без показанного ответа.
func register_takeback(success: bool, first_try: bool, answer_shown: bool) -> int:
	if not success or not first_try or answer_shown:
		return 0
	var gained: int = _gain(XP_TAKEBACK, "Ошибка исправлена с первой попытки")
	_commit()
	return gained


## Наказал нарочную ошибку rezzxr. Платим только за ответ, сделанный до конца отсчёта.
func register_hunt(success: bool, in_time: bool) -> int:
	if not success or not in_time:
		return 0
	var gained: int = _gain(XP_HUNT, "Зевок пойман вовремя")
	_shift_skill(Insight.TACTICS, true, 1.0)
	_commit()
	return gained


func register_game_reviewed(plies: int) -> int:
	games_finished += 1
	var gained: int = _gain(XP_GAME_REVIEWED, "Партия разобрана") if plies >= MIN_PLIES_FOR_GAME_XP else 0
	_commit()
	return gained


func _update_skills(review: MoveReview) -> void:
	var seen: Array[StringName] = []
	if review.is_bad():
		var theme: Insight = RezzxrCoach.main_theme(review)
		var skill: StringName = theme.skill if theme != null else Insight.TACTICS
		_shift_skill(skill, false, 1.0 if review.is_serious() else 0.5)
		return
	for insight: Insight in review.insights:
		if insight.good and insight.weight >= 2.8 and not seen.has(insight.skill):
			seen.append(insight.skill)
			_shift_skill(insight.skill, true, 1.5 if review.category == RezzxrCoach.Category.BRILLIANT else 1.0)


## Шкала 0..100: чем выше навык, тем труднее расти и больнее ошибаться.
func _shift_skill(skill: StringName, found: bool, power: float) -> void:
	var value: float = skills[skill]
	if found:
		skill_found[skill] += 1
		value += (100.0 - value) * SKILL_STEP * power * 0.5
	else:
		skill_missed[skill] += 1
		value -= value * SKILL_STEP * power
	skills[skill] = clampf(value, 0.0, 100.0)


# --- Мои ошибки ------------------------------------------------------------

## Сохраняет позицию для повторного решения. Одна и та же позиция дважды не попадает.
func add_mistake(review: MoveReview) -> bool:
	if review.best_uci == "" or not review.is_serious():
		return false
	for known: Dictionary in mistakes:
		if known["fen"] == review.before_fen:
			return false
	var theme: Insight = RezzxrCoach.main_theme(review)
	mistakes.push_front({
		"fen": review.before_fen,
		"played": review.uci,
		"refutation": Array(review.reply_line),
		"best": review.best_uci,
		"best_line": Array(review.best_line),
		"accepted": Array(review.accepted),
		"category": int(review.category),
		"theme": theme.title if theme != null else "Расчёт вариантов",
		"skill": String(theme.skill) if theme != null else "tactics",
		"score_after": review.score_after,
		"solved": false,
		"attempts": 0,
		"date": Time.get_date_string_from_system(),
	})
	_trim(false, MAX_MISTAKES)
	_commit()
	return true


## Спокойная позиция своей партии. Хороших ходов здесь несколько, и ни один не бросается в глаза.
func add_quiet(review: MoveReview) -> bool:
	if review.best_uci == "":
		return false
	for known: Dictionary in mistakes:
		if known["fen"] == review.before_fen:
			return false
	mistakes.push_front({
		"fen": review.before_fen, "played": review.uci, "best": review.best_uci, "best_line": Array(review.best_line),
		"accepted": Array(review.accepted), "category": int(review.category), "skill": "position",
		"solved": false, "attempts": 0, "date": Time.get_date_string_from_system(), "quiet": true})
	_trim(true, MAX_QUIET)
	_commit()
	return true


## Оставляет самые новые записи одного вида.
func _trim(quiet: bool, limit: int) -> void:
	var seen: int = 0
	for i: int in range(mistakes.size()):
		if is_quiet(i):
			seen += 1 if quiet else 0
		else:
			seen += 0 if quiet else 1
		if seen > limit:
			mistakes.remove_at(i)
			return


func is_quiet(index: int) -> bool:
	return mistakes[index].get("quiet", false) == true


func open_mistakes() -> int:
	var count: int = 0
	for i: int in mistakes.size():
		if mistakes[i]["solved"] == false and not is_quiet(i):
			count += 1
	return count


func total_mistakes() -> int:
	var count: int = 0
	for i: int in mistakes.size():
		count += 0 if is_quiet(i) else 1
	return count


## Порядок решения: нерешённые ошибки вперемешку со спокойными позициями, которых не больше, чем ошибок.
## Перемешивание постоянное, по самой позиции, поэтому список не прыгает и не выдаёт, где что.
func training_order() -> PackedInt32Array:
	var order: Array[int] = []
	var quiet_left: int = open_mistakes()
	for i: int in mistakes.size():
		if mistakes[i]["solved"] == true:
			continue
		if is_quiet(i):
			if quiet_left <= 0:
				continue
			quiet_left -= 1
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return hash(mistakes[a]["fen"]) < hash(mistakes[b]["fen"]))
	return PackedInt32Array(order)


## Следующая позиция после index, или -1, когда ошибок не осталось.
func next_training(index: int) -> int:
	var order: PackedInt32Array = training_order()
	if order.is_empty():
		return -1
	var here: int = hash(mistakes[index]["fen"]) if index >= 0 and index < mistakes.size() else -1
	for candidate: int in order:
		if hash(mistakes[candidate]["fen"]) > here and candidate != index:
			return candidate
	return order[0] if order[0] != index else -1


## Возвращает начисленный опыт. Повторное решение уже решённой позиции опыта не даёт.
func register_mistake_attempt(index: int, solved: bool, answer_shown: bool) -> int:
	var item: Dictionary = mistakes[index]
	var attempts: int = item["attempts"]
	item["attempts"] = attempts + 1
	var gained: int = 0
	if solved and is_quiet(index):
		# Спокойная позиция нужна для честной тренировки, опыта за неё нет.
		item["solved"] = true
	elif solved and item["solved"] == false and not answer_shown:
		item["solved"] = true
		var skill: StringName = StringName(str(item["skill"]))
		_shift_skill(skill, true, 1.0)
		gained = _gain(XP_MISTAKE_SOLVED, "Своя ошибка решена")
	_commit()
	return gained


func remove_mistake(index: int) -> void:
	mistakes.remove_at(index)
	_commit()


# --- Файл ------------------------------------------------------------------

func set_setting(key: String, value: Variant) -> void:
	settings[key] = value
	_commit()


func _commit() -> void:
	save_progress()
	changed.emit()


func save_progress() -> bool:
	var data: Dictionary = {
		"version": FORMAT_VERSION, "xp": xp, "streak": streak, "best_streak": best_streak,
		"games_finished": games_finished, "skills": _plain(skills), "skill_found": _plain(skill_found),
		"skill_missed": _plain(skill_missed), "mistakes": mistakes, "settings": settings}
	# Сначала временный файл: обрыв записи не уничтожит прежний прогресс.
	var temp_path: String = save_path + ".tmp"
	var file: FileAccess = FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_error("Не удалось сохранить прогресс: %s" % error_string(FileAccess.get_open_error()))
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return DirAccess.rename_absolute(temp_path, save_path) == OK


static func _plain(source: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for key: StringName in source:
		result[String(key)] = source[key]
	return result


func load_progress() -> bool:
	_loaded = true
	_reset()
	last_load_error = ""
	if not FileAccess.file_exists(save_path):
		return false
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(save_path)) != OK or not json.data is Dictionary:
		# Повреждённый файл не затираем: откладываем копию и начинаем заново.
		DirAccess.rename_absolute(save_path, save_path + ".broken")
		last_load_error = "Файл прогресса повреждён, копия сохранена рядом: %s.broken" % save_path.get_file()
		return false
	var data: Dictionary = json.data
	xp = maxi(int(data.get("xp", 0)), 0)
	streak = maxi(int(data.get("streak", 0)), 0)
	best_streak = maxi(int(data.get("best_streak", 0)), streak)
	games_finished = maxi(int(data.get("games_finished", 0)), 0)
	for skill: StringName in SKILLS:
		skills[skill] = clampf(float(_section(data, "skills").get(String(skill), SKILL_START)), 0.0, 100.0)
		skill_found[skill] = int(_section(data, "skill_found").get(String(skill), 0))
		skill_missed[skill] = int(_section(data, "skill_missed").get(String(skill), 0))
	for key: Variant in _section(data, "settings"):
		# Ключи прежних версий (например, выбор силы соперника) не переносим.
		if settings.has(str(key)):
			settings[str(key)] = _section(data, "settings")[key]
	var raw_list: Variant = data.get("mistakes", [])
	if raw_list is Array:
		for raw: Variant in raw_list:
			if raw is Dictionary and raw.has_all(["fen", "best", "accepted", "solved", "attempts", "category", "skill"]):
				var item: Dictionary = raw
				item["attempts"] = int(item["attempts"])
				item["category"] = int(item["category"])
				mistakes.append(item)
	changed.emit()
	return true


static func _section(data: Dictionary, key: String) -> Dictionary:
	var value: Variant = data.get(key, {})
	return value if value is Dictionary else {}

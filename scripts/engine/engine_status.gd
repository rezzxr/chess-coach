class_name EngineStatus
extends RefCounted
## Что именно сейчас считает варианты. Если настоящего Stockfish нет, честно говорим об ошибке:
## запасного движка в игре больше нет, и подставного хода он не выдаст.

enum Link { CONNECTING, STOCKFISH, MISSING, BROKEN }

const BADGE_STOCKFISH: String = "rezzxr · Stockfish %d Elo"
const BADGE_UNLIMITED: String = "rezzxr · Stockfish без ограничения силы"
const BADGE_MISSING: String = "rezzxr · Stockfish не найден"
const BADGE_BROKEN: String = "rezzxr · Stockfish не отвечает"
const BADGE_CONNECTING: String = "rezzxr · подключаю движок…"

var link: Link = Link.CONNECTING
var is_stockfish: bool = false
var engine_name: String = ""
## Выставленный UCI_Elo.
var elo: int = 0
var path: String = ""
var note: String = ""
## Команды, которые движок получил при запуске, по порядку.
var startup_commands: PackedStringArray = PackedStringArray()
## Живая телеметрия процесса. Её пишет рабочий поток моста, интерфейс только читает.
var pid: int = 0
var depth: int = 0
## Оценка первой линии в пешках, например «+0.4».
var score_text: String = ""
## Последняя сырая строка bestmove от движка целиком.
var last_bestmove: String = ""
## Журнал диагностики: каждый проверенный путь и каждая поломка по порядку.
var diagnostics: PackedStringArray = PackedStringArray()


## Одна строка телеметрии для угла экрана: имя из id name, PID, глубина, оценка и сырой bestmove.
func telemetry() -> String:
	match link:
		Link.CONNECTING:
			return "Stockfish: подключаю процесс…"
		Link.STOCKFISH:
			return "%s · PID %d · глубина %d · оценка %s · %s" % [
				engine_name, pid, depth, score_text if score_text != "" else "—",
				last_bestmove if last_bestmove != "" else "bestmove ещё не было"]
		Link.MISSING:
			return "Stockfish: файл не найден ни по одному пути — см. красную плашку"
		Link.BROKEN:
			return "%s не отвечает (PID %d). Причина: %s" % [engine_name, pid, note]
	return ""


## Короткий значок для меню и строки соперника.
func badge() -> String:
	match link:
		Link.STOCKFISH:
			return BADGE_STOCKFISH % elo if elo > 0 else BADGE_UNLIMITED
		Link.MISSING:
			return BADGE_MISSING
		Link.BROKEN:
			return BADGE_BROKEN
	return BADGE_CONNECTING


func badge_color() -> Color:
	match link:
		Link.STOCKFISH:
			return Palette.IDEA if elo > 0 else Palette.NOTE
		Link.MISSING, Link.BROKEN:
			return Palette.THREAT
	return Palette.MUTED


## Предупреждение, которое нельзя прятать в подсказку. "" — всё в порядке.
func warning() -> String:
	match link:
		Link.STOCKFISH:
			return "" if elo > 0 else "Эта сборка Stockfish не умеет играть ровно на %d Elo. Поставь официальную версию." % StockfishBridge.FIXED_ELO
		Link.MISSING:
			return "Настоящий Stockfish (stockfish.exe) не найден ни по одному из путей, а запасного движка в игре больше нет. Положи stockfish.exe в папку bin или скачай его кнопкой ниже: настоящие %d Elo появятся только с настоящим файлом." % StockfishBridge.FIXED_ELO
		Link.BROKEN:
			return "Stockfish не отвечает. Причина: %s\nНажми «Перезапустить движок» на красной плашке; если файл битый, скачай его заново." % (note if note != "" else "неизвестна")
	return ""


func details() -> String:
	if link == Link.CONNECTING:
		return ""
	var lines: PackedStringArray = PackedStringArray([engine_name, path])
	if link == Link.STOCKFISH:
		if elo > 0:
			lines.append("Выставлена сила %d Elo. PID %d, последняя глубина %d, оценка %s, последний ответ: %s" % [
				elo, pid, depth, score_text, last_bestmove])
		var sent: PackedStringArray = PackedStringArray()
		for command: String in startup_commands:
			if command.begins_with("setoption"):
				sent.append(command)
		lines.append("При запуске отправлено:")
		lines.append_array(sent)
		return "\n".join(lines)
	lines.append(note)
	for entry: String in diagnostics:
		lines.append(entry)
	return "\n".join(lines)

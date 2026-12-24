class_name EngineStatus
extends RefCounted
## Что именно сейчас считает варианты. Интерфейс показывает это без приукрашивания.

enum Link { CONNECTING, STOCKFISH, MISSING, BROKEN }

const BADGE_STOCKFISH: String = "rezzxr · Stockfish %d Elo"
const BADGE_UNLIMITED: String = "rezzxr · Stockfish без ограничения силы"
const BADGE_FALLBACK: String = "rezzxr · резервный перебор"
const BADGE_BROKEN: String = "rezzxr · Stockfish не отвечает"
const BADGE_CONNECTING: String = "rezzxr · подключаю движок…"

var link: Link = Link.CONNECTING
var is_stockfish: bool = false
var engine_name: String = ""
## Выставленный UCI_Elo. 0 — эта сборка не умеет играть на 2500 Elo или это резерв.
var elo: int = 0
var path: String = ""
var note: String = ""
## Команды, которые движок получил при запуске, по порядку.
var startup_commands: PackedStringArray = PackedStringArray()


## Короткий значок для меню и строки соперника.
func badge() -> String:
	match link:
		Link.STOCKFISH:
			return BADGE_STOCKFISH % elo if elo > 0 else BADGE_UNLIMITED
		Link.MISSING:
			return BADGE_FALLBACK
		Link.BROKEN:
			return BADGE_BROKEN
	return BADGE_CONNECTING


func badge_color() -> Color:
	match link:
		Link.STOCKFISH:
			return Palette.IDEA if elo > 0 else Palette.NOTE
		Link.MISSING:
			return Palette.NOTE
		Link.BROKEN:
			return Palette.THREAT
	return Palette.MUTED


## Предупреждение, которое нельзя прятать в подсказку. "" — всё в порядке.
func warning() -> String:
	match link:
		Link.STOCKFISH:
			return "" if elo > 0 else "Эта сборка Stockfish не умеет играть ровно на %d Elo. Поставь официальную версию." % StockfishBridge.FIXED_ELO
		Link.MISSING:
			return "Работает резервный перебор. Настоящие %d Elo без stockfish.exe недоступны." % StockfishBridge.FIXED_ELO
		Link.BROKEN:
			return "Файл Stockfish не работает, поэтому включён резервный перебор. Настоящих %d Elo сейчас нет." % StockfishBridge.FIXED_ELO
	return ""


func details() -> String:
	if is_stockfish:
		var sent: PackedStringArray = PackedStringArray()
		for command: String in startup_commands:
			if command.begins_with("setoption"):
				sent.append(command)
		return "%s\n%s\nПри запуске отправлено:\n%s" % [engine_name, path, "\n".join(sent)]
	if link == Link.CONNECTING:
		return ""
	return "%s\nВстроенный перебор видит на 3–5 полуходов вперёд: тонкие ошибки и длинную тактику он пропускает." % note

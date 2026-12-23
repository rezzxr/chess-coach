class_name EngineStatus
extends RefCounted
## Что именно сейчас считает варианты. Интерфейс показывает это без приукрашивания.

enum Link { CONNECTING, STOCKFISH, MISSING, BROKEN }

const BADGE_STOCKFISH: String = "Stockfish UCI (до 3000 Elo)"
const BADGE_STOCKFISH_PLAIN: String = "Stockfish UCI (полная сила)"
const BADGE_FALLBACK: String = "Резервный движок"
const BADGE_BROKEN: String = "Stockfish не отвечает"
const BADGE_CONNECTING: String = "Подключаю движок…"

var link: Link = Link.CONNECTING
var is_stockfish: bool = false
var engine_name: String = ""
## Реально выставленный UCI_Elo. 0 — движок не умеет ограничивать силу или это резерв.
var elo: int = 0
var path: String = ""
var note: String = ""


## Короткий значок. Жёлтый «Резервный движок» значит одно: файла программы нет.
func badge() -> String:
	match link:
		Link.STOCKFISH:
			return BADGE_STOCKFISH if elo > 0 else BADGE_STOCKFISH_PLAIN
		Link.MISSING:
			return BADGE_FALLBACK
		Link.BROKEN:
			return BADGE_BROKEN
	return BADGE_CONNECTING


func badge_color() -> Color:
	match link:
		Link.STOCKFISH:
			return Palette.IDEA
		Link.MISSING:
			return Palette.NOTE
		Link.BROKEN:
			return Palette.THREAT
	return Palette.MUTED


func headline() -> String:
	if is_stockfish:
		return "%s · %s" % [engine_name, "сила %d Elo" % elo if elo > 0 else "полная сила"]
	return "Резервный движок · это не Stockfish"


func details() -> String:
	if is_stockfish:
		return "Анализ ведёт настоящий Stockfish: %s" % path
	if link == Link.CONNECTING:
		return ""
	return "%s\nСчитает встроенный перебор на GDScript на глубину 3–5 полуходов. До 3000 Elo ему далеко: тонкие ошибки и длинную тактику он пропускает." % note

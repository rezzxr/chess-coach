class_name EngineStatus
extends RefCounted
## Что именно сейчас считает варианты. Интерфейс показывает это без приукрашивания.

var is_stockfish: bool = false
var engine_name: String = ""
## Реально выставленный UCI_Elo. 0 — движок не умеет ограничивать силу или это резерв.
var elo: int = 0
var path: String = ""
var note: String = ""


func headline() -> String:
	if is_stockfish:
		return "%s · %s" % [engine_name, "сила %d Elo" % elo if elo > 0 else "полная сила"]
	return "Резервный движок · это не Stockfish"


func details() -> String:
	if is_stockfish:
		return "Анализ ведёт настоящий Stockfish: %s" % path
	return "%s\nСчитает встроенный перебор на GDScript на глубину 3–5 полуходов. До 3000 Elo ему далеко: тонкие ошибки и длинную тактику он пропускает." % note

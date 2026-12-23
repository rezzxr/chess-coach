class_name GameSetup
extends RefCounted
## Что выбрано в меню: режим, цвет, часы и стартовая позиция. Меню заполняет, экран партии читает.

enum Mode { FREE, BLITZ, MISTAKES }

const TIME_NONE: String = "none"
const TIME_TITLES: Dictionary[String, String] = {
	TIME_NONE: "Без часов", "3+2": "3+2", "5+0": "5+0", "10+0": "10+0"}
const COLOR_WHITE: String = "white"
const COLOR_BLACK: String = "black"
const COLOR_RANDOM: String = "random"

var mode: Mode = Mode.FREE
var hero: int = ChessRules.WHITE
var fen: String = ChessRules.START_FEN
var time: String = TIME_NONE


static func hero_for(color: String) -> int:
	match color:
		COLOR_BLACK:
			return ChessRules.BLACK
		COLOR_RANDOM:
			return randi() % 2
	return ChessRules.WHITE


## «3+2» — три минуты и две секунды за ход. Без часов возвращает null.
func make_clock() -> ChessClock:
	if time == TIME_NONE or not time.contains("+"):
		return null
	return ChessClock.new(time.get_slice("+", 0).to_int() * 60_000, time.get_slice("+", 1).to_int() * 1000)

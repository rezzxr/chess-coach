class_name Palette
extends RefCounted
## Единственное место с цветами доски и категорий ходов.

const DEFAULT_THEME: String = "green"
## Имя темы -> светлые и тёмные поля.
const BOARD_THEMES: Dictionary[String, Array] = {
	"green": [Color("e6dcc3"), Color("5e8278")],
	"wood": [Color("ead7b3"), Color("a87650")],
	"slate": [Color("d3d8da"), Color("6b7a86")]}

static var board_light: Color = BOARD_THEMES[DEFAULT_THEME][0]
static var board_dark: Color = BOARD_THEMES[DEFAULT_THEME][1]

const LAST_MOVE: Color = Color("d9b44a", 0.42)
const SELECTED: Color = Color("f2e6a0", 0.55)
const LEGAL: Color = Color("1b2220", 0.34)
const CHECK: Color = Color("e23a26")
## Бордовый с холодным оттенком: не спутать ни с жёлтым последним ходом, ни с оранжево-красной угрозой.
const PREMOVE: Color = Color("9a1440", 0.62)

const TEXT: Color = Color("ece8dc")
const MUTED: Color = Color("9ba8a1")
const FAINT: Color = Color("6d7a74")

const THREAT: Color = Color("e0553d")
const DEFENCE: Color = Color("5aa7d6")
const IDEA: Color = Color("8fc866")
const NOTE: Color = Color("e3b341")
## Оранжевая стрелка: ход ученика рядом с зелёным лучшим.
const ORANGE: Color = Color("e8863d")

## Порядок совпадает с RezzxrCoach.Category.
const CATEGORIES: Array[Color] = [
	Color("3fc1c0"), Color("8fc866"), Color("a9bf97"), Color("c8b28a"),
	Color("e3b341"), Color("e8853d"), Color("e0553d"), Color("d977a8")]


static func use_board_theme(theme_name: String) -> void:
	var pair: Array = BOARD_THEMES.get(theme_name, BOARD_THEMES[DEFAULT_THEME])
	board_light = pair[0]
	board_dark = pair[1]


static func category(value: RezzxrCoach.Category) -> Color:
	return CATEGORIES[value]

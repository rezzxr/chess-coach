class_name Palette
extends RefCounted
## Единственное место с цветами доски и категорий ходов.

const BOARD_LIGHT: Color = Color("e6dcc3")
const BOARD_DARK: Color = Color("5e8278")
const LAST_MOVE: Color = Color("d9b44a", 0.42)
const SELECTED: Color = Color("f2e6a0", 0.55)
const LEGAL: Color = Color("1b2220", 0.34)
const CHECK: Color = Color("d8432f", 0.75)

const TEXT: Color = Color("ece8dc")
const MUTED: Color = Color("9ba8a1")
const FAINT: Color = Color("6d7a74")

const THREAT: Color = Color("e0553d")
const DEFENCE: Color = Color("5aa7d6")
const IDEA: Color = Color("8fc866")
const NOTE: Color = Color("e3b341")

## Порядок совпадает с RezzxrCoach.Category.
const CATEGORIES: Array[Color] = [
	Color("3fc1c0"), Color("8fc866"), Color("a9bf97"), Color("c8b28a"),
	Color("e3b341"), Color("e8853d"), Color("e0553d"), Color("d977a8")]


static func category(value: RezzxrCoach.Category) -> Color:
	return CATEGORIES[value]

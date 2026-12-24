class_name ClockLabel
extends Control
## Часы одной стороны. Цифры рисуются в клетках одной ширины, чтобы строка не дрожала.

const FONT_SIZE: int = 26

var _text: String = ""
var _running: bool = false
var _low: bool = false


func show_time(milliseconds: float, running: bool) -> void:
	var text: String = ChessClock.format(milliseconds)
	var low: bool = milliseconds < ChessClock.LOW_TIME_MS
	if text == _text and running == _running and low == _low:
		return
	_text = text
	_running = running
	_low = low
	queue_redraw()


func _draw() -> void:
	var back: Color = Color("e6dcc3") if _running else Color("2e3935")
	var ink: Color = Color("1b2220") if _running else Palette.MUTED
	if _low:
		back = Palette.THREAT if _running else Color("4a2c27")
		ink = Color("fff4ee") if _running else Palette.THREAT
	draw_style_box(_box(back), Rect2(Vector2.ZERO, size))
	var font: Font = get_theme_font("bold", "Board")
	var digit: float = font.get_string_size("0", HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	var width: float = 0.0
	for symbol: String in _text:
		width += digit if symbol.is_valid_int() else digit * 0.5
	var x: float = (size.x - width) / 2.0
	var y: float = (size.y - font.get_height(FONT_SIZE)) / 2.0 + font.get_ascent(FONT_SIZE)
	for symbol: String in _text:
		var step: float = digit if symbol.is_valid_int() else digit * 0.5
		var own: float = font.get_string_size(symbol, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		draw_string(font, Vector2(x + (step - own) / 2.0, y), symbol, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, ink)
		x += step


static func _box(color: Color) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(6)
	return box

class_name EvalBar
extends Control
## Шкала оценки: снизу всегда сторона ученика. Высота — шансы на победу, а не сырые сантипешки.

var flipped: bool = false
## Блиц и охота на зевок: оценка выдала бы ответ, поэтому шкала пустая.
var masked: bool = false:
	set(value):
		if masked != value:
			masked = value
			tooltip_text = "Оценка скрыта" if value else ""
			queue_redraw()

var _target: float = 50.0
var _shown: float = 50.0
var _text: String = "0.0"
var _white_better: bool = true


func _ready() -> void:
	set_process(false)


## score — в сантипешках с точки зрения белых.
func set_score(white_score: int) -> void:
	_target = EngineLine.score_to_win_percent(white_score)
	_white_better = white_score >= 0
	_text = EngineLine.format_score(absi(white_score)).replace("+", "").replace("мат в ", "М").replace("мат", "М")
	tooltip_text = "Оценка для белых: %s. Шансы белых: %d%%" % [EngineLine.format_score(white_score), roundi(_target)]
	if masked:
		tooltip_text = "Оценка скрыта"
	set_process(true)


func set_flipped(value: bool) -> void:
	flipped = value
	queue_redraw()


func _process(delta: float) -> void:
	_shown = lerpf(_shown, _target, 1.0 - exp(-9.0 * delta))
	if absf(_shown - _target) < 0.05:
		_shown = _target
		set_process(false)
	queue_redraw()


func _draw() -> void:
	var white: Color = Color("f1ebdb")
	var black: Color = Color("10151a").lerp(Color("30373a"), 0.55)
	if masked:
		draw_rect(Rect2(Vector2.ZERO, size), Color("252e2b"))
		return
	draw_rect(Rect2(Vector2.ZERO, size), black)
	var height: float = size.y * clampf(_shown, 2.0, 98.0) / 100.0
	draw_rect(Rect2(0.0, 0.0 if flipped else size.y - height, size.x, height), white)
	draw_line(Vector2(0.0, size.y / 2.0), Vector2(size.x, size.y / 2.0), Color(Palette.THREAT, 0.8), 1.5)
	var font: Font = get_theme_font("bold", "Board")
	var font_size: int = 12
	var width: float = font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	# Число стоит у края той стороны, у которой перевес, и поэтому всегда на её цвете.
	var at_bottom: bool = _white_better != flipped
	var y: float = size.y - 6.0 if at_bottom else 6.0 + font.get_ascent(font_size)
	draw_string(font, Vector2((size.x - width) / 2.0, y), _text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
			Color("1b2220") if _white_better else white)

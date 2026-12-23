class_name Insight
extends RefCounted
## Одно наблюдение тренера: тактический мотив или принцип, сработавший или нарушенный.

const OPENING: StringName = &"opening"
const TACTICS: StringName = &"tactics"
const POSITION: StringName = &"position"
const ENDGAME: StringName = &"endgame"

var id: StringName = &""
var title: String = ""
## Готовое предложение простыми словами.
var text: String = ""
var skill: StringName = POSITION
## Хорошо ли это для того, кто сделал ход.
var good: bool = true
## Насколько это важно: чем больше, тем раньше тренер об этом скажет.
var weight: float = 1.0
var squares: PackedInt32Array = PackedInt32Array()
var arrows: Array[Vector2i] = []


static func create(p_id: StringName, p_title: String, p_text: String, p_skill: StringName,
		p_good: bool, p_weight: float, p_squares: PackedInt32Array = PackedInt32Array(),
		p_arrows: Array[Vector2i] = []) -> Insight:
	var item: Insight = Insight.new()
	item.id = p_id
	item.title = p_title
	item.text = p_text
	item.skill = p_skill
	item.good = p_good
	item.weight = p_weight
	item.squares = p_squares
	item.arrows = p_arrows
	return item

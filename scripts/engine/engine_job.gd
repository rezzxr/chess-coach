class_name EngineJob
extends RefCounted
## Задание для потока движка.

## MISTAKE — широкий неглубокий просмотр, из которого выбирается правдоподобная ошибка для охоты на зевок.
enum Kind { ANALYSIS, REPLY, MISTAKE }

var id: int = 0
var kind: Kind = Kind.ANALYSIS
var base_fen: String = ChessRules.START_FEN
var moves: PackedStringArray = PackedStringArray()
var depth: int = 16
var movetime_ms: int = 1500
var multipv: int = 3
## Для ответа: сколько можно думать. 0 — по уровню силы.
var time_limit_ms: int = 0
## Целевая сила ответа. Для анализа не используется: он всегда на полной силе тренера.
var elo: int = 3000

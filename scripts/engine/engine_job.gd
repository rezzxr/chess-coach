class_name EngineJob
extends RefCounted
## Задание для потока движка.

enum Kind { ANALYSIS, REPLY, THREAT, CHECK }

var id: int = 0
var kind: Kind = Kind.ANALYSIS
var base_fen: String = ChessRules.START_FEN
var moves: PackedStringArray = PackedStringArray()
var depth: int = 16
var movetime_ms: int = 1500
var multipv: int = 3
## Целевая сила ответа. Для анализа не используется: он всегда на полной силе тренера.
var elo: int = 3000

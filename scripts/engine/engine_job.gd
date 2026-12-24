class_name EngineJob
extends RefCounted
## Задание для потока движка. Сила у всех заданий одна: StockfishBridge.FIXED_ELO.

## MISTAKE — широкий неглубокий просмотр, из которого выбирается правдоподобная ошибка для охоты на зевок.
## THREAT — что сделает соперник, если ученик пропустит ход.
enum Kind { ANALYSIS, REPLY, MISTAKE, THREAT }

var id: int = 0
var kind: Kind = Kind.ANALYSIS
var base_fen: String = ChessRules.START_FEN
var moves: PackedStringArray = PackedStringArray()
var depth: int = 16
var movetime_ms: int = 1500
var multipv: int = 3

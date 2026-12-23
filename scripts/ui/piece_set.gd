class_name PieceSet
extends RefCounted
## Фигуры — векторные контуры прямо в коде. Растр строится под точный размер клетки, внешних картинок нет.

const BASE: String = "M25 90 V84 Q25 78 31 78 H69 Q75 78 75 84 V90 Z"
const BODIES: Array[String] = [
	"",
	"M50 20 A13.5 13.5 0 0 1 59 43.5 H64 V51 H58 C59 62 64 69 71 78 H29 C36 69 41 62 42 51 H36 V43.5 H41 A13.5 13.5 0 0 1 50 20 Z",
	"M31 78 C31 62 47 57 49 42 C43 47 36 47 32 51 C28 55 25 59 20 56 C14 53 14 47 17 43 L29 26 C30 22 29 18 28 13 L39 20 C63 20 78 38 78 62 C78 68 77 73 75.5 78 Z",
	"M50 11 A5.5 5.5 0 0 1 53.5 20.8 C64 28 71 38 71 49 C71 57 67 62 61 65.5 L66 78 H34 L39 65.5 C33 62 29 57 29 49 C29 38 36 28 46.5 20.8 A5.5 5.5 0 0 1 50 11 Z",
	"M25 20 H37 V28 H44.5 V20 H55.5 V28 H63 V20 H75 V40 L67 47 V70 L72 78 H28 L33 70 V47 L25 40 Z",
	"M27 78 L17 34 L31 52 L34 25 L44.5 49 L50 20 L55.5 49 L66 25 L69 52 L83 34 L73 78 Z",
	"M46 9 H54 V16 H61 V24 H54 V33 C61 27 81 27 81 46 C81 60 69 64 67 78 H33 C31 64 19 60 19 46 C19 27 39 27 46 33 V24 H39 V16 H46 Z",
]
const DETAILS: Array[String] = [
	"", "", "M55 28 C66 35 71 47 70 66", "M57 33 L47 45 M39 65.5 H61", "M33 47 H67 M33 70 H67",
	"M25.5 71 H74.5", "M50 33 V50 M34.5 70 H65.5"]
const CROWN: Array[Vector2] = [Vector2(17, 31), Vector2(34, 22), Vector2(50, 16), Vector2(66, 22), Vector2(83, 31)]

var _textures: Dictionary[int, ImageTexture] = {}
var _pixel_size: int = 0


## Перерисовывает набор, только если размер клетки изменился.
func prepare(pixel_size: int) -> void:
	if pixel_size == _pixel_size or pixel_size < 8:
		return
	_pixel_size = pixel_size
	_textures.clear()
	for color: int in 2:
		for kind: int in range(1, 7):
			var image: Image = Image.new()
			var error: Error = image.load_svg_from_string(_svg(kind, color == ChessRules.WHITE), float(pixel_size) / 100.0)
			if error != OK:
				push_error("Не удалось построить фигуру: %s" % error_string(error))
				continue
			_textures[kind + color * ChessRules.BLACK_BIT] = ImageTexture.create_from_image(image)


func texture(piece: int) -> Texture2D:
	return _textures.get(piece)


static func _svg(kind: int, white: bool) -> String:
	var fill: String = "#F6F1E3" if white else "#30373A"
	var edge: String = "#22282A" if white else "#0E1213"
	var detail: String = "#22282A" if white else "#C9CFC4"
	var text: String = "<svg xmlns='http://www.w3.org/2000/svg' width='100' height='100' viewBox='0 0 100 100'>"
	text += "<g stroke='%s' stroke-width='4' stroke-linejoin='round' stroke-linecap='round' fill='%s'>" % [edge, fill]
	text += "<path d='%s'/><path d='%s'/>" % [BODIES[kind], BASE]
	if kind == ChessRules.QUEEN:
		for tip: Vector2 in CROWN:
			text += "<circle cx='%s' cy='%s' r='4.6'/>" % [tip.x, tip.y]
	text += "</g>"
	if DETAILS[kind] != "":
		text += "<path d='%s' fill='none' stroke='%s' stroke-width='3' stroke-linecap='round'/>" % [DETAILS[kind], detail]
	if kind == ChessRules.KNIGHT:
		text += "<circle cx='38' cy='33' r='2.8' fill='%s'/><circle cx='22' cy='49.5' r='1.7' fill='%s'/>" % [detail, detail]
	return text + "</svg>"

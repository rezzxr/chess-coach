class_name IconSet
extends RefCounted
## Значки кнопок — такие же векторные контуры в коде, как и фигуры.

const PATHS: Dictionary[StringName, String] = {
	&"first": "M7 5 V19 M18 5 L10 12 L18 19",
	&"prev": "M15 5 L8 12 L15 19",
	&"next": "M9 5 L16 12 L9 19",
	&"last": "M17 5 V19 M6 5 L14 12 L6 19",
	&"flip": "M7 4 V18 M3.5 14.5 L7 18.5 L10.5 14.5 M17 20 V6 M13.5 9.5 L17 5.5 L20.5 9.5",
}


static func icon(icon_name: StringName, pixel_size: int = 20) -> ImageTexture:
	var svg: String = "<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24'>" \
			+ "<path d='%s' fill='none' stroke='#ECE8DC' stroke-width='2.2' stroke-linecap='round' stroke-linejoin='round'/></svg>" % PATHS[icon_name]
	var image: Image = Image.new()
	# Двойной размер: значок остаётся чётким при масштабе окна больше единицы.
	image.load_svg_from_string(svg, float(pixel_size) * 2.0 / 24.0)
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	texture.set_size_override(Vector2i(pixel_size, pixel_size))
	return texture

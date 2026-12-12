extends CanvasLayer
## UI чтения записки: затемнение + картинка на весь экран.
## Открытием/закрытием управляет Interaction; сам экран только показывает картинку.

@export_file("*.png", "*.jpg", "*.webp") var note_texture_path: String = "res://assets/textures/note/note_text.png"
@export var dim_color: Color = Color(0.0, 0.0, 0.0, 0.88)
@export var image_margin: float = 48.0

var _dim: ColorRect
var _image: TextureRect
var _open := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 50
	_build_ui()


func _build_ui() -> void:
	_dim = ColorRect.new()
	_dim.name = "Dim"
	_dim.color = dim_color
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.visible = false
	add_child(_dim)

	_image = TextureRect.new()
	_image.name = "NoteImage"
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_image.offset_left = image_margin
	_image.offset_top = image_margin
	_image.offset_right = -image_margin
	_image.offset_bottom = -image_margin
	_image.visible = false
	add_child(_image)

	if not note_texture_path.is_empty() and ResourceLoader.exists(note_texture_path):
		_image.texture = load(note_texture_path) as Texture2D
	else:
		push_warning("NoteReader: не найдена картинка " + note_texture_path)


func open() -> void:
	_open = true
	_dim.visible = true
	_image.visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	_open = false
	_dim.visible = false
	_image.visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_open() -> bool:
	return _open

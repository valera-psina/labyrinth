extends CanvasLayer
## Экран победы: затемнение и текст, игра ставится на паузу.

@export var title: String = "ВЫ СБЕЖАЛИ"
@export var subtitle: String = "Ворота открыты. Ключ подошёл."

var _dim: ColorRect
var _title: Label
var _subtitle: Label
var _shown := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 90
	visible = false
	_build()


func _build() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.0, 0.0, 0.0, 0.96)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)

	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	add_child(box)

	_title = Label.new()
	_title.text = title
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 64)
	_title.add_theme_color_override("font_color", Color(0.95, 0.92, 0.8))
	box.add_child(_title)

	_subtitle = Label.new()
	_subtitle.text = subtitle
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.add_theme_font_size_override("font_size", 24)
	_subtitle.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	box.add_child(_subtitle)


## Показать экран победы.
func show_victory() -> void:
	if _shown:
		return
	_shown = true
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func is_shown() -> bool:
	return _shown

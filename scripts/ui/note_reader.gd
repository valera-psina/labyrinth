extends CanvasLayer
## Чтение записки: смотрим на объект из группы "note" в радиусе пары метров,
## появляется подсказка, по F открывается картинка. F ещё раз (или Esc) — закрыть.
##
## Пока записка открыта, игра ставится на паузу, курсор отпускается.
## Обработка F идёт в _input (раньше _unhandled_input), поэтому фонарик
## на F в этот момент не переключается.

## Максимальная дистанция взаимодействия, м.
@export var interact_distance: float = 2.0
## Картинка записки.
@export_file("*.png", "*.jpg", "*.webp") var note_texture_path: String = "res://assets/textures/note/note_text.png"
## Текст подсказки.
@export var prompt_text: String = "F для взаимодействия"
## Группа, которой помечены записки.
@export var note_group: String = "note"
## Затемнение фона при чтении.
@export var dim_color: Color = Color(0.0, 0.0, 0.0, 0.88)
## Отступ картинки от краёв экрана, пиксели.
@export var image_margin: float = 48.0

var _player: Node3D
var _camera: Camera3D
var _prompt: Label
var _dim: ColorRect
var _image: TextureRect
var _target: Node = null
var _open := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 50
	_player = get_parent() as Node3D
	if _player != null:
		_camera = _player.get_node_or_null("Head/Camera3D") as Camera3D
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

	_prompt = Label.new()
	_prompt.name = "Prompt"
	_prompt.text = prompt_text
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.anchor_left = 0.5
	_prompt.anchor_right = 0.5
	_prompt.anchor_top = 1.0
	_prompt.anchor_bottom = 1.0
	_prompt.offset_left = -220.0
	_prompt.offset_right = 220.0
	_prompt.offset_top = -120.0
	_prompt.offset_bottom = -80.0
	_prompt.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 1.0))
	_prompt.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	_prompt.add_theme_constant_override("outline_size", 5)
	_prompt.visible = false
	add_child(_prompt)


func _process(_delta: float) -> void:
	if _camera == null:
		return
	if _open:
		_prompt.visible = false
		return
	_target = _detect_note()
	_prompt.visible = _target != null


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return

	var key_event := event as InputEventKey
	if event.is_action_pressed("interact") or key_event.physical_keycode == KEY_F:
		if _open:
			_close_note()
			get_viewport().set_input_as_handled()
		elif _target != null:
			_open_note()
			get_viewport().set_input_as_handled()
	elif key_event.physical_keycode == KEY_ESCAPE and _open:
		_close_note()
		get_viewport().set_input_as_handled()


## Что под прицелом: узел из группы "note" в пределах interact_distance.
func _detect_note() -> Node:
	if _player == null:
		return null
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	if space == null:
		return null

	var from := _camera.global_position
	var forward := -_camera.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(
			from + forward * 0.05, from + forward * interact_distance, _player.collision_mask)
	query.exclude = [_player.get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return null

	var node := hit.get("collider") as Node
	while node != null:
		if node.is_in_group(note_group):
			return node
		node = node.get_parent()
	return null


func _open_note() -> void:
	_open = true
	_target = null
	_prompt.visible = false
	_dim.visible = true
	_image.visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_note() -> void:
	_open = false
	_dim.visible = false
	_image.visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Открыта ли записка сейчас.
func is_open() -> bool:
	return _open


## Записка в поле зрения (для тестов/других систем).
func get_target() -> Node:
	return _target

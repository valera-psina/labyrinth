extends Control
## Главное меню: чёрный фон, белые кнопки по центру.
## Начать игру — загружает world.tscn; вторая кнопка переключает
## полноэкранный/оконный режим; третья — выход.

const GAME_SCENE_PATH := "res://scenes/world.tscn"

var _start_button: Button
var _fullscreen_button: Button
var _quit_button: Button
var _windowed_size := Vector2i(1280, 720)
var _windowed_position := Vector2i(100, 100)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	_update_fullscreen_button()
	_start_button.grab_focus.call_deferred()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var back := ColorRect.new()
	back.name = "Background"
	back.color = Color.BLACK
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)

	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var box := VBoxContainer.new()
	box.name = "Buttons"
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	center.add_child(box)

	_start_button = _make_button("Начать игру", box)
	_start_button.name = "StartButton"
	_start_button.pressed.connect(_on_start_pressed)

	_fullscreen_button = _make_button("Полноэкранный режим", box)
	_fullscreen_button.name = "FullscreenButton"
	_fullscreen_button.pressed.connect(_on_fullscreen_pressed)

	_quit_button = _make_button("Выход", box)
	_quit_button.name = "QuitButton"
	_quit_button.pressed.connect(_on_quit_pressed)


func _make_button(text: String, parent: Node) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(560.0, 68.0)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	# Прозрачная кнопка с белым текстом; на наведении/фокусе — тонкая
	# белая рамка, чтобы было видно, какая кнопка выбрана.
	var normal := StyleBoxEmpty.new()
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1.0, 1.0, 1.0, 0.08)
	hover.border_color = Color(1.0, 1.0, 1.0, 0.85)
	hover.set_border_width_all(2)
	hover.set_corner_radius_all(4)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(1.0, 1.0, 1.0, 0.18)
	pressed.border_color = Color(1.0, 1.0, 1.0, 1.0)
	pressed.set_border_width_all(2)
	pressed.set_corner_radius_all(4)

	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", hover)
	b.add_theme_stylebox_override("disabled", normal)

	b.add_theme_font_size_override("font_size", 32)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color",
			"font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(color_name, Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(1.0, 1.0, 1.0, 0.4))

	parent.add_child(b)
	return b


func _is_fullscreen() -> bool:
	var w := get_window()
	return w.mode == Window.MODE_FULLSCREEN or w.mode == Window.MODE_EXCLUSIVE_FULLSCREEN


func _update_fullscreen_button() -> void:
	if _fullscreen_button == null:
		return
	_fullscreen_button.text = "Оконный режим" if _is_fullscreen() else "Полноэкранный режим"


func _on_start_pressed() -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(GAME_SCENE_PATH)


func _on_fullscreen_pressed() -> void:
	var w := get_window()
	if _is_fullscreen():
		w.mode = Window.MODE_WINDOWED
		w.size = _windowed_size
		w.position = _windowed_position
	else:
		if w.mode == Window.MODE_WINDOWED:
			_windowed_size = w.size
			_windowed_position = w.position
		w.mode = Window.MODE_FULLSCREEN
	_update_fullscreen_button()


func _on_quit_pressed() -> void:
	get_tree().quit()

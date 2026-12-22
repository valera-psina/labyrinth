extends CanvasLayer
## Меню паузы по Esc во время игры:
## - ставит дерево на паузу, показывает настройки поверх затемнения;
## - громкость: 0..100%, по умолчанию 50% = обычная громкость (x1),
##   100% = x2 громкость; применяется сразу к шине Master;
## - чувствительность мыши: множитель к базовой у Player (1.0x по умолчанию);
## - внизу кнопка выхода в главное меню.
## Повторный Esc возвращает в игру.

const MENU_SCENE_PATH := "res://scenes/main_menu.tscn"

@export var default_volume_percent: float = 50.0
## Во сколько раз громче на 100% по сравнению с обычной (50%).
@export var max_volume_gain: float = 2.0
@export var default_sensitivity_multiplier: float = 1.0
@export var sensitivity_min: float = 0.1
@export var sensitivity_max: float = 3.0
@export var sensitivity_step: float = 0.05

var _player: Node
var _base_sensitivity := 0.0025
var _open := false
var _volume_slider: HSlider
var _volume_label: Label
var _sens_slider: HSlider
var _sens_label: Label
var _exit_button: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 150
	visible = false
	add_to_group("pause_menu")
	_player = get_parent()
	if _player != null and "mouse_sensitivity" in _player:
		_base_sensitivity = float(_player.get("mouse_sensitivity"))
	_build()
	_volume_slider.value = default_volume_percent
	_sens_slider.value = default_sensitivity_multiplier
	_apply_volume(default_volume_percent)
	_apply_sensitivity(default_sensitivity_multiplier)


func _build() -> void:
	var root := Control.new()
	root.name = "Root"
	root.process_mode = Node.PROCESS_MODE_ALWAYS
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.color = Color.BLACK
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)

	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var box := VBoxContainer.new()
	box.name = "Panel"
	box.custom_minimum_size = Vector2(760.0, 0.0)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	var title := _make_label("ПАУЗА", 56, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var hint := _make_label("Esc — продолжить", 20, Color(1.0, 1.0, 1.0, 0.6))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)

	box.add_child(_make_spacer(22))

	# --- Громкость ---
	_volume_label = _make_label("Громкость: 50% (×1.00)", 28, Color.WHITE)
	box.add_child(_volume_label)
	_volume_slider = _make_slider(0.0, 100.0, 1.0, default_volume_percent)
	_volume_slider.name = "VolumeSlider"
	box.add_child(_volume_slider)
	_volume_slider.value_changed.connect(_on_volume_changed)

	box.add_child(_make_spacer(18))

	# --- Чувствительность мыши ---
	_sens_label = _make_label("Чувствительность мыши: 1.00×", 28, Color.WHITE)
	box.add_child(_sens_label)
	_sens_slider = _make_slider(sensitivity_min, sensitivity_max, sensitivity_step,
		default_sensitivity_multiplier)
	_sens_slider.name = "SensitivitySlider"
	box.add_child(_sens_slider)
	_sens_slider.value_changed.connect(_on_sensitivity_changed)

	box.add_child(_make_spacer(34))

	# --- Выход в меню (самый нижний элемент) ---
	_exit_button = Button.new()
	_exit_button.name = "ExitToMenuButton"
	_exit_button.text = "Выход в меню"
	_exit_button.custom_minimum_size = Vector2(560.0, 68.0)
	_exit_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_exit_button.focus_mode = Control.FOCUS_ALL
	_exit_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_button(_exit_button)
	_exit_button.pressed.connect(_on_exit_pressed)
	box.add_child(_exit_button)


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_spacer(height: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0.0, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _make_slider(min_value: float, max_value: float, step: float, value: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.value = value
	slider.custom_minimum_size = Vector2(760.0, 36.0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.focus_mode = Control.FOCUS_ALL
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var track := StyleBoxFlat.new()
	track.bg_color = Color(1.0, 1.0, 1.0, 0.25)
	track.set_corner_radius_all(3)
	track.content_margin_top = 4.0
	track.content_margin_bottom = 4.0
	var filled := StyleBoxFlat.new()
	filled.bg_color = Color(1.0, 1.0, 1.0, 0.9)
	filled.set_corner_radius_all(3)
	filled.content_margin_top = 4.0
	filled.content_margin_bottom = 4.0
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", filled)
	slider.add_theme_stylebox_override("grabber_area_highlight", filled)
	slider.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return slider


func _style_button(b: Button) -> void:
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


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	if _open:
		close()
		get_viewport().set_input_as_handled()
	elif _can_open():
		open()
		get_viewport().set_input_as_handled()


func _can_open() -> bool:
	if get_tree().paused:
		return false
	if _player == null:
		return false
	var notes := _player.get_node_or_null("NoteReader")
	if notes != null and notes.has_method("is_open") and bool(notes.call("is_open")):
		return false
	var scene := get_tree().current_scene
	if scene == null:
		return true
	var victory := scene.get_node_or_null("VictoryScreen")
	if victory != null and victory.has_method("is_shown") and bool(victory.call("is_shown")):
		return false
	var scare := scene.get_node_or_null("JumpscareScreen")
	if scare != null and scare.has_method("is_active") and bool(scare.call("is_active")):
		return false
	return true


## Открыть меню паузы (ставит игру на паузу).
func open() -> void:
	if _open:
		return
	_open = true
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_volume_slider.grab_focus()


## Закрыть меню паузы и вернуться в игру.
func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_open() -> bool:
	return _open


func _on_volume_changed(value: float) -> void:
	_apply_volume(value)


func _apply_volume(percent: float) -> void:
	var gain := max_volume_gain * clampf(percent, 0.0, 100.0) / 100.0
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		if gain <= 0.0:
			AudioServer.set_bus_mute(master, true)
		else:
			AudioServer.set_bus_mute(master, false)
			AudioServer.set_bus_volume_db(master, linear_to_db(gain))
	if _volume_label != null:
		_volume_label.text = "Громкость: %d%% (×%.2f)" % [int(round(percent)), gain]


func _on_sensitivity_changed(value: float) -> void:
	_apply_sensitivity(value)


func _apply_sensitivity(multiplier: float) -> void:
	if _player != null and "mouse_sensitivity" in _player:
		_player.set("mouse_sensitivity", _base_sensitivity * multiplier)
	if _sens_label != null:
		_sens_label.text = "Чувствительность мыши: %.2f×" % multiplier


func _on_exit_pressed() -> void:
	_open = false
	visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MENU_SCENE_PATH)

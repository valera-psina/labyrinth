extends CanvasLayer
## HUD:
## - хотбар инвентаря внизу (слот 1 — руки, далее предметы);
## - подсказка взаимодействия;
## - полоска выносливости;
## - субтитры внизу экрана (стартовая реплика + показ произвольных строк);
## - счётчик FPS по F3.

@export var toggle_key: Key = KEY_F3

@export_group("Субтитры")
## Текст, который показывается при старте сцены (пусто — не показывать).
@export_multiline var subtitle_text: String = "Ёкарный бабай, я потерял ключ!"
## Сколько секунд держать субтитр (включая плавное затухание).
@export var subtitle_duration: float = 5.0
## Длительность плавного затухания в конце, сек.
@export var subtitle_fade: float = 0.8
@export var subtitle_font_size: int = 28

var _player: Node
var _inventory: Node
var _fps_label: Label
var _stamina_bar: ProgressBar
var _fill_style: StyleBoxFlat
var _prompt: Label
var _slot_style: StyleBoxFlat
var _slot_style_selected: StyleBoxFlat
var _slot_panels: Array = []
var _subtitle: Label
var _subtitle_timer := 0.0
var _subtitle_active := false


func _ready() -> void:
	layer = 100
	_build()
	_connect_player.call_deferred()
	if not subtitle_text.strip_edges().is_empty():
		show_subtitle(subtitle_text)


func _build() -> void:
	_fps_label = Label.new()
	_fps_label.position = Vector2(16, 12)
	_fps_label.add_theme_color_override("font_color", Color(0.85, 1.0, 0.85))
	_fps_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_fps_label.add_theme_constant_override("outline_size", 4)
	_fps_label.visible = false
	add_child(_fps_label)

	# --- хотбар ---
	var hotbar := HBoxContainer.new()
	hotbar.name = "Hotbar"
	hotbar.alignment = BoxContainer.ALIGNMENT_CENTER
	hotbar.anchor_left = 0.5
	hotbar.anchor_right = 0.5
	hotbar.anchor_top = 1.0
	hotbar.anchor_bottom = 1.0
	hotbar.offset_left = -150.0
	hotbar.offset_right = 150.0
	hotbar.offset_top = -96.0
	hotbar.offset_bottom = -24.0
	hotbar.add_theme_constant_override("separation", 8)
	add_child(hotbar)

	_slot_style = StyleBoxFlat.new()
	_slot_style.bg_color = Color(0.05, 0.05, 0.06, 0.66)
	_slot_style.border_color = Color(0.35, 0.35, 0.38, 0.9)
	_slot_style.set_border_width_all(2)
	_slot_style.set_corner_radius_all(4)

	_slot_style_selected = StyleBoxFlat.new()
	_slot_style_selected.bg_color = Color(0.12, 0.13, 0.16, 0.8)
	_slot_style_selected.border_color = Color(0.95, 0.9, 0.6, 1.0)
	_slot_style_selected.set_border_width_all(3)
	_slot_style_selected.set_corner_radius_all(4)

	for i in 3:
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(92, 64)
		panel.add_theme_stylebox_override("panel", _slot_style)
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92))
		label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
		label.add_theme_constant_override("outline_size", 4)
		panel.add_child(label)
		hotbar.add_child(panel)
		_slot_panels.append(panel)

	# --- подсказка ---
	_prompt = Label.new()
	_prompt.name = "Prompt"
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.anchor_left = 0.5
	_prompt.anchor_right = 0.5
	_prompt.anchor_top = 1.0
	_prompt.anchor_bottom = 1.0
	_prompt.offset_left = -260.0
	_prompt.offset_right = 260.0
	_prompt.offset_top = -146.0
	_prompt.offset_bottom = -108.0
	_prompt.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	_prompt.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	_prompt.add_theme_constant_override("outline_size", 5)
	_prompt.visible = false
	add_child(_prompt)

	# --- субтитры (над подсказкой и хотбаром, по центру внизу) ---
	_subtitle = Label.new()
	_subtitle.name = "Subtitle"
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle.anchor_left = 0.0
	_subtitle.anchor_right = 1.0
	_subtitle.anchor_top = 1.0
	_subtitle.anchor_bottom = 1.0
	_subtitle.offset_left = 40.0
	_subtitle.offset_right = -40.0
	_subtitle.offset_top = -210.0
	_subtitle.offset_bottom = -150.0
	_subtitle.add_theme_font_size_override("font_size", subtitle_font_size)
	_subtitle.add_theme_color_override("font_color", Color(0.96, 0.95, 0.9, 1.0))
	_subtitle.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	_subtitle.add_theme_constant_override("outline_size", 6)
	_subtitle.visible = false
	add_child(_subtitle)

	# --- выносливость ---
	_stamina_bar = ProgressBar.new()
	_stamina_bar.name = "Stamina"
	_stamina_bar.show_percentage = false
	_stamina_bar.max_value = 1.0
	_stamina_bar.value = 1.0
	_stamina_bar.anchor_left = 0.5
	_stamina_bar.anchor_right = 0.5
	_stamina_bar.anchor_top = 1.0
	_stamina_bar.anchor_bottom = 1.0
	_stamina_bar.offset_left = -120.0
	_stamina_bar.offset_right = 120.0
	_stamina_bar.offset_top = -112.0
	_stamina_bar.offset_bottom = -104.0
	_stamina_bar.visible = false

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	bg.set_corner_radius_all(3)
	_fill_style = StyleBoxFlat.new()
	_fill_style.bg_color = Color(0.9, 0.9, 0.9, 0.95)
	_fill_style.set_corner_radius_all(3)
	_stamina_bar.add_theme_stylebox_override("background", bg)
	_stamina_bar.add_theme_stylebox_override("fill", _fill_style)
	add_child(_stamina_bar)


func _connect_player() -> void:
	_player = get_parent()
	if _player == null:
		return
	if _player.has_signal("stamina_changed"):
		_player.stamina_changed.connect(_on_stamina)
		_on_stamina(_player.get_stamina(), _player.max_stamina)

	_inventory = _player.get_node_or_null("Inventory")
	if _inventory != null:
		_inventory.slots_changed.connect(_refresh_hotbar)
		_inventory.equipped_changed.connect(_on_equipped_changed)
	_refresh_hotbar()


func _on_equipped_changed(_item: Variant) -> void:
	_refresh_hotbar()


func _refresh_hotbar() -> void:
	var selected := 0
	if _inventory != null:
		selected = int(_inventory.get_selected_index())
	for i in _slot_panels.size():
		var panel: PanelContainer = _slot_panels[i]
		var label: Label = panel.get_child(0) as Label
		var text := "—"
		if i == 0:
			text = "Руки"
		elif _inventory != null:
			var item = _inventory.get_slot_item(i)
			if item != null:
				text = String(item.display_name)
		label.text = "%d\n%s" % [i + 1, text]
		panel.add_theme_stylebox_override("panel",
			_slot_style_selected if i == selected else _slot_style)


## Показать подсказку взаимодействия (пустая строка — скрыть).
func set_prompt(text: String) -> void:
	if _prompt == null:
		return
	_prompt.text = text
	_prompt.visible = not text.is_empty()


## Показать субтитр внизу экрана. duration <= 0 — держать, пока не сменят/не скроют.
func show_subtitle(text: String, duration: float = -1.0) -> void:
	if _subtitle == null:
		return
	_subtitle.text = text
	_subtitle.modulate.a = 1.0
	_subtitle.visible = not text.is_empty()
	_subtitle_active = _subtitle.visible
	_subtitle_timer = subtitle_duration if duration < 0.0 else duration


## Скрыть субтитр (мгновенно).
func hide_subtitle() -> void:
	if _subtitle == null:
		return
	_subtitle.visible = false
	_subtitle_active = false


## Виден ли субтитр сейчас (для тестов/других систем).
func is_subtitle_visible() -> bool:
	return _subtitle != null and _subtitle.visible


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == toggle_key:
		_fps_label.visible = not _fps_label.visible
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_update_subtitle(delta)
	if not _fps_label.visible:
		return
	var fps := Engine.get_frames_per_second()
	var ms := 1000.0 / maxf(fps, 1.0)
	var draws := RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims := RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var objs := RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	_fps_label.text = "FPS %d  |  %.2f ms  |  draws %d  |  prims %s  |  objs %d" % [
		fps, ms, draws, _short(prims), objs]


func _update_subtitle(delta: float) -> void:
	if not _subtitle_active:
		return
	_subtitle_timer -= delta
	if _subtitle_timer <= 0.0:
		hide_subtitle()
		return
	var fade := maxf(subtitle_fade, 0.001)
	if _subtitle_timer < fade:
		_subtitle.modulate.a = clampf(_subtitle_timer / fade, 0.0, 1.0)


func _on_stamina(current: float, maximum: float) -> void:
	var ratio := clampf(current / maxf(maximum, 0.001), 0.0, 1.0)
	_stamina_bar.value = ratio
	_stamina_bar.visible = ratio < 0.999
	_fill_style.bg_color = Color(0.9, 0.9, 0.9, 0.95).lerp(Color(0.95, 0.35, 0.2, 1.0), 1.0 - ratio)


func _short(value: int) -> String:
	if value >= 1_000_000:
		return "%.2fM" % (value / 1_000_000.0)
	if value >= 1_000:
		return "%.1fk" % (value / 1_000.0)
	return str(value)

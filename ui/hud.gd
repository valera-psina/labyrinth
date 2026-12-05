extends CanvasLayer
## Мини-HUD:
## - полоска выносливости (появляется, когда стамина не полная);
## - счётчик FPS/кадров/вызовов по клавише F3 (переключается).
##
## Живёт дочерним узлом игрока, данные берёт из группы "player".

## Клавиша переключения счётчика FPS.
@export var toggle_key: Key = KEY_F3

var _player: Node = null
var _fps_label: Label
var _stamina_bar: ProgressBar
var _fill_style: StyleBoxFlat


func _ready() -> void:
	layer = 100
	_build()
	_connect_player.call_deferred()


func _build() -> void:
	_fps_label = Label.new()
	_fps_label.position = Vector2(16, 12)
	_fps_label.add_theme_color_override("font_color", Color(0.85, 1.0, 0.85))
	_fps_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_fps_label.add_theme_constant_override("outline_size", 4)
	_fps_label.visible = false
	add_child(_fps_label)

	_stamina_bar = ProgressBar.new()
	_stamina_bar.show_percentage = false
	_stamina_bar.max_value = 1.0
	_stamina_bar.value = 1.0
	_stamina_bar.anchor_left = 0.5
	_stamina_bar.anchor_right = 0.5
	_stamina_bar.anchor_top = 1.0
	_stamina_bar.anchor_bottom = 1.0
	_stamina_bar.offset_left = -120.0
	_stamina_bar.offset_right = 120.0
	_stamina_bar.offset_top = -58.0
	_stamina_bar.offset_bottom = -50.0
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
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	_player = players[0]
	if _player.has_signal("stamina_changed"):
		_player.stamina_changed.connect(_on_stamina)
		_on_stamina(_player.get_stamina(), _player.max_stamina)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == toggle_key:
		_fps_label.visible = not _fps_label.visible
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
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

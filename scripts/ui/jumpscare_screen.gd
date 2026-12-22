extends CanvasLayer
## Финальный скример: при поимке игрока игра ставится на паузу, на весь экран
## показывается картинка на show_duration секунд, затем окно игры скрывается
## и выводится системное окно с ошибкой (эффект краша), после чего процесс
## завершается с кодом 1.

## Картинка скримера.
@export_file("*.png", "*.jpg", "*.webp") var scare_image_path: String = "res://assets/textures/end_screen/frame_0002.png"
## Сколько секунд показывать скример (реальное время, не зависит от паузы).
@export var show_duration: float = 1.0
## Заголовок системного окна с ошибкой.
@export var error_title: String = "Ошибка приложения"
## Текст системного окна с ошибкой.
@export_multiline var error_message: String = "Инструкция по адресу 0x0000000000000000 обратилась к памяти по адресу 0x0000000000000000.\nПамять не может быть прочитана.\n\nДля завершения программы нажмите «ОК»."

var _image: TextureRect
var _active := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 200
	visible = false
	_build()


func _build() -> void:
	var back := ColorRect.new()
	back.name = "Black"
	back.color = Color.BLACK
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)

	_image = TextureRect.new()
	_image.name = "ScareImage"
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_image)

	if not scare_image_path.is_empty() and ResourceLoader.exists(scare_image_path):
		_image.texture = load(scare_image_path) as Texture2D
	else:
		push_warning("JumpscareScreen: не найдена картинка " + scare_image_path)


## Запустить скример. Повторные вызовы игнорируются.
func trigger() -> void:
	if _active:
		return
	_active = true
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# Таймер идёт в реальном времени и работает на паузе.
	await get_tree().create_timer(show_duration, true, false, true).timeout
	_crash_and_quit()


func _crash_and_quit() -> void:
	# Сворачиваем окно игры, чтобы на экране осталось только окно с ошибкой.
	# (Скрыть главное окно средствами Window.visible нельзя — движок запрещает.)
	var window := get_window()
	if window != null:
		window.mode = Window.MODE_MINIMIZED
	OS.alert(error_message, error_title)
	get_tree().quit(1)


## Активен ли скример (для тестов/других систем).
func is_active() -> bool:
	return _active

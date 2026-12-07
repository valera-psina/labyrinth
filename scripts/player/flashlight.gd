extends Node3D
## Фонарик в руке: включение/выключение по клавише, инерция (sway) и покачивание (bobbing).
##
## Узел каждый кадр ставится по камере с сохранением своего «ручного» смещения,
## сверху добавляются:
## - sway: при повороте камеры фонарик слегка «убегает» в ту же сторону;
## - bobbing: лёгкое покачивание при ходьбе.
##
## Скрипт вешается на корень scenes/flashlight.tscn (внутри есть SpotLight3D).

## Клавиша включения/выключения.
@export var toggle_key: Key = KEY_F
## Включён ли фонарик при старте.
@export var starts_on: bool = true
## Узел света (если пусто — ищется SpotLight3D среди детей).
@export var light_path: NodePath

@export_group("Звук переключения")
## Файл щелчка (пусто — без звука).
@export_file("*.mp3", "*.wav", "*.ogg") var toggle_sound_path: String = "res://assets/audio/sfx/flashlight/flashlight-turn-off_fjvmtq4o.mp3"
## Громкость щелчка, дБ (отрицательные — тише).
@export var toggle_sound_db: float = -14.0
@export var toggle_pitch_min: float = 0.97
@export var toggle_pitch_max: float = 1.03

@export_group("Sway")
## Опережение: доля секунды, на которую фонарик «убегает» при повороте
## (0.05 при повороте 1 рад/с даёт ~0.05 рад ≈ 3°).
@export var sway_lead: float = 0.05
## Скорость сглаживания, больше — жёстче.
@export var sway_speed: float = 10.0
## Предел отклонения, радианы.
@export var sway_limit: float = 0.12

@export_group("Bobbing")
@export var bob_vertical_amplitude: float = 0.012
@export var bob_horizontal_amplitude: float = 0.008
## Циклов покачивания на метр пути.
@export var bob_frequency_per_meter: float = 0.5
@export var bob_lerp_speed: float = 8.0

var _camera: Camera3D
var _player: CharacterBody3D
var _light: SpotLight3D
var _sound: AudioStreamPlayer
var _base_in_camera := Transform3D.IDENTITY
var _prev_yaw := 0.0
var _prev_pitch := 0.0
var _sway := Vector2.ZERO
var _bob_phase := 0.0
var _bob_amount := 0.0
var _on := true


func _ready() -> void:
	_camera = _find_camera()
	if _camera == null:
		push_warning("Flashlight: камера не найдена, фонарик не будет следовать за обзором.")
		return

	_light = get_node_or_null(light_path) as SpotLight3D
	if _light == null:
		_light = find_child("SpotLight3D", true, false) as SpotLight3D

	_player = _find_player()

	# «Ручное» смещение фонарика относительно камеры (из сцены игрока).
	_base_in_camera = _camera.transform.affine_inverse() * transform
	top_level = true

	_prev_yaw = _camera.global_rotation.y
	_prev_pitch = _camera.global_rotation.x

	_sound = AudioStreamPlayer.new()
	_sound.name = "ToggleSound"
	if AudioServer.get_bus_index("SFX") >= 0:
		_sound.bus = "SFX"
	add_child(_sound)
	if not toggle_sound_path.is_empty() and ResourceLoader.exists(toggle_sound_path):
		_sound.stream = load(toggle_sound_path) as AudioStream
	else:
		push_warning("Flashlight: звук переключения не найден: " + toggle_sound_path)

	_set_on(starts_on, false)
	_update_transform(Vector3.ZERO, Basis())


func _find_camera() -> Camera3D:
	var parent := get_parent()
	if parent != null:
		var cam := parent.get_node_or_null("Camera3D") as Camera3D
		if cam != null:
			return cam
	return get_viewport().get_camera_3d()


func _find_player() -> CharacterBody3D:
	var node: Node = get_parent()
	while node != null:
		if node is CharacterBody3D:
			return node
		node = node.get_parent()
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return null
	return players[0] as CharacterBody3D


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == toggle_key:
		_set_on(not _on)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _camera == null:
		return

	# --- sway: фонарик опережает поворот камеры ---
	var yaw := _camera.global_rotation.y
	var pitch := _camera.global_rotation.x
	var dyaw := angle_difference(_prev_yaw, yaw)
	var dpitch := _prev_pitch - pitch
	_prev_yaw = yaw
	_prev_pitch = pitch

	var safe_delta := maxf(delta, 0.0001)
	var yaw_rate := dyaw / safe_delta
	var pitch_rate := dpitch / safe_delta
	var target := Vector2(yaw_rate, pitch_rate) * sway_lead
	target = target.limit_length(sway_limit)
	_sway = _sway.lerp(target, 1.0 - exp(-sway_speed * delta))

	# --- bobbing: покачивание при ходьбе ---
	var speed := 0.0
	var grounded := false
	if _player != null:
		speed = Vector2(_player.velocity.x, _player.velocity.z).length()
		grounded = _player.is_on_floor()
	var amount_target := clampf((speed - 0.5) / 4.0, 0.0, 1.0) if grounded else 0.0
	_bob_amount = lerpf(_bob_amount, amount_target, 1.0 - exp(-bob_lerp_speed * delta))
	_bob_phase += speed * bob_frequency_per_meter * delta * TAU

	var bob := Vector3(
		cos(_bob_phase * 0.5) * bob_horizontal_amplitude,
		sin(_bob_phase) * bob_vertical_amplitude,
		0.0) * _bob_amount

	var sway_basis := Basis(Vector3.UP, _sway.x) * Basis(Vector3.RIGHT, _sway.y)
	_update_transform(bob, sway_basis)


## Ставим фонарик по камере + смещение руки + sway/bob.
func _update_transform(bob: Vector3, sway_basis: Basis) -> void:
	if _camera == null:
		return
	var cam := _camera.global_transform
	var basis := cam.basis * sway_basis * _base_in_camera.basis
	var origin := cam.origin + cam.basis * (_base_in_camera.origin + bob)
	global_transform = Transform3D(basis, origin)


func _set_on(value: bool, play_sound: bool = true) -> void:
	_on = value
	if _light != null:
		_light.visible = value
	if play_sound and _sound != null and _sound.stream != null:
		_sound.volume_db = toggle_sound_db
		_sound.pitch_scale = randf_range(toggle_pitch_min, toggle_pitch_max)
		_sound.play()


## Включён ли фонарик.
func is_on() -> bool:
	return _on


## Переключить (например, из другого скрипта).
func toggle() -> void:
	_set_on(not _on)

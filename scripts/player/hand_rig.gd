extends Node3D
## Держатель предмета в руках.
## Каждый кадр ставится по камере с ручным смещением, добавляет sway
## (слегка опережает поворот камеры) и bobbing (покачивание при ходьбе).
## Предметы из инвентаря инстанцируются как дети этого узла.

@export var sway_lead: float = 0.05
@export var sway_speed: float = 10.0
@export var sway_limit: float = 0.12

@export var bob_vertical_amplitude: float = 0.012
@export var bob_horizontal_amplitude: float = 0.008
@export var bob_frequency_per_meter: float = 0.5
@export var bob_lerp_speed: float = 8.0

## Базовое положение рук относительно камеры.
@export var base_offset: Vector3 = Vector3(0.26, -0.32, -0.49)

var _camera: Camera3D
var _player: CharacterBody3D
var _base_in_camera := Transform3D.IDENTITY
var _prev_yaw := 0.0
var _prev_pitch := 0.0
var _sway := Vector2.ZERO
var _bob_phase := 0.0
var _bob_amount := 0.0


func _ready() -> void:
	_camera = _find_camera()
	_player = _find_player()
	_base_in_camera = Transform3D(Basis(), base_offset)
	top_level = true
	if _camera != null:
		_prev_yaw = _camera.global_rotation.y
		_prev_pitch = _camera.global_rotation.x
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
	return null


func _process(delta: float) -> void:
	if _camera == null:
		return

	var yaw := _camera.global_rotation.y
	var pitch := _camera.global_rotation.x
	var dyaw := angle_difference(_prev_yaw, yaw)
	var dpitch := _prev_pitch - pitch
	_prev_yaw = yaw
	_prev_pitch = pitch

	var safe_delta := maxf(delta, 0.0001)
	var target := Vector2(dyaw / safe_delta, dpitch / safe_delta) * sway_lead
	target = target.limit_length(sway_limit)
	_sway = _sway.lerp(target, 1.0 - exp(-sway_speed * delta))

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


func _update_transform(bob: Vector3, sway_basis: Basis) -> void:
	var cam := _camera.global_transform
	var basis := cam.basis * sway_basis * _base_in_camera.basis
	var origin := cam.origin + cam.basis * (_base_in_camera.origin + bob)
	global_transform = Transform3D(basis, origin)

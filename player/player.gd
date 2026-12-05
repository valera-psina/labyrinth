extends CharacterBody3D
## Передвижение от первого лица в стиле Valve (Quake-подобная физика):
## - трение/разгон/торможение действуют ТОЛЬКО на земле;
## - в воздухе горизонтальная скорость сохраняется, направление меняется
##   лишь слабым air-accel (нельзя развернуться на 180° мгновенно);
## - присед на CTRL.

# --- Скорость / ускорение ---
@export var speed: float = 5.0                 # обычная скорость бега
@export var crouch_speed: float = 2.5          # скорость в приседе
@export var sprint_multiplier: float = 1.6
@export var accel: float = 60.0                # земное ускорение (Valve: 10)
@export var air_accel: float = 2.0             # слабое ускорение в воздухе
@export var friction: float = 10.0             # земное трение (Valve: 5.2)
@export var stop_speed: float = 2.0            # ниже этой скорости трение не гасит (для bunny-hop)

# --- Прыжок / гравитация ---
@export var jump_velocity: float = 4.5
@export var gravity_scale: float = 1.0

# --- Присед ---
@export var stand_height: float = 1.8          # высота капсулы стоя
@export var crouch_height: float = 1.1         # высота капсулы сидя
@export var stand_eye: float = 1.6             # высота глаз стоя
@export var crouch_eye: float = 0.9            # высота глаз сидя
@export var crouch_transition_speed: float = 12.0

@export var mouse_sensitivity: float = 0.0025

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var collision: CollisionShape3D = $CollisionShape3D
@onready var cam_effects: CameraEffects = $Head/CameraEffects

var _crouching := false
var _capsule: CapsuleShape3D
var _base_gravity: float


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_capsule = collision.shape as CapsuleShape3D
	_base_gravity = get_gravity().length()
	# подключаем камеру-эффекты (Camera Overhaul-стиль) к этому игроку
	cam_effects.body = self
	cam_effects.head = head
	cam_effects.camera = camera


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clampf(head.rotation.x, -deg_to_rad(89.0), deg_to_rad(89.0))

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	_update_crouch(delta)

	# Гравитация
	if not is_on_floor():
		velocity += get_gravity() * gravity_scale * delta

	# Прыжок (в приседе — тоже можно)
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	# Направление ввода относительно взгляда игрока
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	# Целевая скорость
	var target_speed := speed
	if _crouching:
		target_speed = crouch_speed
	elif Input.is_action_pressed("sprint") and not _crouching:
		target_speed *= sprint_multiplier

	if is_on_floor():
		# --- Земля: классическая модель Quake (ApplyFriction + Accelerate) ---
		_apply_friction(delta)
		_accelerate(direction, target_speed, accel, delta)
	else:
		# --- Воздух: трения нет, скорость сохраняется ---
		# Игрок НЕ может свободно менять направление и скорость в полёте:
		# air-accel очень мал и работает только вдоль текущего вектора ввода.
		if direction:
			_air_strafe(direction, air_accel, delta)

	move_and_slide()

	# эффекты камеры — после физшага, чтобы использовать итоговые velocity/grounded
	cam_effects.apply()


## Quake-style friction: гасит горизонтальную скорость на земле
func _apply_friction(delta: float) -> void:
	var vel_xz := Vector2(velocity.x, velocity.z)
	var speed_xz := vel_xz.length()
	if speed_xz <= 0.001:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var control := maxf(speed_xz, stop_speed)
	var drop := control * friction * delta
	var new_speed := maxf(speed_xz - drop, 0.0) / speed_xz
	velocity.x = vel_xz.x * new_speed
	velocity.z = vel_xz.y * new_speed


## Quake-style accelerate: разгон к целевой скорости с ограничением по величине
func _accelerate(direction: Vector3, target_speed: float, a: float, delta: float) -> void:
	if direction == Vector3.ZERO:
		return
	var add := direction * target_speed - Vector3(velocity.x, 0, velocity.z)
	var max_add := a * delta
	if add.length() > max_add:
		add = add.normalized() * max_add
	velocity.x += add.x
	velocity.z += add.z


## Слабое «воздушное руление»: чуть-чуть доворачивает скорость к направлению ввода,
## но не позволяет ни резко развернуться, ни раскачать скорость до максимальной.
func _air_strafe(direction: Vector3, a: float, delta: float) -> void:
	var vel_xz := Vector3(velocity.x, 0, velocity.z)
	if vel_xz.length_squared() < 0.0001:
		# Если горизонтальной скорости почти нет (например, прыжок с места),
		# даём минимальный контроль, чтобы игрок не летел строго вертикально.
		velocity.x += direction.x * a * delta
		velocity.z += direction.z * a * delta
		return
	# Проекция ввода на текущее направление движения + маленькая перпендикулярная часть
	var fwd := vel_xz.normalized()
	var w := direction.dot(fwd)
	var perp := (direction - fwd * w).limit_length(1.0)
	var new_vel := vel_xz + (fwd * w + perp * 0.5) * a * delta
	velocity.x = new_vel.x
	velocity.z = new_vel.z


## Присед с плавной сменой высоты капсулы и глаз
func _update_crouch(delta: float) -> void:
	_crouching = Input.is_action_pressed("crouch")

	var t := clampf(crouch_transition_speed * delta, 0.0, 1.0)
	var target_shape_h: float = crouch_height if _crouching else stand_height
	var target_eye_y: float = crouch_eye if _crouching else stand_eye

	# Высота capsule = радиус*2 + длина; Godot хранит total height в shape.height
	_capsule.height = lerpf(_capsule.height, target_shape_h, t)
	collision.position.y = lerpf(collision.position.y, _capsule.height * 0.5, t)
	head.position.y = lerpf(head.position.y, target_eye_y, t)

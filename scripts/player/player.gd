extends CharacterBody3D
## Сигнал для UI (полоска выносливости). current/maximum в тех же единицах.
signal stamina_changed(current: float, maximum: float)

## Передвижение от первого лица в стиле Valve (Quake-подобная физика):
## - трение/разгон/торможение действуют ТОЛЬКО на земле;
## - в воздухе горизонтальная скорость сохраняется, направление меняется
##   лишь слабым air-accel (нельзя развернуться на 180° мгновенно);
## - присед на CTRL.
##
## Камера обновляется каждый кадр (а не 60 раз в секунду): позиция глаз
## интерполируется между двумя последними физшагами через
## Engine.get_physics_interpolation_fraction(), а поворот от мыши применяется
## сразу. Иначе на мониторе 120/165 Гц картинка «шагает» и выглядит как шлейф.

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

# --- Камера ---
## Дальняя плоскость отсечения: всё дальше не рисуется (туман всё равно скрывает).
@export var camera_far: float = 90.0

# --- Выносливость (стамина) ---
@export_group("Stamina")
@export var max_stamina: float = 6.0           # секунд спринта с полной шкалой
@export var stamina_drain: float = 2.5         # расход в секунду при спринте
@export var stamina_regen: float = 1.6         # восстановление в секунду
@export var stamina_regen_delay: float = 0.8   # пауза перед восстановлением, сек
@export var stamina_recover: float = 2.0       # сколько нужно набрать после полного истощения
@export var min_stamina_to_start: float = 1.0  # порог для старта спринта (анти-спам)
@export var jump_stamina_cost: float = 1.0     # расход выносливости за один прыжок

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var collision: CollisionShape3D = $CollisionShape3D
@onready var cam_effects: CameraEffects = $Head/CameraEffects

var _crouching := false
var _capsule: CapsuleShape3D
var _base_gravity: float

# --- Взгляд ---
var _yaw := 0.0                                 # горизонтальный поворот (радианы)
var _pitch := 0.0                               # вертикальный поворот (радианы)
var _eye_height: float = stand_eye              # текущая высота глаз (присед)

# --- Интерполяция позиции камеры между физшагами ---
var _prev_body_pos := Vector3.ZERO
var _curr_body_pos := Vector3.ZERO

# --- Выносливость ---
var _stamina := 0.0
var _stamina_hold := 0.0
var _exhausted := false
var _sprinting := false
var _stamina_sent := -1.0


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	add_to_group("player")
	_capsule = collision.shape as CapsuleShape3D
	_base_gravity = get_gravity().length()
	# подключаем камеру-эффекты (Camera Overhaul-стиль) к этому игроку
	cam_effects.body = self
	cam_effects.head = head
	cam_effects.camera = camera

	_stamina = max_stamina
	camera.far = camera_far
	_yaw = rotation.y
	_eye_height = stand_eye
	head.rotation = Vector3(_pitch, _yaw, 0.0)
	_prev_body_pos = global_position
	_curr_body_pos = global_position
	stamina_changed.emit(_stamina, max_stamina)

	# Страховка: если узел шагов потерялся из сцены — создаём на лету,
	# чтобы звук шагов не отваливался.
	if get_node_or_null("Footsteps") == null:
		var steps: Node = preload("res://scripts/player/footsteps.gd").new()
		steps.name = "Footsteps"
		add_child(steps)


## Если окно теряет фокус (alt-tab и т.п.) с зажатым Shift, Godot может
## не получить событие отпускания — и спринт «залипает». Отпускаем все действия.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN \
			or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_release_all_actions()


func _release_all_actions() -> void:
	for action in InputMap.get_actions():
		if InputMap.action_get_events(action).size() > 0:
			Input.action_release(action)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# Мышь запоминаем, а не крутим узлы: применяем в _apply_view() каждый кадр,
		# чтобы обзор не квантовался по 60 Гц.
		_yaw -= event.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - event.relative.y * mouse_sensitivity,
				-deg_to_rad(89.0), deg_to_rad(89.0))

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Каждый отрисованный кадр: интерполируем позицию глаз между физшагами
## и применяем поворот от мыши + эффекты камеры.
func _process(delta: float) -> void:
	_apply_view(delta)


func _apply_view(delta: float) -> void:
	var frac := Engine.get_physics_interpolation_fraction()

	# высота глаз сглаживается на частоте кадров — капсула остаётся в физике
	var target_eye := crouch_eye if _crouching else stand_eye
	_eye_height = lerpf(_eye_height, target_eye, 1.0 - exp(-crouch_transition_speed * delta))

	head.global_position = _prev_body_pos.lerp(_curr_body_pos, frac) \
			+ Vector3(0.0, _eye_height, 0.0)
	head.rotation = Vector3(_pitch, _yaw, 0.0)

	cam_effects.apply(delta)


func _physics_process(delta: float) -> void:
	_update_crouch(delta)

	# Гравитация
	if not is_on_floor():
		velocity += get_gravity() * gravity_scale * delta

	# Прыжок (в приседе — тоже можно)
	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity
		_spend_stamina(jump_stamina_cost)

	# Направление ввода относительно взгляда игрока (yaw берём из мыши,
	# а не из поворота тела — тело больше не крутится)
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var look_basis := Basis(Vector3.UP, _yaw)
	var direction := (look_basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	# --- Спринт и выносливость ---
	var wants_sprint := Input.is_action_pressed("sprint") and not _crouching \
			and input_dir != Vector2.ZERO and is_on_floor()
	_update_stamina(delta, wants_sprint)

	# Целевая скорость
	var target_speed := speed
	if _crouching:
		target_speed = crouch_speed
	elif _sprinting:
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

	# запоминаем позицию тела для интерполяции на кадре
	_prev_body_pos = _curr_body_pos
	_curr_body_pos = global_position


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


## Quake-style accelerate: разгон к целевой скорости с ограничением по величине.
## Лимит прибавки привязан к трению, иначе терминальная скорость упирается
## в accel/friction и спринт работает только чуть-чуть (было 6 м/с вместо 10).
func _accelerate(direction: Vector3, target_speed: float, a: float, delta: float) -> void:
	if direction == Vector3.ZERO:
		return
	var add := direction * target_speed - Vector3(velocity.x, 0, velocity.z)
	var max_add := maxf(a, target_speed * friction * 1.3) * delta
	if add.length() > max_add:
		add = add.normalized() * max_add
	velocity.x += add.x
	velocity.z += add.z


## Выносливость: расход при спринте, пауза и восстановление в покое.
func _update_stamina(delta: float, wants_sprint: bool) -> void:
	var can_start := _stamina >= min_stamina_to_start
	_sprinting = wants_sprint and not _exhausted and (can_start or _sprinting) and _stamina > 0.0

	if _sprinting:
		_stamina = maxf(_stamina - stamina_drain * delta, 0.0)
		_stamina_hold = stamina_regen_delay
		if _stamina <= 0.0:
			_exhausted = true
			_sprinting = false
	else:
		_stamina_hold = maxf(_stamina_hold - delta, 0.0)
		if _stamina_hold <= 0.0:
			_stamina = minf(_stamina + stamina_regen * delta, max_stamina)
		if _exhausted and _stamina >= stamina_recover:
			_exhausted = false

	if absf(_stamina - _stamina_sent) > 0.01:
		_stamina_sent = _stamina
		stamina_changed.emit(_stamina, max_stamina)


## Разовый расход выносливости (прыжок и т.п.): не уходит в минус,
## откладывает восстановление, при полном истощении включает выдох.
func _spend_stamina(amount: float) -> void:
	if amount <= 0.0:
		return
	_stamina = maxf(_stamina - amount, 0.0)
	_stamina_hold = stamina_regen_delay
	if _stamina <= 0.0:
		_exhausted = true
		_sprinting = false


## Текущая выносливость (для UI).
func get_stamina() -> float:
	return _stamina


## Отношение 0..1 (для полоски).
func get_stamina_ratio() -> float:
	return _stamina / maxf(max_stamina, 0.001)


func is_sprinting() -> bool:
	return _sprinting


func is_exhausted() -> bool:
	return _exhausted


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


## Присед: плавная смена высоты капсулы и позиции коллизии (глаза — в _apply_view)
func _update_crouch(delta: float) -> void:
	_crouching = Input.is_action_pressed("crouch")

	var t := clampf(crouch_transition_speed * delta, 0.0, 1.0)
	var target_shape_h: float = crouch_height if _crouching else stand_height

	# Высота capsule = радиус*2 + длина; Godot хранит total height в shape.height
	_capsule.height = lerpf(_capsule.height, target_shape_h, t)
	collision.position.y = lerpf(collision.position.y, _capsule.height * 0.5, t)

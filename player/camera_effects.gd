extends Node
class_name CameraEffects
## Камера-эффекты в стиле мода Camera Overhaul (Minecraft) + покачивание при ходьбе.
## Вешается как дочерний узел Head, влияет на трансформ камеры через смещения
## (position_offset / rotation_offset), которые сам же и применяет каждый кадр.
## Вызывается из player.gd::_process() (а не из физики) — на мониторах 120+ Гц
## эффекты должны жить на частоте отрисовки, иначе камера «шагает».
##
## - Strafing/повороты -> наклон камеры вбок (roll)
## - Прыжок/падение/движение вперёд-назад -> влияние на тангаж (pitch)
## - Ходьба -> покачивание: вверх-вниз + лёгкий сдвиг вбок; в НИЖНЕЙ точке качания
##   камера слегка наклоняется влево/вправо (roll синхронизирован с вертикалью)

# ---------- Ссылки, задаются из player.gd ----------
var body: CharacterBody3D          # Player (CharacterBody3D)
var head: Node3D                   # Head — источник yaw
var camera: Camera3D               # сама камера

# ---------- Roll: наклон при стрейфе и поворотах ----------
@export_group("Roll (strafe / turn)")
@export var strafe_roll_strength := 1.0        # градусы на 1 м/с боковой скорости
@export var turn_roll_strength := 0.6          # градусы на рад/с горизонтали мыши
@export var max_roll_degrees := 1.0            # предел наклона
@export var roll_speed := 4.0                  # резкость следования (valve-ish)

# ---------- Pitch: движение вперёд/назад, прыжок/падение ----------
@export_group("Pitch (move / air)")
@export var forward_pitch_strength := 0.4      # градусы на 1 м/с продольной скорости
@export var air_pitch_strength := 0.01         # градусы на 1 м/с вертикальной скорости
@export var max_pitch_degrees := 5.0
@export var pitch_speed := 7.0

# ---------- Bob: покачивание при ходьбе ----------
@export_group("View bob")
@export var bob_frequency_cycles_per_meter := 0.5  # циклов качания на метр пути
@export var bob_vertical_amplitude := 0.025         # вверх-вниз, м
@export var bob_horizontal_amplitude := 0.01        # влево-вправо, м
@export var bob_roll_amplitude := 0.25              # наклон в нижней точке, градусы
@export var bob_lerp_speed := 10.0                  # плавное затухание/наращивание

# ---------- FOV kick (приятный довесок) ----------
@export_group("FOV kick")
@export var land_fov_kick := 4.0    # расширение FOV при приземлении
@export var fov_return_speed := 6.0

var _base_fov := 75.0

# ---------- Состояние ----------
var _roll := 0.0
var _pitch := 0.0
var _bob_phase := 0.0
var _bob_amount := 0.0
var _prev_vel_y := 0.0
var _fov_kick := 0.0


func _ready() -> void:
	if camera != null:
		_base_fov = camera.fov
	# расчёт ведёт player.gd через apply() каждый кадр — собственных
	# процессов у узла нет, чтобы не считать дважды
	set_process(false)
	set_physics_process(false)


## Вызывается из player.gd::_process() каждый отрисованный кадр.
## delta — кадровая (не физическая): эффекты должны быть плавными на 120+ Гц.
func apply(delta: float) -> void:
	_step(delta)


func _step(delta: float) -> void:
	if body == null or head == null or camera == null:
		return

	# --- источники данных ---
	var vel := body.velocity
	var local_vel: Vector3 = head.global_transform.basis.inverse() * vel
	var horiz_speed := Vector2(vel.x, vel.z).length()
	var grounded := body.is_on_floor()

	# --- приземление -> FOV kick ---
	if grounded and _prev_vel_y < -6.0:
		_fov_kick += clampf(-_prev_vel_y * 0.4, 0.0, land_fov_kick)
	_prev_vel_y = vel.y

	# --- Roll: стрейф + скорость поворота мыши ---
	var mouse_x := Input.get_last_mouse_velocity().x / maxf(1.0, float(DisplayServer.window_get_size().x))
	var target_roll := clampf(
		local_vel.x * strafe_roll_strength + mouse_x * turn_roll_strength * 60.0,
		-max_roll_degrees, max_roll_degrees)
	_roll = lerp_angle(_roll, deg_to_rad(target_roll), 1.0 - exp(-roll_speed * delta))

	# --- Pitch: продольная скорость + вертикальная в воздухе ---
	var target_pitch := clampf(
		-local_vel.z * forward_pitch_strength + (0.0 if grounded else vel.y * air_pitch_strength),
		-max_pitch_degrees, max_pitch_degrees)
	_pitch = lerp_angle(_pitch, deg_to_rad(target_pitch), 1.0 - exp(-pitch_speed * delta))

	# --- Bob: фаза привязана к пройденному пути (стабильно при любых скоростях) ---
	var target_bob := clampf(horiz_speed / 5.0, 0.0, 1.0) if grounded else 0.0
	_bob_amount = lerpf(_bob_amount, target_bob, 1.0 - exp(-bob_lerp_speed * delta))
	_bob_phase += horiz_speed * bob_frequency_cycles_per_meter * delta * TAU

	# вертикаль на полной частоте (две "ступни" за цикл);
	# горизонталь и наклон — на половине: максимум roll совпадает с НИЖНЕЙ точкой вертикали
	var bob_v := -cos(_bob_phase) * bob_vertical_amplitude * _bob_amount
	var bob_h := sin(_bob_phase * 0.5) * bob_horizontal_amplitude * _bob_amount
	var bob_r := sin(_bob_phase * 0.5) * deg_to_rad(bob_roll_amplitude) * _bob_amount

	# --- FOV kick ---
	_fov_kick = lerpf(_fov_kick, 0.0, 1.0 - exp(-fov_return_speed * delta))
	camera.fov = _base_fov + _fov_kick

	# --- применяем всё к камере ---
	# база = Head (уже содержит yaw+pitch игрока и высоту глаз при приседе),
	# поверх — локальные смещения/довороты эффектов
	camera.transform = Transform3D(
		Basis(Vector3(0, 0, 1), _roll + bob_r)
		* Basis(Vector3(1, 0, 0), _pitch),
		Vector3(bob_h, bob_v, 0.0)
	)

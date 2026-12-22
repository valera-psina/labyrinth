extends StaticBody3D
## Предмет, лежащий в мире: медленно вращается, слегка покачивается,
## подсвечивается ореолом (аддитивный билборд) и мягким светом,
## подбирается системой подбора (группа "pickup").

## Что это за предмет.
@export var item: ItemData
## Скорость вращения, рад/с.
@export var spin_speed: float = 1.4
## Амплитуда покачивания, м.
@export var bob_height: float = 0.035

@export_group("Ореол")
@export var halo_enabled: bool = true
## Размер ореола, м.
@export var halo_size: float = 0.8
## Базовая прозрачность ореола.
@export var halo_alpha: float = 0.5
## Высота ореола относительно предмета.
@export var halo_height: float = 0.06
## Свой цвет ореола; если альфа 0 — берётся цвет предмета.
@export var halo_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## Виден ли ореол сквозь стены.
@export var halo_through_walls: bool = false
## Пульсация яркости ореола (0 — ровно).
@export var halo_pulse: float = 0.18

@export_group("Свет")
@export var light_enabled: bool = true
@export var light_energy: float = 0.7
@export var light_range: float = 1.5

var _base_y := 0.0
var _time := 0.0
var _halo_material: StandardMaterial3D
var _halo: MeshInstance3D
var _light: OmniLight3D
var _base_alpha := 0.0


func _ready() -> void:
	add_to_group("pickup")
	_base_y = position.y
	_time = randf() * TAU
	_build_halo()
	_build_light()


## Поставить предмет в мировую точку уже после добавления в сцену
## (например, при выбрасывании из инвентаря): запоминаем новую высоту,
## чтобы покачивание считалось от неё, а не от старой позиции.
func place_at(world_pos: Vector3) -> void:
	global_position = world_pos
	_base_y = position.y


func _process(delta: float) -> void:
	_time += delta
	rotation.y += spin_speed * delta
	position.y = _base_y + sin(_time * 2.0) * bob_height

	var pulse := 1.0 + sin(_time * 2.4) * halo_pulse
	if _halo_material != null:
		var k := clampf(_base_alpha * pulse, 0.0, 1.0)
		var tint := _halo_tint()
		_halo_material.albedo_color = Color(tint.r * k, tint.g * k, tint.b * k, 1.0)
	if _light != null:
		_light.light_energy = maxf(light_energy * pulse, 0.0)


func _halo_tint() -> Color:
	if halo_color.a > 0.0:
		return halo_color
	if item != null:
		return item.color
	return Color(1.0, 1.0, 1.0, 1.0)


func _build_halo() -> void:
	if not halo_enabled:
		return

	# Затухание делаем в RGB (а не в альфе): аддитивное смешивание
	# гарантированно даёт круглый мягкий ореол, без квадрата от квада.
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(0.35, 0.35, 0.35, 1.0),
		Color(0.0, 0.0, 0.0, 1.0),
	])

	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 128
	texture.height = 128

	var tint := _halo_tint()
	_base_alpha = halo_alpha
	_halo_material = StandardMaterial3D.new()
	_halo_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_halo_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_halo_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_halo_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_halo_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_halo_material.albedo_texture = texture
	_halo_material.albedo_color = Color(tint.r * _base_alpha, tint.g * _base_alpha, tint.b * _base_alpha, 1.0)
	_halo_material.no_depth_test = halo_through_walls
	_halo_material.disable_receive_shadows = true

	var quad := QuadMesh.new()
	quad.size = Vector2(halo_size, halo_size)

	_halo = MeshInstance3D.new()
	_halo.name = "Halo"
	_halo.mesh = quad
	_halo.material_override = _halo_material
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_halo.position = Vector3(0.0, halo_height, 0.0)
	add_child(_halo)


func _build_light() -> void:
	if not light_enabled:
		return
	var tint := _halo_tint()
	_light = OmniLight3D.new()
	_light.name = "Glow"
	_light.light_color = tint
	_light.light_energy = light_energy
	_light.omni_range = light_range
	_light.omni_attenuation = 1.2
	_light.shadow_enabled = false
	_light.position = Vector3(0.0, halo_height + 0.1, 0.0)
	add_child(_light)

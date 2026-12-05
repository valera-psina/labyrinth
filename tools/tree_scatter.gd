@tool
extends Node3D
## Раскидывает деревья и кусты (пресеты Cosmo Tree Gen) по террейну Terrain3D.
##
## Деревья и кусты настраиваются отдельно: свои пресеты, количество, плотность,
## масштаб. Для деревьев можно включить коллизию (цилиндр по стволу).
## Картинка рисуется через MultiMeshInstance3D (1-2 draw call на тип),
## коллизии — одним StaticBody3D со множеством CylinderShape3D.
##
## Порядок:
## 1. Terrain Path должен указывать на Terrain3D.
## 2. В Tree Presets / Bush Presets добавь пресеты из res://presets/.
## 3. Задай Tree Count / Bush Count и нажми "Scatter" в инспекторе.
## 4. "Clear" удаляет всё сгенерированное.

const GENERATED_PREFIX := "Scatter_"
const COLLISION_PREFIX := "Collision_"
const MAX_ATTEMPTS_PER_INSTANCE := 40

@export_group("Terrain")
@export var terrain_path: NodePath = ^"../Terrain3D"
@export var use_terrain_bounds: bool = true
@export var area_center: Vector2 = Vector2.ZERO
@export var area_size: Vector2 = Vector2(1024.0, 1024.0)

@export_group("Trees")
@export var tree_presets: Array[CosmoTreePreset] = []
@export_range(0, 20000, 1) var tree_count: int = 500
@export var tree_min_spacing: float = 7.0
@export var tree_scale_min: float = 0.9
@export var tree_scale_max: float = 1.4
@export var tree_sink: float = 0.15
## Коллизия ствола (обязательна для Slender-геймплея).
@export var tree_collision: bool = true
## Радиус коллизии ствола в метрах (до масштабирования дерева).
@export var tree_collision_radius: float = 0.4
## Какая часть высоты дерева перекрывается коллизией (0.6 = 60%).
@export var tree_collision_height_ratio: float = 0.65
@export var tree_cast_shadows: bool = true

@export_group("Bushes")
@export var bush_presets: Array[CosmoTreePreset] = []
@export_range(0, 20000, 1) var bush_count: int = 1200
@export var bush_min_spacing: float = 3.0
@export var bush_scale_min: float = 0.6
@export var bush_scale_max: float = 1.1
@export var bush_sink: float = 0.1
@export var bush_collision: bool = false
@export var bush_cast_shadows: bool = false

@export_group("Common")
@export var max_slope_degrees: float = 30.0
@export var random_seed: int = 1

@export_tool_button("Scatter", "Reload") var _scatter_action: Callable = scatter
@export_tool_button("Clear", "Clear") var _clear_action: Callable = clear_generated


## Сгенерировать раскладку. Можно звать из кода: TreeScatter.scatter().
func scatter() -> void:
	var terrain := _get_terrain()
	if terrain == null:
		push_error("TreeScatter: не найден Terrain3D (проверь Terrain Path).")
		return
	var data: Object = terrain.get("data")
	if data == null or data.get_region_count() == 0:
		push_error("TreeScatter: у террейна нет загруженных регионов.")
		return

	clear_generated()

	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed

	var bounds := _terrain_bounds(terrain, data)
	var slope_cos: float = cos(deg_to_rad(max_slope_degrees))

	_scatter_group(data, bounds, slope_cos, rng, "tree", tree_presets, tree_count,
		tree_min_spacing, tree_scale_min, tree_scale_max, tree_sink,
		tree_collision, tree_collision_radius, tree_collision_height_ratio, tree_cast_shadows)
	_scatter_group(data, bounds, slope_cos, rng, "bush", bush_presets, bush_count,
		bush_min_spacing, bush_scale_min, bush_scale_max, bush_sink,
		bush_collision, tree_collision_radius, tree_collision_height_ratio, bush_cast_shadows)


## Удалить всё, что создал Scatter.
func clear_generated() -> void:
	for child in get_children():
		var n := String(child.name)
		if n.begins_with(GENERATED_PREFIX) or n.begins_with(COLLISION_PREFIX):
			remove_child(child)
			child.free()


func _get_terrain() -> Node:
	if not terrain_path.is_empty():
		var node := get_node_or_null(terrain_path)
		if node != null:
			return node
	return get_tree().root.find_child("Terrain3D", true, false) if is_inside_tree() else null


## Границы карты по загруженным регионам (мировые XZ).
func _terrain_bounds(terrain: Node, data: Object) -> Dictionary:
	var region_size: float = float(terrain.get("region_size"))
	var locs: Array = data.get_region_locations()
	var min_l := Vector2i(1 << 30, 1 << 30)
	var max_l := Vector2i(-(1 << 30), -(1 << 30))
	for l in locs:
		min_l.x = mini(min_l.x, int(l.x))
		min_l.y = mini(min_l.y, int(l.y))
		max_l.x = maxi(max_l.x, int(l.x))
		max_l.y = maxi(max_l.y, int(l.y))
	return {
		"min": Vector2(min_l.x * region_size, min_l.y * region_size),
		"max": Vector2((max_l.x + 1) * region_size, (max_l.y + 1) * region_size),
	}


func _scatter_group(data: Object, bounds: Dictionary, slope_cos: float, rng: RandomNumberGenerator,
		prefix: String, presets: Array[CosmoTreePreset], count: int, spacing: float,
		scale_min: float, scale_max: float, sink: float,
		collision: bool, collision_radius: float, collision_height_ratio: float, shadow: bool) -> void:
	if count <= 0 or presets.is_empty():
		return

	var kinds: Array = []
	for preset in presets:
		if preset == null or not preset.is_valid():
			continue
		var mesh: Mesh = _build_mesh(preset)
		if mesh != null:
			kinds.append({"mesh": mesh, "name": preset.resource_path.get_file().get_basename()})
	if kinds.is_empty():
		push_warning("TreeScatter: для группы '%s' не удалось построить меши." % prefix)
		return

	var transforms := _sample_transforms(data, bounds, slope_cos, count, spacing, scale_min, scale_max, sink, rng)
	if transforms.is_empty():
		push_warning("TreeScatter: для группы '%s' не нашлось точек." % prefix)
		return

	var buckets: Array = []
	for i in kinds.size():
		buckets.append([])
	for i in transforms.size():
		buckets[i % kinds.size()].append(transforms[i])

	var collisions: Array = []
	for i in kinds.size():
		if buckets[i].is_empty():
			continue
		_spawn_mesh("%s%s_%s" % [GENERATED_PREFIX, prefix, kinds[i]["name"]], kinds[i]["mesh"], buckets[i], shadow)
		if collision:
			collisions.append_array(buckets[i])

	if collision and not collisions.is_empty():
		_spawn_collisions("%s%s" % [COLLISION_PREFIX, prefix], collisions,
			kinds[0]["mesh"].get_aabb().size.y, collision_radius, collision_height_ratio)


## Случайные точки на террейне с учётом границ, уклона и минимальной дистанции.
func _sample_transforms(data: Object, bounds: Dictionary, slope_cos: float, count: int,
		spacing: float, scale_min: float, scale_max: float, sink: float,
		rng: RandomNumberGenerator) -> Array:
	var area_min: Vector2 = bounds["min"]
	var area_max: Vector2 = bounds["max"]
	if not use_terrain_bounds:
		area_min = (area_center - area_size * 0.5).max(area_min)
		area_max = (area_center + area_size * 0.5).min(area_max)

	var cell: float = maxf(spacing, 0.5)
	var grid := {}
	var result := []
	var attempts := 0
	var max_attempts: int = count * MAX_ATTEMPTS_PER_INSTANCE

	while result.size() < count and attempts < max_attempts:
		attempts += 1
		var x: float = rng.randf_range(area_min.x, area_max.x)
		var z: float = rng.randf_range(area_min.y, area_max.y)
		var normal: Vector3 = data.get_normal(Vector3(x, 0.0, z))
		if normal.y < slope_cos:
			continue

		var key := Vector2i(floori(x / cell), floori(z / cell))
		var too_close := false
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				var bucket: Array = grid.get(Vector2i(key.x + dx, key.y + dz), [])
				for p in bucket:
					if (p as Vector2).distance_squared_to(Vector2(x, z)) < spacing * spacing:
						too_close = true
						break
				if too_close:
					break
			if too_close:
				break
		if too_close:
			continue

		var height: float = data.get_height(Vector3(x, 0.0, z))
		var basis := Basis(Vector3.UP, rng.randf() * TAU)
		basis = basis.scaled(Vector3.ONE * rng.randf_range(scale_min, scale_max))
		result.append(Transform3D(basis, Vector3(x, height - sink, z)))

		var bucket = grid.get(key)
		if bucket == null:
			bucket = []
			grid[key] = bucket
		bucket.append(Vector2(x, z))

	return result


## Строит меш дерева по пресету (LOD0) во временном узле CosmoTreeGen.
func _build_mesh(preset: CosmoTreePreset) -> Mesh:
	var tree := CosmoTreeGen.new()
	tree.apply_preset(preset)
	add_child(tree)
	tree.generate()
	var meshes: Array = tree.get_meshes(0)
	var mesh: Mesh = null
	if meshes.size() > 0:
		mesh = meshes[0].mesh
	remove_child(tree)
	tree.free()
	return mesh


func _spawn_mesh(node_name: String, mesh: Mesh, transforms: Array, shadow: bool) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = multimesh
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var box: AABB = (transforms[0] as Transform3D) * mesh.get_aabb()
	for t in transforms:
		box = box.merge((t as Transform3D) * mesh.get_aabb())
	mmi.custom_aabb = box

	add_child(mmi)
	if Engine.is_editor_hint():
		mmi.owner = get_tree().edited_scene_root


## Один StaticBody3D на группу: по цилиндру на ствол каждого дерева.
func _spawn_collisions(node_name: String, transforms: Array, mesh_height: float,
		radius: float, height_ratio: float) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	add_child(body)

	for t in transforms:
		var xform := t as Transform3D
		var s: float = xform.basis.get_scale().x
		var h: float = maxf(mesh_height * height_ratio * s, radius * 2.0)
		var shape := CylinderShape3D.new()
		shape.radius = maxf(radius * s, 0.05)
		shape.height = h

		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = xform.origin + Vector3(0.0, h * 0.5, 0.0)
		body.add_child(cs)
		if Engine.is_editor_hint():
			cs.owner = get_tree().edited_scene_root

	if Engine.is_editor_hint():
		body.owner = get_tree().edited_scene_root

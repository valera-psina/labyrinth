@tool
extends Node3D
## Раскидывает деревья и кусты (пресеты Cosmo Tree Gen) по террейну Terrain3D.
##
## Деревья и кусты настраиваются отдельно: свои пресеты, количество, плотность,
## масштаб. Для деревьев можно включить коллизию (цилиндр по стволу).
##
## Картинка рисуется через MultiMeshInstance3D, разбитый по чанкам chunk_size
## метров: Godot отсекает далёкие чанки по visibility_range_end, поэтому плотный
## туман реально экономит GPU. Коллизии живут отдельно и от отрисовки не зависят —
## монстр может ходить по всей карте, даже если игрок его не видит.

const GENERATED_PREFIX := "Scatter_"
const COLLISION_PREFIX := "Collision_"
const MAX_ATTEMPTS_PER_INSTANCE := 40
const BLOCKER_CELL := 16.0

var _blockers: Array = []
var _blocker_grid: Dictionary = {}

@export_group("Terrain")
@export var terrain_path: NodePath = ^"../Terrain3D"
@export var use_terrain_bounds: bool = true
@export var area_center: Vector2 = Vector2.ZERO
@export var area_size: Vector2 = Vector2(1024.0, 1024.0)

@export_group("Culling")
## Размер чанка в метрах: чем меньше, тем точнее отсечение по дистанции.
@export var chunk_size: float = 64.0
## Дальность отрисовки в метрах (0 = без отсечения). Ставь чуть больше
## дальности тумана: то, что полностью утонуло в тумане, рисовать незачем.
@export var view_distance: float = 110.0
## Плавное появление/исчезновение чанка, метров (0 = резкий поп).
@export var view_fade_margin: float = 24.0

@export_group("Paths")
## Id текстур террейна, которые считаются тропами (вторая текстура = 1).
## Id видно в Terrain3D Asset Dock, у Texture_8_Diffuse это 1.
@export var path_texture_ids: Array[int] = [1]
## С какого веса overlay-текстуры точка уже считается тропой (0..1).
@export_range(0.0, 1.0, 0.05) var path_blend_threshold: float = 0.3
## Не ставить деревья на тропы.
@export var trees_avoid_paths: bool = true
## Не ставить кусты на тропы.
@export var bushes_avoid_paths: bool = true
## Зазор от края тропы, м: куст не будет нависать над дорожкой.
@export var path_margin: float = 0.6

@export_group("Препятствия")
## Не сажать деревья/кусты внутрь существующих коллизий и стен.
@export var avoid_blockers: bool = true
## Зазор вокруг препятствия, м.
@export var blocker_margin: float = 0.6
## Часть имени узла (меша), которую считаем стеной (без коллизии). Регистр не важен.
@export var blocker_name_filter: String = "wall"
## Группа: любой узел в ней (сарай, дом, забор) целиком исключается из посадки,
## даже если у него нет коллизий. Повесь группу на корень пропа.
@export var blocker_group: String = "scatter_blocker"

@export_group("Trees")
@export var tree_presets: Array[CosmoTreePreset] = []
@export_range(0, 20000, 1) var tree_count: int = 5000
@export var tree_min_spacing: float = 4.0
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
@export_range(0, 20000, 1) var bush_count: int = 12000
@export var bush_min_spacing: float = 1.0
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
	_collect_blockers()

	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed

	var bounds := _terrain_bounds(terrain, data)
	var slope_cos: float = cos(deg_to_rad(max_slope_degrees))

	_scatter_group(data, bounds, slope_cos, rng, "tree", tree_presets, tree_count,
		tree_min_spacing, tree_scale_min, tree_scale_max, tree_sink,
		tree_collision, tree_collision_radius, tree_collision_height_ratio, tree_cast_shadows,
		trees_avoid_paths)
	_scatter_group(data, bounds, slope_cos, rng, "bush", bush_presets, bush_count,
		bush_min_spacing, bush_scale_min, bush_scale_max, bush_sink,
		bush_collision, tree_collision_radius, tree_collision_height_ratio, bush_cast_shadows,
		bushes_avoid_paths)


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


## --------------------------- Препятствия ---------------------------

## Собирает AABB всех коллизий и мешей-стен, чтобы не сажать лес внутрь них.
func _collect_blockers() -> void:
	_blockers.clear()
	_blocker_grid.clear()
	if not avoid_blockers:
		return
	var root: Node = null
	if Engine.is_editor_hint():
		root = get_tree().edited_scene_root
	if root == null:
		root = get_tree().current_scene
	if root == null:
		root = get_parent()
	if root == null:
		return
	_scan_blockers(root)
	for i in _blockers.size():
		_add_blocker_to_grid(i)


func _scan_blockers(n: Node) -> void:
	if n == self:
		return
	if String(n.get_class()) == "Terrain3D":
		return
	# самого игрока препятствием не считаем
	if n is CharacterBody3D:
		return
	if not blocker_group.is_empty() and n.is_in_group(blocker_group):
		_add_blocker_aabb(_subtree_mesh_aabb(n))
	if n is CollisionShape3D:
		var cs := n as CollisionShape3D
		if not cs.disabled and cs.shape != null:
			_add_blocker_aabb(cs.global_transform * _shape_aabb(cs.shape))
	elif n is MeshInstance3D and _is_wall_mesh(n):
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			_add_blocker_aabb(mi.global_transform * mi.get_aabb())
	for c in n.get_children():
		_scan_blockers(c)


## Общий AABB всех мешей в поддереве (мировые координаты).
func _subtree_mesh_aabb(n: Node) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array = [n]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
			var mi := node as MeshInstance3D
			var b: AABB = mi.global_transform * mi.mesh.get_aabb()
			if first:
				box = b
				first = false
			else:
				box = box.merge(b)
		for c in node.get_children():
			stack.append(c)
	return box


func _is_wall_mesh(n: Node) -> bool:
	if blocker_name_filter.is_empty():
		return false
	var filter := blocker_name_filter.to_lower()
	var node: Node = n
	while node != null:
		if String(node.name).to_lower().contains(filter):
			return true
		if node == get_tree().root:
			break
		node = node.get_parent()
	return false


func _add_blocker_aabb(aabb: AABB) -> void:
	if aabb.size.x < 0.05 and aabb.size.z < 0.05:
		return
	_blockers.append({
		"rect": Rect2(aabb.position.x, aabb.position.z, aabb.size.x, aabb.size.z),
		"y_min": aabb.position.y,
		"y_max": aabb.position.y + aabb.size.y,
	})


func _add_blocker_to_grid(index: int) -> void:
	var b: Dictionary = _blockers[index]
	var r: Rect2 = b["rect"]
	var x0 := clampi(floori(r.position.x / BLOCKER_CELL), -128, 127)
	var x1 := clampi(floori((r.position.x + r.size.x) / BLOCKER_CELL), -128, 127)
	var z0 := clampi(floori(r.position.y / BLOCKER_CELL), -128, 127)
	var z1 := clampi(floori((r.position.y + r.size.y) / BLOCKER_CELL), -128, 127)
	for cx in range(x0, x1 + 1):
		for cz in range(z0, z1 + 1):
			var key := Vector2i(cx, cz)
			if not _blocker_grid.has(key):
				_blocker_grid[key] = []
			_blocker_grid[key].append(index)


## Точка внутри стены/коллизии (с зазором)?
func _inside_blocker(x: float, z: float, y: float) -> bool:
	if _blockers.is_empty():
		return false
	var key := Vector2i(floori(x / BLOCKER_CELL), floori(z / BLOCKER_CELL))
	var bucket: Array = _blocker_grid.get(key, [])
	for idx in bucket:
		var b: Dictionary = _blockers[idx]
		if y + 2.5 < float(b["y_min"]) or y - 1.0 > float(b["y_max"]):
			continue
		if (b["rect"] as Rect2).grow(blocker_margin).has_point(Vector2(x, z)):
			return true
	return false


## AABB примитива коллайдера в локальных координатах.
func _shape_aabb(shape: Shape3D) -> AABB:
	if shape is BoxShape3D:
		var size: Vector3 = (shape as BoxShape3D).size
		return AABB(-size * 0.5, size)
	if shape is SphereShape3D:
		var r: float = (shape as SphereShape3D).radius
		return AABB(Vector3(-r, -r, -r), Vector3(r * 2.0, r * 2.0, r * 2.0))
	if shape is CapsuleShape3D:
		var c := shape as CapsuleShape3D
		return AABB(Vector3(-c.radius, -c.height * 0.5, -c.radius),
			Vector3(c.radius * 2.0, c.height, c.radius * 2.0))
	if shape is CylinderShape3D:
		var cy := shape as CylinderShape3D
		return AABB(Vector3(-cy.radius, -cy.height * 0.5, -cy.radius),
			Vector3(cy.radius * 2.0, cy.height, cy.radius * 2.0))
	var points := PackedVector3Array()
	if shape is ConvexPolygonShape3D:
		points = (shape as ConvexPolygonShape3D).points
	elif shape is ConcavePolygonShape3D:
		points = (shape as ConcavePolygonShape3D).get_faces()
	if points.is_empty():
		return AABB()
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	return box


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
		collision: bool, collision_radius: float, collision_height_ratio: float, shadow: bool,
		avoid_paths: bool) -> void:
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

	var transforms := _sample_transforms(data, bounds, slope_cos, count, spacing, scale_min, scale_max, sink, rng, avoid_paths)
	if transforms.is_empty():
		push_warning("TreeScatter: для группы '%s' не нашлось точек." % prefix)
		return

	var collisions: Array = []
	for i in kinds.size():
		var bucket: Array = []
		for j in range(i, transforms.size(), kinds.size()):
			bucket.append(transforms[j])
		if bucket.is_empty():
			continue
		_spawn_chunked("%s%s_%s" % [GENERATED_PREFIX, prefix, kinds[i]["name"]], kinds[i]["mesh"], bucket, shadow)
		if collision:
			collisions.append_array(bucket)

	if collision and not collisions.is_empty():
		_spawn_collisions("%s%s" % [COLLISION_PREFIX, prefix], collisions,
			kinds[0]["mesh"].get_aabb().size.y, collision_radius, collision_height_ratio)


## Точка на тропе? Тропы — это текстуры из path_texture_ids в control-карте
## Terrain3D (R = базовая текстура, G = overlay, B = вес overlay).
func _is_path(data: Object, pos: Vector3) -> bool:
	if path_texture_ids.is_empty():
		return false
	if _is_path_point(data, pos):
		return true
	if path_margin > 0.0:
		for offset in [Vector3(path_margin, 0.0, 0.0), Vector3(-path_margin, 0.0, 0.0),
				Vector3(0.0, 0.0, path_margin), Vector3(0.0, 0.0, -path_margin)]:
			if _is_path_point(data, pos + offset):
				return true
	return false


func _is_path_point(data: Object, pos: Vector3) -> bool:
	var base_id: int = int(data.get_control_base_id(pos))
	if path_texture_ids.has(base_id):
		return true
	var overlay_id: int = int(data.get_control_overlay_id(pos))
	if path_texture_ids.has(overlay_id):
		return float(data.get_control_blend(pos)) >= path_blend_threshold
	return false


## Случайные точки на террейне с учётом границ, уклона и минимальной дистанции.
func _sample_transforms(data: Object, bounds: Dictionary, slope_cos: float, count: int,
		spacing: float, scale_min: float, scale_max: float, sink: float,
		rng: RandomNumberGenerator, avoid_paths: bool) -> Array:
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
		if not _finite_vec(normal) or normal.y < slope_cos:
			continue

		# Тропы нарисованы второй текстурой террейна — на них не сажаем.
		if avoid_paths and _is_path(data, Vector3(x, 0.0, z)):
			continue

		var height: float = data.get_height(Vector3(x, 0.0, z))
		# За пределами загруженных регионов высота бывает NaN — такие точки пропускаем.
		if not is_finite(height):
			continue

		# Не сажаем внутрь стен и существующих коллизий.
		if avoid_blockers and _inside_blocker(x, z, height):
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


## Разбивает инстансы на чанки chunk_size и делает по MultiMeshInstance3D на чанк.
## Такой узел целиком отсекается по дистанции (visibility_range_end) — это и есть
## та самая экономия на маленькой дальности прорисовки.
## Все компоненты вектора конечны (нет NaN/Inf).
func _finite_vec(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


## Все компоненты трансформа конечны.
func _finite_xform(t: Transform3D) -> bool:
	return _finite_vec(t.origin) and _finite_vec(t.basis.x) \
		and _finite_vec(t.basis.y) and _finite_vec(t.basis.z)


func _spawn_chunked(node_name: String, mesh: Mesh, transforms: Array, shadow: bool) -> void:
	var chunks := {}
	for t in transforms:
		var xform := t as Transform3D
		if not _finite_xform(xform):
			continue
		var key := Vector2i(floori(xform.origin.x / chunk_size), floori(xform.origin.z / chunk_size))
		if not chunks.has(key):
			chunks[key] = []
		chunks[key].append(xform)

	for key in chunks:
		var list: Array = chunks[key]
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = mesh
		multimesh.instance_count = list.size()
		for i in list.size():
			multimesh.set_instance_transform(i, list[i])

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [node_name, key.x, key.y]
		mmi.multimesh = multimesh
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if view_distance > 0.0:
			mmi.visibility_range_end = view_distance
			mmi.visibility_range_end_margin = view_fade_margin
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

		var box: AABB = (list[0] as Transform3D) * mesh.get_aabb()
		for t in list:
			box = box.merge((t as Transform3D) * mesh.get_aabb())
		mmi.custom_aabb = box

		add_child(mmi)
		if Engine.is_editor_hint():
			mmi.owner = get_tree().edited_scene_root


## Один StaticBody3D на группу: по цилиндру на ствол каждого дерева.
## Формы кэшируются по размеру, чтобы не плодить тысячи ресурсов в .tscn.
func _spawn_collisions(node_name: String, transforms: Array, mesh_height: float,
		radius: float, height_ratio: float) -> void:
	var body := StaticBody3D.new()
	body.name = node_name
	add_child(body)

	var shape_cache := {}
	for t in transforms:
		var xform := t as Transform3D
		if not _finite_xform(xform):
			continue
		var s: float = xform.basis.get_scale().x
		var h: float = maxf(mesh_height * height_ratio * s, radius * 2.0)
		var r: float = maxf(radius * s, 0.05)

		var cache_key := Vector2i(roundi(r * 20.0), roundi(h * 10.0))
		var shape: CylinderShape3D = shape_cache.get(cache_key)
		if shape == null:
			shape = CylinderShape3D.new()
			shape.radius = float(cache_key.x) / 20.0
			shape.height = float(cache_key.y) / 10.0
			shape_cache[cache_key] = shape

		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = xform.origin + Vector3(0.0, shape.height * 0.5, 0.0)
		body.add_child(cs)
		if Engine.is_editor_hint():
			cs.owner = get_tree().edited_scene_root

	if Engine.is_editor_hint():
		body.owner = get_tree().edited_scene_root

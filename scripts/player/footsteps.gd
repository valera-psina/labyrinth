extends Node
## Звуки шагов по поверхностям.
##
## Определяет, по чему идёт игрок:
## - Terrain3D — по id текстур в control-карте (0 = трава, 1 = тропа/земля);
## - пропы (хижина, полы, камни) — по метаданным `surface` на StaticBody3D.
##
## Звуки берутся автоматом из res://assets/audio/sfx/Footsteps/:
## подпапки вида GRASS_Steps, DIRT_Steps, WOOD_Generic_Steps, ... — тип
## поверхности это первое слово папки до «_», регистр не важен.
##
## Для хижины: у StaticBody3D (или любого родителя) пола в инспекторе
## добавь Metadata: `surface` = `wood` (или `concrete`, `stone` и т.п.).

@export_group("Звук")
@export var sfx_root: String = "res://assets/audio/sfx/Footsteps/"
@export var volume_db: float = -6.0
@export var crouch_volume_db: float = -14.0
@export var volume_jitter_db: float = 1.5
@export var pitch_min: float = 0.92
@export var pitch_max: float = 1.08
## Имя шины; если её нет — звук идёт в Master.
@export var bus_name: String = "SFX"

@export_group("Шаг")
## Дистанция шага пропорциональна скорости: stride = speed * stride_per_speed.
@export var stride_per_speed: float = 0.5
@export var min_stride: float = 1.4
@export var max_stride: float = 3.0
## Ниже этой скорости шаги не играют.
@export var min_speed: float = 0.6

@export_group("Поверхности")
## id текстуры Terrain3D -> имя поверхности (совпадает с папкой звуков).
@export var terrain_surfaces: Dictionary = {0: "grass", 1: "dirt"}
## Что использовать, если поверхность не опознана.
@export var default_surface: String = "concrete"
## Ключ метаданных на пропах.
@export var prop_meta_key: String = "surface"
## Длина луча вниз, м.
@export var ray_length: float = 0.75
## Печатать в консоль, какой звук и на какой поверхности играет (отладка).
@export var debug_log: bool = false
## При каком весе overlay-текстуры тропа считается «землёй» (0..1).
@export_range(0.0, 1.0, 0.05) var overlay_blend_threshold: float = 0.5

var _player: CharacterBody3D
var _audio: AudioStreamPlayer
var _sets: Dictionary = {}
var _accum := 0.0
var _was_on_floor := false
var _fall_speed := 0.0
var _last_surface := ""


func _ready() -> void:
	_player = get_parent() as CharacterBody3D
	if _player == null:
		push_error("Footsteps: родитель должен быть CharacterBody3D.")
		return

	_audio = AudioStreamPlayer.new()
	_audio.name = "Audio"
	if AudioServer.get_bus_index(bus_name) >= 0:
		_audio.bus = bus_name
	add_child(_audio)

	_scan_sets()


## Сканирует папки наборов и раскладывает звуки по типам поверхностей.
func _scan_sets() -> void:
	var dir := DirAccess.open(sfx_root)
	if dir == null:
		push_warning("Footsteps: не найдена папка " + sfx_root)
		return
	for sub in dir.get_directories():
		var surface := String(sub).get_slice("_", 0).to_lower()
		var folder := sfx_root.path_join(sub)
		for file in DirAccess.get_files_at(folder):
			# В экспортированной сборке DirAccess отдаёт только *.import-обёртки.
			var file_name := String(file)
			if file_name.ends_with(".import"):
				file_name = file_name.trim_suffix(".import")
			var ext := file_name.get_extension().to_lower()
			if ext != "wav" and ext != "ogg" and ext != "mp3":
				continue
			var stream := load(folder.path_join(file_name)) as AudioStream
			if stream == null:
				continue
			if not _sets.has(surface):
				_sets[surface] = []
			if not _sets[surface].has(stream):
				_sets[surface].append(stream)


func _physics_process(delta: float) -> void:
	if _player == null or _audio == null:
		return

	var on_floor := _player.is_on_floor()

	# приземление — приглушённый шаг
	if on_floor and not _was_on_floor and _fall_speed > 2.0:
		_play(_detect_surface(), 2.0)
	_was_on_floor = on_floor
	_fall_speed = 0.0 if on_floor else -_player.velocity.y

	if not on_floor:
		_accum = 0.0
		return

	var horiz := Vector2(_player.velocity.x, _player.velocity.z).length()
	if horiz < min_speed:
		_accum = 0.0
		return

	_accum += horiz * delta
	var stride := clampf(horiz * stride_per_speed, min_stride, max_stride)
	if _accum >= stride:
		_accum = 0.0
		_play(_detect_surface())


func _play(surface: String, extra_db: float = 0.0) -> void:
	var streams: Array = _sets.get(surface, [])
	if streams.is_empty():
		streams = _sets.get(default_surface, [])
	if streams.is_empty() and not _sets.is_empty():
		streams = _sets.values()[0]
	if streams.is_empty():
		return

	_audio.stream = streams[randi() % streams.size()]
	_audio.pitch_scale = randf_range(pitch_min, pitch_max)

	var db := volume_db + randf_range(-volume_jitter_db, volume_jitter_db) + extra_db
	if Input.is_action_pressed("crouch"):
		db = crouch_volume_db + randf_range(-1.0, 1.0)
	_audio.volume_db = db
	_audio.play()
	_last_surface = surface
	if debug_log:
		print("[Footsteps] ", surface, " -> ", _audio.stream.resource_path.get_file())


## Что под ногами: "grass" / "dirt" / "wood" / ...
func _detect_surface() -> String:
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	if space == null:
		return default_surface

	var from := _player.global_position + Vector3.UP * 0.15
	var to := from - Vector3.UP * ray_length
	var query := PhysicsRayQueryParameters3D.create(from, to, _player.collision_mask)
	query.exclude = [_player.get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return default_surface

	var collider := hit.get("collider") as Node
	if collider == null:
		return default_surface

	# Terrain3D: смотрим id текстур в control-карте
	var node := collider
	while node != null:
		if String(node.get_class()) == "Terrain3D":
			return _terrain_surface(node, hit.get("position"))
		node = node.get_parent()

	# Проп: метаданные на теле или любом родителе
	node = collider
	while node != null:
		if node.has_meta(prop_meta_key):
			return String(node.get_meta(prop_meta_key)).to_lower()
		node = node.get_parent()

	return default_surface


func _terrain_surface(terrain: Node, pos: Vector3) -> String:
	var data: Object = terrain.get("data")
	if data == null:
		return default_surface

	var base_id: int = int(data.get_control_base_id(pos))
	var overlay_id: int = int(data.get_control_overlay_id(pos))
	var blend: float = float(data.get_control_blend(pos))

	var tex_id := base_id
	if overlay_id != base_id and blend >= overlay_blend_threshold:
		tex_id = overlay_id

	if terrain_surfaces.has(tex_id):
		return String(terrain_surfaces[tex_id])
	return default_surface


## Для отладки/других систем: какая поверхность под игроком.
func get_current_surface() -> String:
	if _player == null:
		return default_surface
	return _detect_surface()


## Сколько звуков загрузилось по типам (для проверки при старте).
func get_loaded_sets() -> Dictionary:
	var info := {}
	for k in _sets:
		info[k] = (_sets[k] as Array).size()
	return info

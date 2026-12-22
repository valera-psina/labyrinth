extends Node
## Директор монстра:
## - до подбора ключа: раз в N секунд монстр ненадолго появляется рядом
##   с игроком, стоит и смотрит (tease), со случайным звуком;
## - после подбора ключа: через chase_delay появляется навсегда в радиусе
##   chase_spawn_radius от центра карты и преследует игрока;
## - когда монстр догоняет игрока (<= catch_distance), запускает экран скримера.

@export var monster_scene_path: String = "res://scenes/monster.tscn"
@export var sounds_folder: String = "res://assets/audio/sfx/Moster Sounds/"
@export var sound_volume_db: float = -6.0
@export var sound_max_distance: float = 45.0

@export_group("Tease (до ключа)")
@export var tease_enabled: bool = true
@export var tease_min_interval: float = 25.0
@export var tease_max_interval: float = 50.0
@export var tease_duration: float = 8.0
@export var tease_min_distance: float = 12.0
@export var tease_max_distance: float = 30.0
## Если игрок подходит к tease-монстру ближе этого расстояния (м),
## монстр принудительно исчезает, не дожидаясь конца tease_duration.
@export var tease_vanish_distance: float = 10.0

@export_group("Chase (после ключа)")
@export var key_item_id: String = "gate_key"
@export var chase_delay: float = 10.0
@export var chase_spawn_radius: float = 40.0
## Экран скримера, который запускается при поимке игрока.
@export var jumpscare_screen_path: NodePath = ^"../JumpscareScreen"

var _rng := RandomNumberGenerator.new()
var _player: Node3D
var _terrain: Node
var _inventory: Node
var _sounds: Array = []

var _key_found := false
var _tease_timer := 0.0
var _chase_timer := 0.0
var _chase_started := false
var _tease_monster: Node3D
var _chase_monster: Node3D
var _caught_triggered := false


func _ready() -> void:
	_rng.randomize()
	_player = _find_player()
	_terrain = _find_terrain()
	_inventory = _player.get_node_or_null("Inventory") if _player != null else null
	if _inventory != null and _inventory.has_signal("item_added"):
		_inventory.item_added.connect(_on_item_added)
	_sounds = _load_sounds()
	_tease_timer = _rng.randf_range(tease_min_interval, tease_max_interval)


func _process(delta: float) -> void:
	if _player == null:
		_player = _find_player()
		if _player == null:
			return

	if not _key_found:
		# Первая фаза: близко подошёл — монстр тут же исчезает.
		if _tease_monster != null and not is_instance_valid(_tease_monster):
			_tease_monster = null
		if _tease_monster != null:
			var d := Vector2(_tease_monster.global_position.x - _player.global_position.x,
				_tease_monster.global_position.z - _player.global_position.z).length()
			if d < tease_vanish_distance:
				_tease_monster.queue_free()
				_tease_monster = null
		if tease_enabled and _tease_monster == null:
			_tease_timer -= delta
			if _tease_timer <= 0.0:
				_tease_timer = _rng.randf_range(tease_min_interval, tease_max_interval)
				_spawn_tease()
		return

	if _chase_timer > 0.0:
		_chase_timer -= delta
		if _chase_timer <= 0.0 and not _chase_started:
			_start_chase()


func _on_item_added(item: ItemData) -> void:
	if item == null or _key_found:
		return
	if String(item.id) == key_item_id:
		_key_found = true
		if _tease_monster != null and is_instance_valid(_tease_monster):
			_tease_monster.queue_free()
			_tease_monster = null
		_chase_timer = chase_delay


func _spawn_tease() -> void:
	if _terrain == null or _player == null:
		return
	var packed := load(monster_scene_path) as PackedScene
	if packed == null:
		return
	var pos := _random_near_player(tease_min_distance, tease_max_distance)
	var monster: Node3D = packed.instantiate()
	var scene := get_tree().current_scene
	if scene == null:
		scene = get_tree().root
	scene.add_child(monster)
	monster.global_position = pos
	if monster.has_method("setup"):
		monster.call("setup", "tease", _player)
	_tease_monster = monster
	_play_sound(pos)
	if tease_duration > 0.0:
		_expire_tease(monster, tease_duration)


func _expire_tease(monster: Node3D, seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	if is_instance_valid(monster):
		monster.queue_free()
	if _tease_monster == monster:
		_tease_monster = null


func _start_chase() -> void:
	if _terrain == null:
		return
	var packed := load(monster_scene_path) as PackedScene
	if packed == null:
		return
	_chase_started = true
	var pos := _random_chase_spawn()
	var monster: Node3D = packed.instantiate()
	var scene := get_tree().current_scene
	if scene == null:
		scene = get_tree().root
	scene.add_child(monster)
	monster.global_position = pos
	if monster.has_method("setup"):
		monster.call("setup", "chase", _player)
	if monster.has_signal("caught_player"):
		monster.caught_player.connect(_on_monster_caught)
	_chase_monster = monster
	_play_sound(pos)


func _on_monster_caught() -> void:
	if _caught_triggered:
		return
	_caught_triggered = true
	var screen := get_node_or_null(jumpscare_screen_path)
	if screen == null:
		var scene := get_tree().current_scene
		if scene == null:
			scene = get_tree().root
		screen = scene.find_child("JumpscareScreen", true, false)
	if screen != null and screen.has_method("trigger"):
		screen.call("trigger")
	else:
		push_error("MonsterDirector: не найден JumpscareScreen")


func _play_sound(pos: Vector3) -> void:
	if _sounds.is_empty():
		_sounds = _load_sounds()
	if _sounds.is_empty():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = _sounds[_rng.randi() % _sounds.size()]
	if AudioServer.get_bus_index("SFX") >= 0:
		p.bus = "SFX"
	p.volume_db = sound_volume_db
	p.max_distance = sound_max_distance
	p.unit_size = 8.0
	var scene := get_tree().current_scene
	if scene == null:
		scene = get_tree().root
	scene.add_child(p)
	p.global_position = pos + Vector3.UP * 1.2
	p.play()
	p.finished.connect(p.queue_free)


func _random_near_player(min_dist: float, max_dist: float) -> Vector3:
	var angle := _rng.randf() * TAU
	var dist := _rng.randf_range(min_dist, max_dist)
	var p := _player.global_position + Vector3(cos(angle), 0.0, sin(angle)) * dist
	p = _clamp_to_map(p)
	p.y = _height_at(p.x, p.z)
	return p


func _random_chase_spawn() -> Vector3:
	var center := _map_center()
	var angle := _rng.randf() * TAU
	var dist := _rng.randf_range(chase_spawn_radius * 0.3, chase_spawn_radius)
	var p := Vector3(center.x + cos(angle) * dist, 0.0, center.y + sin(angle) * dist)
	p = _clamp_to_map(p)
	p.y = _height_at(p.x, p.z)
	return p


func _map_center() -> Vector2:
	var bounds := _map_bounds()
	return (bounds["min"] + bounds["max"]) * 0.5


func _map_bounds() -> Dictionary:
	if _terrain == null:
		return {"min": Vector2(-250.0, -250.0), "max": Vector2(250.0, 250.0)}
	var data: Object = _terrain.get("data")
	if data == null:
		return {"min": Vector2(-250.0, -250.0), "max": Vector2(250.0, 250.0)}
	var region_size := float(_terrain.get("region_size"))
	var locs: Array = data.get_region_locations()
	if locs.is_empty():
		return {"min": Vector2(-250.0, -250.0), "max": Vector2(250.0, 250.0)}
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


func _clamp_to_map(p: Vector3) -> Vector3:
	var bounds := _map_bounds()
	var mn: Vector2 = bounds["min"]
	var mx: Vector2 = bounds["max"]
	return Vector3(clampf(p.x, mn.x + 2.0, mx.x - 2.0), p.y, clampf(p.z, mn.y + 2.0, mx.y - 2.0))


func _height_at(x: float, z: float) -> float:
	if _terrain == null:
		return 0.0
	var data: Object = _terrain.get("data")
	if data == null:
		return 0.0
	var h := float(data.get_height(Vector3(x, 0.0, z)))
	return h if is_finite(h) else 0.0


func _find_player() -> Node3D:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return null
	return players[0] as Node3D


func _find_terrain() -> Node:
	var scene := get_tree().current_scene
	if scene == null:
		scene = get_tree().root
	return scene.find_child("Terrain3D", true, false)


func _load_sounds() -> Array:
	var out: Array = []
	var dir := DirAccess.open(sounds_folder)
	if dir == null:
		return out
	for f in dir.get_files():
		# В экспортированной сборке DirAccess отдаёт только *.import-обёртки.
		var file := String(f)
		if file.ends_with(".import"):
			file = file.trim_suffix(".import")
		var ext := file.get_extension().to_lower()
		if ext == "wav" or ext == "ogg" or ext == "mp3":
			var s := load(sounds_folder.path_join(file)) as AudioStream
			if s != null and not out.has(s):
				out.append(s)
	return out


## Дошёл ли монстр до постоянного преследования (для UI/тестов).
func is_chasing() -> bool:
	return _chase_started


func has_key() -> bool:
	return _key_found

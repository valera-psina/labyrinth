extends Node
## Ночная амбиенция:
## - сверчки «из кустов»: 3D-звук в случайном кусте рядом с игроком,
##   плавно появляется, играет некоторое время и плавно затухает;
## - ветер «в ушах игрока»: небанальное (2D) случайное дуновение пореже.

@export_group("Общее")
## Печатать события в консоль (для отладки).
@export var debug_log: bool = false
## Шина, если её нет — Master.
@export var bus_name: String = "Ambience"
## Пусто = найти игрока в группе "player".
@export var player_path: NodePath
## Пусто = найти узел TreeScatter в сцене.
@export var tree_scatter_path: NodePath

@export_group("Сверчки (из кустов)")
@export var crickets_folder: String = "res://assets/audio/sfx/Nature by Night/"
## По какому слову в имени узла искать кусты (Scatter_bush_*).
@export var bush_name_filter: String = "bush"
## Сколько звуков сверчков держать в памяти (файлы большие).
@export var crickets_max_streams: int = 2
@export var crickets_min_interval: float = 1.0
@export var crickets_max_interval: float = 2.0
@export var crickets_min_duration: float = 8.0
@export var crickets_max_duration: float = 20.0
@export var crickets_volume_db: float = -12.0
@export var crickets_fade_in: float = 2.5
@export var crickets_fade_out: float = 3.5
@export var crickets_min_distance: float = 4.0
@export var crickets_max_distance: float = 22.0
@export var crickets_max_active: int = 2
@export var crickets_audible_distance: float = 45.0
## Если игрок отошёл дальше этого расстояния — сверчок затухает и удаляется,
## освобождая место для новых рядом с игроком.
@export var crickets_despawn_distance: float = 25.0
## Затухание при удалении (быстрое, чтобы не щёлкало), сек.
@export var crickets_despawn_fade: float = 0.8

@export_group("Ветер (в ушах)")
@export var wind_folder: String = "res://assets/audio/sfx/Ambient Wind/"
@export var wind_min_interval: float = 20.0
@export var wind_max_interval: float = 55.0
@export var wind_min_duration: float = 6.0
@export var wind_max_duration: float = 14.0
@export var wind_volume_db: float = -20.0
@export var wind_fade_in: float = 3.5
@export var wind_fade_out: float = 4.5
@export var wind_max_streams: int = 6

var _rng := RandomNumberGenerator.new()
var _player: Node3D
var _scatter: Node
var _cricket_streams: Array = []
var _wind_streams: Array = []
var _cricket_timer := 0.0
var _wind_timer := 0.0
var _crickets: Array = []
var _wind_player: AudioStreamPlayer


func _ready() -> void:
	_rng.randomize()
	_player = _find_player()
	_scatter = _find_scatter()
	_wind_streams = _load_pool(wind_folder, wind_max_streams)
	_cricket_timer = _rng.randf_range(crickets_min_interval, crickets_max_interval)
	_wind_timer = _rng.randf_range(wind_min_interval, wind_max_interval)


func _process(delta: float) -> void:
	# далёких сверчков убираем — они освобождают слоты для новых
	_update_crickets()

	_cricket_timer -= delta
	if _cricket_timer <= 0.0:
		_cricket_timer = _rng.randf_range(crickets_min_interval, crickets_max_interval)
		_spawn_crickets()

	_wind_timer -= delta
	if _wind_timer <= 0.0:
		_wind_timer = _rng.randf_range(wind_min_interval, wind_max_interval)
		_play_wind()


func _find_player() -> Node3D:
	if not player_path.is_empty():
		var n := get_node_or_null(player_path)
		if n is Node3D:
			return n
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return null
	return players[0] as Node3D


func _find_scatter() -> Node:
	if not tree_scatter_path.is_empty():
		var n := get_node_or_null(tree_scatter_path)
		if n != null:
			return n
	return get_tree().root.find_child("TreeScatter", true, false)


## ------------------------------- Сверчки -------------------------------


func _spawn_crickets() -> void:
	if _player == null or _active_crickets() >= crickets_max_active:
		return

	if _cricket_streams.is_empty():
		_cricket_streams = _load_pool(crickets_folder, crickets_max_streams)
	if _cricket_streams.is_empty():
		return

	var pos = _pick_bush_position()
	if pos == null:
		return

	var p := AudioStreamPlayer3D.new()
	p.stream = _cricket_streams[_rng.randi() % _cricket_streams.size()]
	p.bus = _bus()
	p.volume_db = -80.0
	p.max_distance = crickets_audible_distance
	p.unit_size = 6.0
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.pitch_scale = _rng.randf_range(0.97, 1.03)
	add_child(p)
	p.global_position = pos
	p.play()

	_crickets.append(p)

	var fade_in := create_tween()
	fade_in.tween_property(p, "volume_db", crickets_volume_db, crickets_fade_in)

	var duration := _rng.randf_range(crickets_min_duration, crickets_max_duration)
	if p.stream.get_length() > 0.0:
		duration = minf(duration, maxf(p.stream.get_length() - crickets_fade_out - 0.3, 0.5))
	if debug_log:
		print("[Ambience] crickets at ", snappedf(p.global_position.distance_to(_player.global_position), 0.1),
			" m, ", snappedf(duration, 0.1), " s")
	_finish_crickets(p, duration)


## Сколько сверчков реально занимают слоты (затухающие уже не считаются).
func _active_crickets() -> int:
	var count := 0
	for p in _crickets:
		if is_instance_valid(p) and not p.has_meta("leaving"):
			count += 1
	return count


func _finish_crickets(p: AudioStreamPlayer3D, duration: float) -> void:
	await get_tree().create_timer(duration).timeout
	if not is_instance_valid(p) or p.has_meta("leaving"):
		return
	_dismiss_cricket(p, crickets_fade_out)


## Плавно убрать сверчка и освободить слот (сразу, не дожидаясь затухания).
func _dismiss_cricket(p: AudioStreamPlayer3D, fade: float) -> void:
	if not is_instance_valid(p) or p.has_meta("leaving"):
		return
	p.set_meta("leaving", true)
	_crickets.erase(p)
	var fade_out := create_tween()
	fade_out.tween_property(p, "volume_db", -80.0, maxf(fade, 0.05))
	await fade_out.finished
	if is_instance_valid(p):
		p.stop()
		p.queue_free()


## Убирает сверчков, от которых игрок ушёл далеко: освобождает место новым.
func _update_crickets() -> void:
	if _player == null:
		return
	for p in _crickets.duplicate():
		if not is_instance_valid(p):
			_crickets.erase(p)
			continue
		if p.has_meta("leaving"):
			continue
		if p.global_position.distance_to(_player.global_position) > crickets_despawn_distance:
			_dismiss_cricket(p, crickets_despawn_fade)



## Случайный куст в радиусе от игрока (по инстансам MultiMesh кустов).
func _pick_bush_position() -> Variant:
	if _scatter == null:
		return _fallback_position()

	var center := _player.global_position
	var chunks: Array = []
	for c in _scatter.get_children():
		if not (c is MultiMeshInstance3D):
			continue
		if not String(c.name).to_lower().contains(bush_name_filter):
			continue
		var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
		if mm == null or mm.instance_count == 0:
			continue
		if (c as MultiMeshInstance3D).custom_aabb.get_center().distance_to(center) > crickets_max_distance + 96.0:
			continue
		chunks.append(c)

	if chunks.is_empty():
		return _fallback_position()

	for attempt in 24:
		var mmi: MultiMeshInstance3D = chunks[_rng.randi() % chunks.size()]
		var mm: MultiMesh = mmi.multimesh
		var pos: Vector3 = mm.get_instance_transform(_rng.randi() % mm.instance_count).origin
		var d := pos.distance_to(center)
		if d >= crickets_min_distance and d <= crickets_max_distance:
			return pos + Vector3.UP * 0.6

	return _fallback_position()


func _fallback_position() -> Variant:
	if _player == null:
		return null
	var angle := _rng.randf() * TAU
	var dist := _rng.randf_range(crickets_min_distance, crickets_max_distance)
	return _player.global_position + Vector3(cos(angle), 1.0, sin(angle)) * dist


## -------------------------------- Ветер --------------------------------


func _play_wind() -> void:
	if _wind_streams.is_empty():
		return
	if _wind_player != null and is_instance_valid(_wind_player) and _wind_player.playing:
		return

	var duration := _rng.randf_range(wind_min_duration, wind_max_duration)

	# Предпочитаем треки, которых хватит на всю длительность + затухание,
	# чтобы ветер не обрывался на середине.
	var candidates: Array = []
	for s in _wind_streams:
		if s.get_length() >= duration + wind_fade_out + 0.4:
			candidates.append(s)
	if candidates.is_empty():
		candidates = _wind_streams

	var p := AudioStreamPlayer.new()
	p.stream = candidates[_rng.randi() % candidates.size()]
	p.bus = _bus()
	p.volume_db = -80.0
	p.pitch_scale = _rng.randf_range(0.95, 1.05)
	add_child(p)
	p.play()
	_wind_player = p

	_run_wind(p, duration)


func _run_wind(p: AudioStreamPlayer, duration: float) -> void:
	# Трек не должен закончиться раньше, чем закончится затухание,
	# иначе получается резкий обрыв со щелчком.
	var length := 0.0
	if p.stream != null:
		length = p.stream.get_length()

	var play_time := duration
	var fade_out := wind_fade_out
	if length > 0.0:
		play_time = minf(duration, length - wind_fade_out - 0.25)
		if play_time < 1.0:
			play_time = maxf(length * 0.7, 0.4)
			fade_out = maxf(length * 0.25, 0.2)

	var fade_in := minf(wind_fade_in, play_time * 0.5)

	if debug_log:
		print("[Ambience] wind play ", snappedf(play_time, 0.1), " s (len ", snappedf(length, 0.1),
			", fade out ", snappedf(fade_out, 0.1), ")")
	var fade_in_tw := create_tween()
	fade_in_tw.tween_property(p, "volume_db", wind_volume_db, fade_in)

	await get_tree().create_timer(play_time).timeout
	if not is_instance_valid(p):
		return
	var fade_out_tw := create_tween()
	fade_out_tw.tween_property(p, "volume_db", -80.0, fade_out)
	await fade_out_tw.finished
	if is_instance_valid(p):
		p.stop()
		p.queue_free()
	if _wind_player == p:
		_wind_player = null


## ------------------------------- Утилиты -------------------------------


func _bus() -> String:
	return bus_name if AudioServer.get_bus_index(bus_name) >= 0 else "Master"


## Загружает до limit самых лёгких файлов из папки (рекурсивно, 2 уровня).
func _load_pool(folder: String, limit: int) -> Array:
	var files := _list_audio(folder)
	if files.is_empty():
		push_warning("NightAmbience: нет звуков в " + folder)
		return []
	files.sort_custom(func(a: String, b: String) -> bool:
		return _file_size(a) < _file_size(b))
	var out: Array = []
	for i in mini(limit, files.size()):
		var stream := load(files[i]) as AudioStream
		if stream != null:
			out.append(stream)
	return out


func _list_audio(folder: String, depth: int = 2) -> Array:
	var out: Array = []
	var dir := DirAccess.open(folder)
	if dir == null:
		return out
	for f in dir.get_files():
		var ext := String(f).get_extension().to_lower()
		if ext == "wav" or ext == "ogg" or ext == "mp3":
			out.append(folder.path_join(f))
	if depth > 0:
		for sub in dir.get_directories():
			out.append_array(_list_audio(folder.path_join(sub), depth - 1))
	return out


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 1 << 30
	var size := f.get_length()
	f.close()
	return size


## Для отладки: сколько живых сверчков и играет ли ветер.
func get_debug_info() -> Dictionary:
	return {
		"crickets": _active_crickets(),
		"crickets_children": _crickets.size(),
		"wind_playing": _wind_player != null and is_instance_valid(_wind_player) and _wind_player.playing,
		"cricket_streams": _cricket_streams.size(),
		"wind_streams": _wind_streams.size(),
	}

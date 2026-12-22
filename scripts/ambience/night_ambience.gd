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

@export_group("Сверчки")
## CONTINUOUS — один непрерывный слой сверчков (без «качелей» при ходьбе),
## SPATIAL — старый режим: 3D-источники в кустах, появляются и затухают.
@export_enum("Continuous", "Spatial") var crickets_mode: int = 0
## Громкость непрерывного слоя, дБ.
@export var bed_volume_db: float = -22.0
## Медленное «дыхание» громкости слоя, дБ.
@export var bed_modulation_db: float = 1.5
## Скорость дыхания (циклов в секунду).
@export var bed_modulation_speed: float = 0.11
## Сколько треков слоя держать в памяти (файлы большие).
@export var bed_streams: int = 2
## Кроссфейд между треками слоя, сек.
@export var bed_crossfade: float = 6.0
## Плавный вход слоя при старте, сек.
@export var bed_fade_in: float = 4.0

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
@export var crickets_volume_db: float = -14.0
## Громкость вплотную к кусту (чтобы не глохнуть), дБ.
@export var crickets_near_distance: float = 2.0
@export var crickets_near_db: float = -24.0
## Дистанция, на которой громкость равна crickets_volume_db.
@export var crickets_ref_distance: float = 5.0
## Дистанция, на которой сверчков почти не слышно.
@export var crickets_far_distance: float = 12.0
@export var crickets_far_db: float = -60.0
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

@export var wind_volume_db: float = -20.0
@export var wind_fade_in: float = 3.5
@export var wind_fade_out: float = 4.5
@export var wind_max_streams: int = 32

var _rng := RandomNumberGenerator.new()
var _player: Node3D
var _scatter: Node
var _cricket_streams: Array = []
var _wind_streams: Array = []
var _cricket_timer := 0.0
var _wind_timer := 0.0
var _crickets: Array = []
var _wind_player: AudioStreamPlayer

var _bed_players: Array = []
var _bed_fades: Array = [0.0, 0.0]
var _bed_active := 0
var _bed_switching := false
var _bed_time := 0.0
var _bed_started := false
var _bed_last_stream := -1


func _ready() -> void:
	_rng.randomize()
	_player = _find_player()
	_scatter = _find_scatter()
	_wind_streams = _load_pool(wind_folder, wind_max_streams)
	_wind_timer = _rng.randf_range(wind_min_interval, wind_max_interval)
	if crickets_mode == 0:
		call_deferred("_start_bed")
	else:
		_cricket_timer = _rng.randf_range(crickets_min_interval, crickets_max_interval)


func _process(delta: float) -> void:
	if crickets_mode == 0:
		_update_bed(delta)
	else:
		# далёких сверчков убираем — они освобождают слоты для новых
		_update_crickets(delta)

		_cricket_timer -= delta
		if _cricket_timer <= 0.0:
			_cricket_timer = _rng.randf_range(crickets_min_interval, crickets_max_interval)
			_spawn_crickets()

	if _wind_timer > 0.0:
		_wind_timer -= delta
		if _wind_timer <= 0.0:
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


## ------------------- Непрерывный слой сверчков -------------------

## Два плеера, которые по очереди играют длинные треки с кроссфейдом:
## звук не прерывается и не «качается» при ходьбе.
func _start_bed() -> void:
	if _bed_started:
		return
	_cricket_streams = _load_pool(crickets_folder, maxi(bed_streams, 2))
	if _cricket_streams.is_empty():
		return
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.name = "CricketBed%d" % i
		p.bus = _bus()
		p.volume_db = -80.0
		add_child(p)
		_bed_players.append(p)
	_bed_players[0].stream = _next_bed_stream()
	_bed_players[0].play()
	_bed_fades[0] = 0.0
	_bed_active = 0
	_bed_started = true
	if debug_log:
		print("[Ambience] cricket bed started, streams=", _cricket_streams.size())


func _next_bed_stream() -> AudioStream:
	var idx := _rng.randi() % _cricket_streams.size()
	if _cricket_streams.size() > 1 and idx == _bed_last_stream:
		idx = (idx + 1) % _cricket_streams.size()
	_bed_last_stream = idx
	return _cricket_streams[idx]


func _begin_bed_crossfade() -> void:
	var other := 1 - _bed_active
	var p: AudioStreamPlayer = _bed_players[other]
	p.stream = _next_bed_stream()
	p.volume_db = -80.0
	_bed_fades[other] = 0.0
	p.play()
	_bed_switching = true
	if debug_log:
		print("[Ambience] cricket bed crossfade")


func _update_bed(delta: float) -> void:
	if not _bed_started or _bed_players.is_empty():
		return
	_bed_time += delta

	# медленное «дыхание» громкости, чтобы слой не был мёртвым
	var lfo := (sin(_bed_time * TAU * bed_modulation_speed) * 0.6
		+ sin(_bed_time * TAU * bed_modulation_speed * 2.3 + 1.2) * 0.4) * bed_modulation_db

	var active: AudioStreamPlayer = _bed_players[_bed_active]
	if not _bed_switching and active.playing and active.stream != null:
		var length := active.stream.get_length()
		if length > 0.0 and active.get_playback_position() >= length - bed_crossfade:
			_begin_bed_crossfade()

	if _bed_switching:
		var other := 1 - _bed_active
		var step := delta / maxf(bed_crossfade, 0.1)
		_bed_fades[_bed_active] = maxf(float(_bed_fades[_bed_active]) - step, 0.0)
		_bed_fades[other] = minf(float(_bed_fades[other]) + step, 1.0)
		if float(_bed_fades[_bed_active]) <= 0.0:
			active.stop()
			_bed_active = other
			_bed_switching = false
	else:
		var step2 := delta / maxf(bed_fade_in, 0.1)
		_bed_fades[_bed_active] = minf(float(_bed_fades[_bed_active]) + step2, 1.0)

	for i in _bed_players.size():
		var p: AudioStreamPlayer = _bed_players[i]
		p.volume_db = bed_volume_db + lfo + linear_to_db(maxf(float(_bed_fades[i]), 0.0001))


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
	# Громкость от расстояния считаем сами по кривой ниже.
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.pitch_scale = _rng.randf_range(0.97, 1.03)
	add_child(p)
	p.global_position = pos
	p.play()

	var duration := _rng.randf_range(crickets_min_duration, crickets_max_duration)
	if p.stream.get_length() > 0.0:
		duration = minf(duration, maxf(p.stream.get_length() - crickets_fade_out - 0.3, 0.5))

	p.set_meta("age", 0.0)
	p.set_meta("fade", 0.0)
	p.set_meta("duration", duration)
	p.set_meta("leaving", false)
	p.set_meta("fade_time", crickets_fade_out)
	_crickets.append(p)

	if debug_log:
		print("[Ambience] crickets at ", snappedf(p.global_position.distance_to(_player.global_position), 0.1),
			" m, ", snappedf(duration, 0.1), " s")


## Сколько сверчков реально занимают слоты (затухающие уже не считаются).
func _active_crickets() -> int:
	var count := 0
	for p in _crickets:
		if is_instance_valid(p) and not bool(p.get_meta("leaving", false)):
			count += 1
	return count


## Громкость по расстоянию: у куста тише, на 5 м базовая, после 12 м почти тишина.
func _distance_db(d: float) -> float:
	if d <= crickets_near_distance:
		return crickets_near_db
	if d <= crickets_ref_distance:
		var t := (d - crickets_near_distance) \
				/ maxf(crickets_ref_distance - crickets_near_distance, 0.01)
		return lerpf(crickets_near_db, crickets_volume_db, t)
	if d <= crickets_far_distance:
		var t2 := (d - crickets_ref_distance) / maxf(crickets_far_distance - crickets_ref_distance, 0.01)
		# к краю затухает быстрее, чем линейно
		return lerpf(crickets_volume_db, crickets_far_db, t2 * t2)
	return crickets_far_db


## Ведёт возраст, затухание и громкость каждого сверчка.
func _update_crickets(delta: float) -> void:
	if _player == null:
		return
	for p in _crickets.duplicate():
		if not is_instance_valid(p):
			_crickets.erase(p)
			continue

		var dist: float = p.global_position.distance_to(_player.global_position)
		var age: float = float(p.get_meta("age", 0.0)) + delta
		p.set_meta("age", age)
		var fade: float = float(p.get_meta("fade", 0.0))
		var leaving: bool = bool(p.get_meta("leaving", false))

		if not leaving:
			if age >= float(p.get_meta("duration", 10.0)):
				leaving = true
				p.set_meta("fade_time", crickets_fade_out)
			elif dist > crickets_despawn_distance:
				leaving = true
				p.set_meta("fade_time", crickets_despawn_fade)
			if leaving:
				p.set_meta("leaving", true)

		if leaving:
			fade = maxf(fade - delta / maxf(float(p.get_meta("fade_time", 1.0)), 0.05), 0.0)
			if fade <= 0.0:
				p.stop()
				p.queue_free()
				_crickets.erase(p)
				continue
		else:
			fade = minf(fade + delta / maxf(crickets_fade_in, 0.01), 1.0)

		p.set_meta("fade", fade)
		p.volume_db = _distance_db(dist) + linear_to_db(maxf(fade, 0.0001))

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

	var p := AudioStreamPlayer.new()
	p.stream = _wind_streams[_rng.randi() % _wind_streams.size()]
	p.bus = _bus()
	p.volume_db = -80.0
	p.pitch_scale = _rng.randf_range(0.95, 1.05)
	add_child(p)
	p.play()
	_wind_player = p

	# Пока трек играет, таймер следующего ветра на паузе (-1).
	_wind_timer = -1.0
	_run_wind(p)


## Играет трек ЦЕЛИКОМ (сколько он длится, столько и звучит),
## с плавным входом и плавным затуханием в конце.
func _run_wind(p: AudioStreamPlayer) -> void:
	var length := 0.0
	if p.stream != null:
		length = p.stream.get_length()

	# Затухание должно успеть закончиться до конца файла.
	var fade_out := wind_fade_out
	if length > 0.0:
		fade_out = minf(wind_fade_out, length * 0.35)
	var play_time := length
	if play_time <= 0.0:
		play_time = 12.0
	var fade_in := minf(wind_fade_in, play_time * 0.3)

	if debug_log:
		print("[Ambience] wind full track ", snappedf(play_time, 0.1), " s, target ",
			snappedf(wind_volume_db, 0.1), " dB (fade in ", snappedf(fade_in, 0.1),
			", fade out ", snappedf(fade_out, 0.1), ")")

	var fade_in_tw := create_tween()
	fade_in_tw.tween_property(p, "volume_db", wind_volume_db, fade_in)

	await get_tree().create_timer(maxf(play_time - fade_out, 0.5)).timeout
	if not is_instance_valid(p):
		_wind_timer = _rng.randf_range(wind_min_interval, wind_max_interval)
		return
	var fade_out_tw := create_tween()
	fade_out_tw.tween_property(p, "volume_db", -80.0, fade_out)
	await fade_out_tw.finished
	if is_instance_valid(p):
		p.stop()
		p.queue_free()
	if _wind_player == p:
		_wind_player = null

	# Следующий ветер — только после конца трека + случайная пауза.
	_wind_timer = _rng.randf_range(wind_min_interval, wind_max_interval)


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
		# В экспортированной сборке DirAccess отдаёт только *.import-обёртки,
		# поэтому имя ресурса берём без суффикса и убираем дубли.
		var file := String(f)
		if file.ends_with(".import"):
			file = file.trim_suffix(".import")
		var ext := file.get_extension().to_lower()
		if ext == "wav" or ext == "ogg" or ext == "mp3":
			var full := folder.path_join(file)
			if not out.has(full):
				out.append(full)
	if depth > 0:
		for sub in dir.get_directories():
			out.append_array(_list_audio(folder.path_join(sub), depth - 1))
	return out


func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f != null:
		var size := f.get_length()
		f.close()
		return size
	# В экспортированной сборке исходного файла в PCK нет — берём размер
	# импортированного ресурса из .import. Иначе все файлы получали одинаковый
	# вес и в билд попадали случайные (более громкие и длинные) треки.
	var imp := FileAccess.open(path + ".import", FileAccess.READ)
	if imp == null:
		return 1 << 30
	var text := imp.get_as_text()
	imp.close()
	var re := RegEx.new()
	re.compile("(?m)^path=\"([^\"]+)\"")
	var found := re.search(text)
	if found == null:
		return 1 << 30
	var dest_path := found.get_string(1)
	var dest := FileAccess.open(dest_path, FileAccess.READ)
	if dest == null:
		return 1 << 30
	var imported_size := dest.get_length()
	dest.close()
	return imported_size


## Для отладки: сколько живых сверчков и играет ли ветер.
func get_debug_info() -> Dictionary:
	return {
		"crickets": _active_crickets(),
		"crickets_children": _crickets.size(),
		"wind_playing": _wind_player != null and is_instance_valid(_wind_player) and _wind_player.playing,
		"cricket_streams": _cricket_streams.size(),
		"wind_streams": _wind_streams.size(),
	}

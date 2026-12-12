extends Node3D
## Монстр. Два режима:
##   tease — стоит и смотрит на игрока (idle), потом его убирает директор;
##   chase — всегда идёт к игроку, у ближней дистанции бьёт.

signal attacked

@export var chase_speed: float = 2.6
@export var attack_range: float = 1.8
@export var attack_impact_delay: float = 0.45
@export var attack_cooldown: float = 2.5
@export var ground_offset: float = 0.0
## Поправка, если модель смотрит не вперёд (градусы вокруг вертикали).
@export var face_yaw_offset_degrees: float = 0.0

@export_group("Material fix")
## Принудительно убрать «зеркальность» материала модели (в glb roughness=0).
@export var force_matte_surface: bool = true
@export var surface_roughness: float = 0.72
@export var surface_specular: float = 0.25

@export_group("Footsteps")
@export var footstep_enabled: bool = true
@export var footstep_sfx_root: String = "res://assets/audio/sfx/Footsteps/"
@export var footstep_volume_db: float = -6.0
@export var footstep_pitch_min: float = 0.92
@export var footstep_pitch_max: float = 1.08
## Сколько шагов в одном цикле анимации ходьбы.
@export var steps_per_cycle: int = 2
## Сдвиг фазы шагов (0..1), если анимация начинается не с шага.
@export var footstep_phase_offset: float = 0.0
@export var footstep_audible_distance: float = 30.0
## id текстуры Terrain3D -> имя папки звуков (как у игрока).
@export var terrain_surfaces: Dictionary = {0: "dirt", 1: "grass"}
@export var default_surface: String = "concrete"
@export var prop_meta_key: String = "surface"
@export var bus_name: String = "SFX"

@export_group("Animations")
## Явные имена клипов; если пусто — ищутся по подстроке, затем по индексу.
@export var idle_anim := ""
@export var chase_anim := ""
@export var attack_anim := ""

var mode := "tease"
var player: Node3D
var terrain: Node

var _ap: AnimationPlayer
var _anims: Array = []
var _attacking := false
var _cooldown := 0.0

var _foot_sets: Dictionary = {}
var _foot_players: Array = []
var _foot_index := 0
var _prev_phase := -1.0
var _steps_played := 0
var _last_surface := ""


func _ready() -> void:
	add_to_group("monster")
	_ap = find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _ap != null:
		_anims = _ap.get_animation_list()
	player = _find_player()
	terrain = _find_terrain()
	_fix_materials()
	_setup_footsteps()
	_play("idle")


func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		player = _find_player()
		if player == null:
			return

	_face_player()

	if mode == "tease":
		_play("idle")
		return

	_cooldown = maxf(_cooldown - delta, 0.0)
	if _attacking:
		return

	var target := player.global_position
	var flat := Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
	var dist := flat.length()

	if dist > attack_range:
		global_position += flat.normalized() * chase_speed * delta
		_keep_ground()
		_play("chase")
		_update_footsteps()
	else:
		_prev_phase = -1.0
		if _cooldown <= 0.0:
			_start_attack()
		else:
			_play("idle")


## В glb у материала roughnessFactor = 0 и нулевой clearcoat, из-за чего
## фонарик рисует белые блики-полоски по граням. Делаем поверхность матовой.
func _fix_materials() -> void:
	if not force_matte_surface:
		return
	var stack: Array = [self]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mesh: Mesh = (n as MeshInstance3D).mesh
			for s in mesh.get_surface_count():
				var mat: Material = mesh.surface_get_material(s)
				if mat is StandardMaterial3D:
					var sm := mat as StandardMaterial3D
					sm.roughness = surface_roughness
					sm.metallic_specular = surface_specular
					if "clearcoat_enabled" in sm:
						sm.set("clearcoat_enabled", false)
		for c in n.get_children():
			stack.append(c)


func setup(new_mode: String, target: Node3D) -> void:
	mode = new_mode
	player = target
	_play("idle")


## Поворот только по вертикали (в Godot это ось Y): никакого наклона/крена.
func _face_player() -> void:
	if player == null:
		return
	var d := Vector3(player.global_position.x - global_position.x, 0.0,
		player.global_position.z - global_position.z)
	if d.length_squared() < 0.0001:
		return
	rotation = Vector3(0.0, atan2(d.x, d.z) + deg_to_rad(face_yaw_offset_degrees), 0.0)


func _keep_ground() -> void:
	if terrain == null:
		return
	var data: Object = terrain.get("data")
	if data == null:
		return
	var h := float(data.get_height(Vector3(global_position.x, 0.0, global_position.z)))
	if is_finite(h):
		global_position.y = h + ground_offset


func _start_attack() -> void:
	_attacking = true
	_cooldown = attack_cooldown
	_play("attack", true)

	await get_tree().create_timer(attack_impact_delay).timeout
	if not is_inside_tree():
		return
	if player != null and is_instance_valid(player):
		var d := Vector2(player.global_position.x - global_position.x,
			player.global_position.z - global_position.z).length()
		if d <= attack_range + 0.7:
			attacked.emit()

	var rest := maxf(_anim_length("attack") - attack_impact_delay, 0.1)
	await get_tree().create_timer(rest).timeout
	if not is_inside_tree():
		return
	_attacking = false


func _anim_length(kind: String) -> float:
	if _ap == null:
		return 0.5
	var name := _anim_name(kind)
	if name == "":
		return 0.5
	var anim := _ap.get_animation(name)
	return anim.length if anim != null else 0.5


func _play(kind: String, once: bool = false) -> void:
	if _ap == null or _anims.is_empty():
		return
	var name := _anim_name(kind)
	if name == "":
		return
	var anim := _ap.get_animation(name)
	if anim != null:
		anim.loop_mode = Animation.LOOP_NONE if once else Animation.LOOP_LINEAR
	if _ap.current_animation != name or not _ap.is_playing():
		_ap.play(name, 0.15)


func _anim_name(kind: String) -> String:
	if _anims.is_empty():
		return ""
	var explicit := idle_anim
	if kind == "chase":
		explicit = chase_anim
	elif kind == "attack":
		explicit = attack_anim
	if not explicit.is_empty() and _anims.has(explicit):
		return explicit

	var hints := {
		"idle": ["idle", "stand"],
		"chase": ["chase", "walk", "run", "move"],
		"attack": ["attack", "hit", "strike"],
	}
	var keys: Array = hints.get(kind, [])
	for a in _anims:
		var lower := String(a).to_lower()
		for k in keys:
			if lower.contains(k):
				return String(a)

	var index := 0
	if kind == "chase":
		index = 1
	elif kind == "attack":
		index = 2
	return String(_anims[mini(index, _anims.size() - 1)])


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

## ------------------------------- Шаги -------------------------------


func _setup_footsteps() -> void:
	if not footstep_enabled:
		return
	_load_footstep_sets()
	for i in 3:
		var p := AudioStreamPlayer3D.new()
		p.name = "Footstep%d" % i
		if AudioServer.get_bus_index(bus_name) >= 0:
			p.bus = bus_name
		p.max_distance = footstep_audible_distance
		p.unit_size = 6.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_foot_players.append(p)


func _load_footstep_sets() -> void:
	var dir := DirAccess.open(footstep_sfx_root)
	if dir == null:
		push_warning("Monster: не найдена папка " + footstep_sfx_root)
		return
	for sub in dir.get_directories():
		var surface := String(sub).get_slice("_", 0).to_lower()
		var folder := footstep_sfx_root.path_join(sub)
		for file in DirAccess.get_files_at(folder):
			var ext := String(file).get_extension().to_lower()
			if ext != "wav" and ext != "ogg" and ext != "mp3":
				continue
			var s := load(folder.path_join(file)) as AudioStream
			if s == null:
				continue
			if not _foot_sets.has(surface):
				_foot_sets[surface] = []
			_foot_sets[surface].append(s)


## Шаги привязаны к фазе клипа ходьбы: steps_per_cycle шагов на цикл.
func _update_footsteps() -> void:
	if not footstep_enabled or _ap == null or _foot_players.is_empty():
		return
	var chase_name := _anim_name("chase")
	var walking := mode == "chase" and not _attacking \
			and _ap.current_animation == chase_name and _ap.is_playing()
	if not walking:
		_prev_phase = -1.0
		return

	var length := _ap.current_animation_length
	if length <= 0.0:
		return
	var phase := _ap.get_current_animation_position() / length
	if _prev_phase < 0.0:
		_prev_phase = phase
		return

	var steps := maxi(steps_per_cycle, 1)
	for i in steps:
		var mark := fmod(float(i) / float(steps) + footstep_phase_offset, 1.0)
		if _crossed_mark(_prev_phase, phase, mark):
			_play_footstep()
	_prev_phase = phase


func _crossed_mark(prev: float, cur: float, mark: float) -> bool:
	if cur >= prev:
		return prev < mark and mark <= cur
	# клип зациклился
	return mark > prev or mark <= cur


func _play_footstep() -> void:
	var surface := _detect_ground_surface()
	var streams: Array = _foot_sets.get(surface, [])
	if streams.is_empty():
		streams = _foot_sets.get(default_surface, [])
	if streams.is_empty() and not _foot_sets.is_empty():
		streams = _foot_sets.values()[0]
	if streams.is_empty():
		return

	var p: AudioStreamPlayer3D = _foot_players[_foot_index]
	_foot_index = (_foot_index + 1) % _foot_players.size()
	p.stream = streams[randi() % streams.size()]
	p.volume_db = footstep_volume_db + randf_range(-1.5, 1.5)
	p.pitch_scale = randf_range(footstep_pitch_min, footstep_pitch_max)
	p.global_position = global_position + Vector3.UP * 0.15
	p.play()
	_steps_played += 1
	_last_surface = surface


func _detect_ground_surface() -> String:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return default_surface
	var from := global_position + Vector3.UP * 0.4
	var query := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * 2.0, 1)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return default_surface

	var collider := hit.get("collider") as Node
	if collider == null:
		return default_surface

	var node := collider
	while node != null:
		if String(node.get_class()) == "Terrain3D":
			return _terrain_surface(node, hit.get("position"))
		node = node.get_parent()

	node = collider
	while node != null:
		if node.has_meta(prop_meta_key):
			return String(node.get_meta(prop_meta_key)).to_lower()
		node = node.get_parent()
	return default_surface


func _terrain_surface(terrain_node: Node, pos: Vector3) -> String:
	var data: Object = terrain_node.get("data")
	if data == null:
		return default_surface
	var base_id := int(data.get_control_base_id(pos))
	var overlay_id := int(data.get_control_overlay_id(pos))
	var blend := float(data.get_control_blend(pos))
	var tex_id := base_id
	if overlay_id != base_id and blend >= 0.5:
		tex_id = overlay_id
	if terrain_surfaces.has(tex_id):
		return String(terrain_surfaces[tex_id])
	return default_surface


## Для отладки/тестов.
func get_steps_played() -> int:
	return _steps_played


func get_last_surface() -> String:
	return _last_surface
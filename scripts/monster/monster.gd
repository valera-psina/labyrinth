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


func _ready() -> void:
	add_to_group("monster")
	_ap = find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _ap != null:
		_anims = _ap.get_animation_list()
	player = _find_player()
	terrain = _find_terrain()
	_fix_materials()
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
	else:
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

extends Node
## Взаимодействия игрока:
## - F: прочитать записку / открыть ворота / подобрать предмет / фонарик;
## - G: выбросить предмет из рук;
## - 1..3: выбор слота инвентаря (1 — пустые руки).

@export var interact_distance: float = 2.0
@export var note_group: String = "note"
@export var pickup_group: String = "pickup"
@export var gate_group: String = "gate"
@export var key_item_id: String = "gate_key"
@export var interact_mask: int = 1
@export var drop_forward: float = 1.1
@export var drop_ray_length: float = 3.0

var _player: CharacterBody3D
var _camera: Camera3D
var _inventory: Node
var _hud: Node
var _notes: Node
var _target: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = get_parent() as CharacterBody3D
	if _player != null:
		_camera = _player.get_node_or_null("Head/Camera3D") as Camera3D
		_inventory = _player.get_node_or_null("Inventory")
		_hud = _player.get_node_or_null("HUD")
		_notes = _player.get_node_or_null("NoteReader")


func _process(_delta: float) -> void:
	if _is_pause_menu_open():
		_set_prompt("")
		return
	if _notes != null and bool(_notes.call("is_open")):
		_set_prompt("")
		return

	_target = _detect()
	var prompt := ""
	if _target != null:
		if _target.is_in_group(note_group):
			prompt = "F — прочитать записку"
		elif _target.is_in_group(gate_group):
			if _has_key():
				prompt = "F — отпереть ворота"
			else:
				prompt = "Нужен ключ от ворот"
		elif _target.is_in_group(pickup_group):
			prompt = "F — подобрать"
	elif _inventory != null and _inventory.get_selected_item() != null:
		prompt = "G — выбросить"
		if _inventory.equipped_has_toggle():
			prompt = "F — фонарик    " + prompt
	_set_prompt(prompt)


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if _is_pause_menu_open():
		return
	var key := event as InputEventKey

	if _notes != null and bool(_notes.call("is_open")):
		if key.physical_keycode == KEY_F or key.physical_keycode == KEY_ESCAPE:
			_notes.call("close")
			get_viewport().set_input_as_handled()
		return

	if key.physical_keycode >= KEY_1 and key.physical_keycode <= KEY_9:
		var slot := int(key.physical_keycode) - int(KEY_1)
		if _inventory != null and slot < _inventory.get("slot_count"):
			_inventory.call("select_slot", slot)
			get_viewport().set_input_as_handled()
		return

	if key.physical_keycode == KEY_F:
		if _target != null and _target.is_in_group(note_group):
			if _notes != null:
				_notes.call("open")
			get_viewport().set_input_as_handled()
		elif _target != null and _target.is_in_group(gate_group):
			_try_open_gate()
			get_viewport().set_input_as_handled()
		elif _target != null and _target.is_in_group(pickup_group):
			_pickup(_target)
			get_viewport().set_input_as_handled()
		elif _inventory != null and _inventory.equipped_has_toggle():
			_inventory.call("toggle_equipped")
			get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_G:
		_drop()
		get_viewport().set_input_as_handled()


func _is_pause_menu_open() -> bool:
	for n in get_tree().get_nodes_in_group("pause_menu"):
		if n.has_method("is_open") and bool(n.call("is_open")):
			return true
	return false


func _has_key() -> bool:
	return _inventory != null and bool(_inventory.call("has_item_id", key_item_id))


func _try_open_gate() -> void:
	if not _has_key():
		return
	_inventory.call("remove_item_id", key_item_id)
	var scene := get_tree().current_scene
	if scene == null:
		scene = get_tree().root
	var victory := scene.get_node_or_null("VictoryScreen")
	if victory == null:
		victory = get_tree().root.find_child("VictoryScreen", true, false)
	if victory != null and victory.has_method("show_victory"):
		victory.call("show_victory")


func _set_prompt(text: String) -> void:
	if _hud != null and _hud.has_method("set_prompt"):
		_hud.call("set_prompt", text)


## Что под прицелом: записка, ворота или предмет.
func _detect() -> Node:
	if _camera == null or _player == null:
		return null
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	if space == null:
		return null

	var from := _camera.global_position
	var forward := -_camera.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(
			from + forward * 0.05, from + forward * interact_distance, interact_mask)
	query.exclude = [_player.get_rid()]
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return null

	var collider := hit.get("collider") as Node
	if collider == null:
		return null

	var node := collider
	while node != null:
		if node.is_in_group(note_group) or node.is_in_group(pickup_group) or node.is_in_group(gate_group):
			return node
		node = node.get_parent()
	return null


func _pickup(node: Node) -> void:
	if _inventory == null:
		return
	var item = node.get("item")
	if item == null:
		return
	if _inventory.call("add_item", item):
		node.queue_free()
		_target = null
		_set_prompt("")
	else:
		_set_prompt("Инвентарь полон")


func _drop() -> void:
	if _inventory == null:
		return
	var index: int = _inventory.get_selected_index()
	var item: ItemData = _inventory.call("take_at", index)
	if item == null:
		return
	if item.world_scene_path.is_empty() or not ResourceLoader.exists(item.world_scene_path):
		push_warning("Interaction: у предмета нет сцены для выброса")
		return

	var node: Node3D = (load(item.world_scene_path) as PackedScene).instantiate()
	var scene := get_tree().current_scene
	if scene == null:
		scene = get_tree().root
	scene.add_child(node)

	var forward := -_camera.global_transform.basis.z
	# Запасная точка — на полу перед игроком (по горизонтальному взгляду),
	# а не на высоте глаз: предмет не зависнет в воздухе, если луч промахнётся.
	var flat := Vector3(forward.x, 0.0, forward.z)
	flat = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.ZERO
	var pos := _player.global_position + flat * drop_forward + Vector3.UP * 0.05
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(
				pos + Vector3.UP * 1.5, pos - Vector3.UP * drop_ray_length, interact_mask)
		query.exclude = [_player.get_rid()]
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			pos = hit.get("position") + Vector3.UP * 0.05
	# Через place_at, чтобы покачивание отсчитывалось от новой высоты.
	if node.has_method("place_at"):
		node.call("place_at", pos)
	else:
		node.global_position = pos

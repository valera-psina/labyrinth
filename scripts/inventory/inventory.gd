extends Node
## Инвентарь: слот 0 — пустые руки, слоты 1..N — предметы (по умолчанию 2).
## Выбранный предмет инстанцируется в HandRig и показывается в руках.

signal slots_changed
signal equipped_changed(item)
signal item_added(item)

## Всего слотов, включая руки.
@export var slot_count: int = 3
## Узел-держатель в руках.
@export var hand_rig_path: NodePath = ^"../Head/HandRig"

var _slots: Array = []
var _selected := 0
var _rig: Node3D
var _held: Node = null


func _ready() -> void:
	add_to_group("inventory")
	_slots.resize(slot_count)
	_rig = get_node_or_null(hand_rig_path) as Node3D
	_refresh_held()


## Положить предмет в первый свободный слот (не в руки).
func add_item(item: ItemData) -> bool:
	if item == null:
		return false
	for i in range(1, _slots.size()):
		if _slots[i] == null:
			_slots[i] = item
			# если положили в выбранный слот — сразу берём в руки
			if i == _selected:
				_refresh_held()
			item_added.emit(item)
			slots_changed.emit()
			return true
	return false


## Забрать предмет из слота (для выброса). Возвращает ItemData или null.
func take_at(index: int) -> ItemData:
	if index < 1 or index >= _slots.size():
		return null
	var item: ItemData = _slots[index]
	if item == null:
		return null
	_slots[index] = null
	if index == _selected:
		_refresh_held()
	slots_changed.emit()
	return item


## Выбрать слот (0 — пустые руки).
func select_slot(index: int) -> void:
	if index < 0 or index >= _slots.size():
		return
	if index == _selected:
		return
	_selected = index
	_refresh_held()
	slots_changed.emit()


func get_selected_index() -> int:
	return _selected


func get_selected_item() -> ItemData:
	if _selected <= 0:
		return null
	return _slots[_selected]


func get_slot_item(index: int) -> ItemData:
	if index < 0 or index >= _slots.size():
		return null
	return _slots[index]


## Есть ли в инвентаре предмет с таким id.
func has_item_id(id: String) -> bool:
	for i in range(1, _slots.size()):
		var it: ItemData = _slots[i]
		if it != null and String(it.id) == id:
			return true
	return false


## Забрать предмет с таким id (для использования ключа и т.п.).
func remove_item_id(id: String) -> bool:
	for i in range(1, _slots.size()):
		var it: ItemData = _slots[i]
		if it != null and String(it.id) == id:
			_slots[i] = null
			if i == _selected:
				_refresh_held()
			slots_changed.emit()
			return true
	return false


func is_full() -> bool:
	for i in range(1, _slots.size()):
		if _slots[i] == null:
			return false
	return true


## Переключить активность предмета в руках (фонарик).
func toggle_equipped() -> void:
	if _held != null and _held.has_method("toggle"):
		_held.call("toggle")


## Есть ли у предмета в руках переключатель (фонарик и т.п.).
func equipped_has_toggle() -> bool:
	return _held != null and _held.has_method("toggle")


func _refresh_held() -> void:
	if _held != null and is_instance_valid(_held):
		_held.queue_free()
	_held = null

	var item := get_selected_item()
	if item == null or item.held_scene_path.is_empty():
		equipped_changed.emit(null)
		return
	if not ResourceLoader.exists(item.held_scene_path):
		push_warning("Inventory: не найдена сцена предмета " + item.held_scene_path)
		equipped_changed.emit(null)
		return

	var packed := load(item.held_scene_path) as PackedScene
	if packed == null:
		equipped_changed.emit(null)
		return

	var inst := packed.instantiate()
	inst.transform = Transform3D(
		Basis.from_euler(item.held_rotation_degrees * (PI / 180.0)).scaled(Vector3.ONE * item.held_scale),
		item.held_offset)
	if _rig == null:
		_rig = get_node_or_null(hand_rig_path) as Node3D
	if _rig != null:
		_rig.add_child(inst)
	else:
		add_child(inst)
	_held = inst

	if inst.has_method("set_active"):
		inst.call("set_active", true, false)
	equipped_changed.emit(item)

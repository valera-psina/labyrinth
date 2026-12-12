extends StaticBody3D
## Предмет, лежащий в мире: медленно вращается, слегка покачивается,
## подбирается системой подбора (группа "pickup").

## Что это за предмет.
@export var item: ItemData
## Скорость вращения, рад/с.
@export var spin_speed: float = 1.4
## Амплитуда покачивания, м.
@export var bob_height: float = 0.035

var _base_y := 0.0
var _time := 0.0


func _ready() -> void:
	add_to_group("pickup")
	_base_y = position.y
	_time = randf() * TAU


func _process(delta: float) -> void:
	_time += delta
	rotation.y += spin_speed * delta
	position.y = _base_y + sin(_time * 2.0) * bob_height

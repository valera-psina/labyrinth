extends Resource
class_name ItemData
## Описание предмета инвентаря. Пути к сценам хранятся строками,
## чтобы не было циклических ссылок сцен и ресурсов.

## Уникальный id (например "flashlight", "gate_key").
@export var id: String = ""
## Название для UI.
@export var display_name: String = ""
## Цвет плашки в хотбаре.
@export var color: Color = Color(0.8, 0.8, 0.8, 1.0)

## Сцена предмета, который кладётся на землю (подбор/выбрасывание).
@export_file("*.tscn") var world_scene_path: String = ""
## Модель предмета в руках (необязательно; пусто — в руках ничего).
@export_file("*.tscn") var held_scene_path: String = ""

## Смещение модели в руках относительно держателя.
@export var held_offset: Vector3 = Vector3.ZERO
## Поворот модели в руках, градусы.
@export var held_rotation_degrees: Vector3 = Vector3.ZERO
## Масштаб модели в руках.
@export var held_scale: float = 1.0

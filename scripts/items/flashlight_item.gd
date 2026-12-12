extends Node3D
## Предмет «фонарик»: включает/выключает источник света и тихо щёлкает.
## Позиционированием в руках занимается HandRig, этот скрипт только про свет.

@export_file("*.mp3", "*.wav", "*.ogg") var toggle_sound_path: String = "res://assets/audio/sfx/flashlight/flashlight-turn-off_fjvmtq4o.mp3"
@export var toggle_sound_db: float = -14.0
@export var toggle_pitch_min: float = 0.97
@export var toggle_pitch_max: float = 1.03
## Включён ли свет, когда предмет только появился.
@export var starts_active: bool = false

var _light: SpotLight3D
var _sound: AudioStreamPlayer
var _active := false


func _ready() -> void:
	_light = find_child("SpotLight3D", true, false) as SpotLight3D
	_sound = AudioStreamPlayer.new()
	_sound.name = "ToggleSound"
	if AudioServer.get_bus_index("SFX") >= 0:
		_sound.bus = "SFX"
	add_child(_sound)
	if not toggle_sound_path.is_empty() and ResourceLoader.exists(toggle_sound_path):
		_sound.stream = load(toggle_sound_path) as AudioStream
	set_active(starts_active, false)


## Включить/выключить свет. play_sound=false — без щелчка (для старта).
func set_active(value: bool, play_sound: bool = true) -> void:
	var changed := value != _active
	_active = value
	if _light != null:
		_light.visible = value
	if play_sound and changed and _sound != null and _sound.stream != null:
		_sound.volume_db = toggle_sound_db
		_sound.pitch_scale = randf_range(toggle_pitch_min, toggle_pitch_max)
		_sound.play()


func toggle() -> void:
	set_active(not _active)


func is_active() -> bool:
	return _active

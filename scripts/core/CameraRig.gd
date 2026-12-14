extends Node3D
## 第三人稱相機樞紐：Y=偏航（滑鼠），X=俯仰（滑鼠，夾限）。
## Camera3D 放在 +Z、-Y 偏移處並看向玩家上半身。

@export var player_path: NodePath
@export var distance := Constants.CAMERA_SPRING_DISTANCE

var _player: PlayerController = null
var _cam: Camera3D = null


func _ready() -> void:
	_player = get_node_or_null(player_path) as PlayerController
	_cam = $Camera3D
	if _player != null:
		_player.cam_pivot = self
		rotation.y = _player.rotation.y
		rotation.x = 0.30
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(_delta: float) -> void:
	if _player == null or _cam == null:
		return
	global_position = _player.global_position
	var target := Vector3(0, 0.95, 0)
	var horiz := cos(rotation.x) * distance
	_cam.position = Vector3(0, sin(rotation.x) * distance + 0.4, horiz)
	var eye := _cam.global_position
	var tgt := global_position + target
	var flat := Vector3(tgt.x - eye.x, 0, tgt.z - eye.z).length()
	_cam.rotation = Vector3(-atan2(eye.y - tgt.y, flat), 0.0, 0.0)

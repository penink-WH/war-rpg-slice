extends Node3D
## 第三人稱相機樞紐：Y=偏航（滑鼠），X=俯仰（滑鼠，夾限）。
## Camera3D 放在 +Z、-Y 偏移處並看向玩家上半身。
## iter-15：疊加 trauma 震動（CameraShake 註冊表），怒吼等事件用。

@export var player_path: NodePath
@export var distance := Constants.CAMERA_SPRING_DISTANCE

var _player: PlayerController = null
var _cam: Camera3D = null
var _trauma := 0.0
var _trauma_rate := 0.0
var _shake_t := 0.0


func _ready() -> void:
	_player = get_node_or_null(player_path) as PlayerController
	_cam = $Camera3D
	if _player != null:
		_player.cam_pivot = self
		rotation.y = _player.rotation.y
		rotation.x = 0.30
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	CameraShake.register(self)


func _exit_tree() -> void:
	CameraShake.unregister(self)


## 疊加震動：intensity 取最大值（不被弱震蓋掉弱方），rate = intensity/dur
func add_trauma(intensity: float, dur: float) -> void:
	intensity = clampf(intensity, 0.0, 1.0)
	if intensity <= 0.0 or dur <= 0.0:
		return
	_trauma = maxf(_trauma, intensity)
	_trauma_rate = maxf(_trauma_rate, intensity / dur)


func _physics_process(delta: float) -> void:
	if _player == null or _cam == null:
		return
	if _cam.get_parent() != self:
		# 截圖模式把相機摘去場景根釘機位（見 ScreenshotMode._roar_nail），
		# 摘走＝rig 停跟鏡，否則每物理幀把釘好的機位蓋回玩家後腦
		return
	global_position = _player.global_position
	var target := Vector3(0, 0.95, 0)
	var horiz := cos(rotation.x) * distance
	_cam.position = Vector3(0, sin(rotation.x) * distance + 0.4, horiz)
	var eye := _cam.global_position
	var tgt := global_position + target
	var flat := Vector3(tgt.x - eye.x, 0, tgt.z - eye.z).length()
	_cam.rotation = Vector3(-atan2(eye.y - tgt.y, flat), 0.0, 0.0)
	_apply_shake(delta)


## 震動疊在最內層 Camera3D（pivot 受滑鼠輸入控制，不碰）。
## trauma 線性衰減、振幅取平方：強震衰得快、尾巴收得柔。
func _apply_shake(delta: float) -> void:
	if _trauma <= 0.0:
		return
	_trauma = maxf(0.0, _trauma - _trauma_rate * delta)
	var shake := _trauma * _trauma
	_shake_t += delta
	# 固定頻率疊加正弦雜訊：x/y 用不同頻率組，避免對角線規律抖動
	var nx := sin(_shake_t * 47.0) * sin(_shake_t * 23.0)
	var ny := sin(_shake_t * 37.0) * sin(_shake_t * 13.0)
	_cam.position += Vector3(nx * 0.10 * shake, ny * 0.07 * shake, 0.0)
	_cam.rotation.x += ny * 0.02 * shake

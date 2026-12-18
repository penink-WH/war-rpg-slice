extends Node3D
## 第三人稱相機（2026-12-18 重寫）：
##  - 樞紐 = 玩家身上的注視點（Y=+PIVOT_HEIGHT）。Y 軸＝滑鼠偏航，X 軸＝俯仰
##    （負值＝相機抬高往下看，正值＝相機壓低往上看；PlayerController 滑鼠 Y 已對應）。
##  - Camera3D 是樞紐子節點，本地位置只放在 +Z = 距離、自身旋轉為零；世界
##    位置由樞紐旋轉「一次」得到。
##    ★ 舊版 Bug：把 sin/cos(pitch) 寫進 _cam.position，但 _cam 又掛在已旋轉
##      的樞紐底下＝二次旋轉，pitch 有值時相機被轉到地面（0.38m 高），玩家
##      背影／Boss 塞滿整個畫面，看起來就是「灰色虛空＋視角不對」。
##  - 水平平滑跟隨；射線碰撞（牆/地面）把相機拉近，避免穿牆。
##  - 震動（CameraShake 註冊表）：trauma 平方衰減，疊在 Camera3D 本地位置。

@export var player_path: NodePath
@export var distance := Constants.CAMERA_SPRING_DISTANCE

const PIVOT_HEIGHT := Constants.CAMERA_SPRING_HEIGHT
const FOLLOW_SPEED := 18.0
const SNAP_DISTANCE := 4.0     # 換區/傳送瞬移時直接對齊，不讓相機飛過地圖
const COLLISION_MASK := 1      # World 物理圖層
const COLLISION_SKIN := 0.25
const MIN_DISTANCE := 0.8

var _player: PlayerController = null
var _cam: Camera3D = null
var _cur_dist := 0.0
var _trauma := 0.0
var _trauma_rate := 0.0
var _shake_t := 0.0


func _ready() -> void:
	_player = get_node_or_null(player_path) as PlayerController
	_cam = $Camera3D
	_cur_dist = distance
	if _player != null:
		_player.cam_pivot = self
		global_position = _player.global_position + Vector3(0.0, PIVOT_HEIGHT, 0.0)
		# 角色模型正面＝本地 +Z。相機在身後：偏航＝身體 yaw + PI（往樞紐的
		# 本地 -Z 看），所以開場看到的是玩家背影、W 往畫面裡走。
		rotation.y = _player.rotation.y + PI
	rotation.x = Constants.CAMERA_PITCH_DEFAULT
	if _cam != null:
		_cam.position = Vector3(0.0, 0.0, _cur_dist)
		_cam.rotation = Vector3.ZERO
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
	var target := _player.global_position + Vector3(0.0, PIVOT_HEIGHT, 0.0)
	if global_position.distance_to(target) > SNAP_DISTANCE:
		global_position = target
	else:
		global_position = global_position.lerp(
			target, 1.0 - exp(-FOLLOW_SPEED * delta))

	# 期望距離 → 射線碰撞（牆壁／地面／大型怪）
	var want := distance
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space != null:
		var from := global_position
		var to := global_position + global_transform.basis.z * distance
		var q := PhysicsRayQueryParameters3D.create(from, to, COLLISION_MASK)
		if _player is CollisionObject3D:
			q.exclude = [(_player as CollisionObject3D).get_rid()]
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			want = maxf(MIN_DISTANCE,
				from.distance_to(hit.position) - COLLISION_SKIN)
	# 被擋住要快收、離開牆恢復要慢一點（避免在牆角抽動）
	var rate := 26.0 if want < _cur_dist else 7.0
	_cur_dist = lerpf(_cur_dist, want, 1.0 - exp(-rate * delta))
	_cam.position = Vector3(0.0, 0.0, _cur_dist)
	_cam.rotation = Vector3.ZERO
	_apply_shake(delta)


## 震動疊在最內層 Camera3D（本地座標；樞紐的偏航/俯仰不受影響）。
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

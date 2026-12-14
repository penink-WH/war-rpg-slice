class_name CameraShake
## 全域相機震動（怒吼/爆炸等共用）：向 CameraRig 註冊 trauma，
## 由 rig 每幀疊加衰減抖動。trauma 0..1，平方衰減（shake = trauma²）。
## 靜態註冊表：場景換場時 rig 自行進出，不殘留死引用。

static var _rigs: Array[Node3D] = []


static func register(rig: Node3D) -> void:
	if is_instance_valid(rig) and not _rigs.has(rig):
		_rigs.append(rig)


static func unregister(rig: Node3D) -> void:
	_rigs.erase(rig)


## intensity 0..1（0.25＝微震；1＝劇烈）；dur 秒
static func add_shake(intensity: float, dur := 0.3) -> void:
	for rig in _rigs:
		if is_instance_valid(rig):
			rig.call("add_trauma", intensity, dur)

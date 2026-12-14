class_name AudioBuses
## 音訊匯流排確保：Master（已有）＋Sfx＋Bgm。
## project.godot 的 [audio] buses 指向 res:// 資源在匯出後常失效，
## 一律執行期建立；ConfigStore.apply_audio() 對三條 bus 套用量。
## 注意：Godot 4.8 的 AudioServer.add_bus() 只有 (at_position) 參數且回傳 void
## （AudioBusLayout 參數是 C++ 內部重載，GDScript 不可見），新 bus 預設名
## "New Bus"、send 預設指向上一條。建立後一律用 set_bus_name/set_bus_send 修正，
## 並用 get_bus_index 驗證，避免靜默掛錯。

const MASTER := "Master"
const SFX := "Sfx"
const BGM := "Bgm"


static func ensure_buses() -> void:
	_ensure_one(SFX)
	_ensure_one(BGM)
	if AudioServer.get_bus_index(SFX) >= 0:
		Sfx.set_bus(SFX)


static func _ensure_one(name: String) -> void:
	if AudioServer.get_bus_index(name) >= 0:
		return
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, name)
	AudioServer.set_bus_send(idx, MASTER)
	if AudioServer.get_bus_index(name) < 0 or AudioServer.get_bus_send(idx) != MASTER:
		push_warning("AudioBuses: failed to create bus %s" % name)


static func bus_or_master(name: String) -> String:
	return name if AudioServer.get_bus_index(name) >= 0 else MASTER

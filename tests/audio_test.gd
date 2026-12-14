extends SceneTree
## 音訊 bus 確保測試（headless）：AudioBuses.ensure_buses() 建出 Sfx/Bgm 兩條
## 並掛在 Master 下；ConfigStore.apply_audio() 依 settings.cfg 套用音量不崩潰。
## 並驗證設定選單場景可載入、滑條節點存在。

const SETTINGS := "user://settings.cfg"


func _initialize() -> void:
	# 用已知音量建立基準設定檔
	var cfg := ConfigFile.new()
	cfg.set_value("general", "master_volume", 0.5)
	cfg.set_value("general", "sfx_volume", 0.0)
	cfg.set_value("general", "bgm_volume", 0.8)
	cfg.set_value("general", "mouse_sensitivity", 0.0025)
	cfg.save(SETTINGS)


func _process(_delta: float) -> bool:
	# --script 模式下 autoload／class_name 全域都不在命名空間，用 load 取腳本
	var cs := load("res://scripts/core/ConfigStore.gd")
	var ab := load("res://scripts/core/AudioBuses.gd")
	ab.ensure_buses()
	var idx_sfx := AudioServer.get_bus_index("Sfx")
	var idx_bgm := AudioServer.get_bus_index("Bgm")
	if idx_sfx < 0 or idx_bgm < 0:
		print("AUDIOTEST FAIL: buses missing sfx=", idx_sfx, " bgm=", idx_bgm)
		_finish(1)
		return true
	if AudioServer.get_bus_send(idx_sfx) != "Master" or AudioServer.get_bus_send(idx_bgm) != "Master":
		print("AUDIOTEST FAIL: send target wrong: ",
			AudioServer.get_bus_send(idx_sfx), " / ", AudioServer.get_bus_send(idx_bgm))
		_finish(1)
		return true
	cs.apply_audio()
	# master 0.5 → 約 -6.02 dB；sfx 0.0 → muted
	var db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master"))
	if absf(db - linear_to_db(0.5)) > 0.05:
		print("AUDIOTEST FAIL: master db=", db)
		_finish(1)
		return true
	if not AudioServer.is_bus_mute(AudioServer.get_bus_index("Sfx")):
		print("AUDIOTEST FAIL: sfx volume 0 should mute")
		_finish(1)
		return true
	# 設定選單場景可實例化且滑條齊全
	var ps: PackedScene = load("res://scenes/ui/SettingsMenu.tscn")
	if ps == null:
		print("AUDIOTEST FAIL: SettingsMenu.tscn load failed")
		_finish(1)
		return true
	var inst := ps.instantiate()
	root.add_child(inst)
	var names := ["Root/Panel/Rows/MasterSlider", "Root/Panel/Rows/SfxSlider",
		"Root/Panel/Rows/BgmSlider", "Root/Panel/Rows/SensSlider"]
	for n in names:
		if inst.get_node_or_null(n) == null:
			print("AUDIOTEST FAIL: missing slider ", n)
			_finish(1)
			return true
	# 拖動持久化：模擬 value_changed
	inst._on_volume_changed(0.25, "master_volume")
	if absf(float(cs.get_value("master_volume", 1.0)) - 0.25) > 0.001:
		print("AUDIOTEST FAIL: master_volume not persisted")
		_finish(1)
		return true
	inst._close()
	print("AUDIOTEST PASS")
	_finish(0)
	return true


func _finish(code: int) -> void:
	# 還原設定檔避免污染後續測試
	var d := DirAccess.open("user://")
	if d != null and d.file_exists("settings.cfg"):
		d.remove("settings.cfg")
	# 多等幾幀再退：queue_free 掉的設定選單與 bus 要完成本輪釋放，
	# 否則退出時觸發 ObjectDB leak 警告
	await process_frame
	await process_frame
	await process_frame
	quit(code)

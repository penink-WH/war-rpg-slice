class_name ConfigStore
## 使用者設定與紀錄：音量／滑鼠靈敏度／最佳紀錄，存 user://settings.cfg。
## 讀取時若設定檔缺 key，會把預設值寫回，之後使用者改動即持久化。

const SECTION := "general"

const DEFAULTS := {
	"master_volume": 1.0,
	"sfx_volume": 1.0,
	"bgm_volume": 0.8,
	"mouse_sensitivity": Constants.MOUSE_SENSITIVITY_DEFAULT,
}


static func get_value(key: String, default: Variant) -> Variant:
	var cfg := ConfigFile.new()
	if cfg.load(Constants.SETTINGS_PATH) != OK:
		if DEFAULTS.has(key):
			# 首輪：把全部預設寫進檔案，建立基準
			var init := ConfigFile.new()
			for k in DEFAULTS.keys():
				init.set_value(SECTION, k, DEFAULTS[k])
			init.save(Constants.SETTINGS_PATH)
		return default
	if not cfg.has_section_key(SECTION, key):
		return default
	return cfg.get_value(SECTION, key, default)


static func set_value(key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(Constants.SETTINGS_PATH) != OK:
		cfg = ConfigFile.new()
		for k in DEFAULTS.keys():
			cfg.set_value(SECTION, k, DEFAULTS[k])
	cfg.set_value(SECTION, key, value)
	cfg.save(Constants.SETTINGS_PATH)


## 開局套用：三條 bus 音量（線性→dB）。呼叫前需先 AudioBuses.ensure_buses()。
static func apply_audio() -> void:
	_set_bus("Master", get_value("master_volume", 1.0))
	_set_bus("Sfx", get_value("sfx_volume", 1.0))
	_set_bus("Bgm", get_value("bgm_volume", 0.8))


static func _set_bus(bus_name: String, linear: Variant) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var v := clampf(float(linear), 0.0, 1.0)
	AudioServer.set_bus_volume_db(idx, linear_to_db(v))
	AudioServer.set_bus_mute(idx, v <= 0.001)


## 立即套用單一音量項目（設定選單拖條時用，線性值 0..1）
static func apply_volume_now(key: String) -> void:
	match key:
		"master_volume":
			_set_bus("Master", get_value(key, 1.0))
		"sfx_volume":
			_set_bus("Sfx", get_value(key, 1.0))
		"bgm_volume":
			_set_bus("Bgm", get_value(key, 0.8))

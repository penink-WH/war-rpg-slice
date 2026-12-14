class_name ConfigStore
## 使用者設定與紀錄：音量／滑鼠靈敏度／最佳紀錄，存 user://settings.cfg。
## 讀取時若設定檔缺 key，會把預設值寫回，之後使用者改動即持久化。

const SECTION := "general"

const DEFAULTS := {
	"master_volume": 1.0,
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


## 開局套用：主音量（線性→主总线）、滑鼠靈敏度由 PlayerController 自讀。
static func apply_audio() -> void:
	var master := clampf(float(get_value("master_volume", 1.0)), 0.0, 1.0)
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0:
		AudioServer.set_bus_volume_db(bus, linear_to_db(master))
		AudioServer.set_bus_mute(bus, master <= 0.001)

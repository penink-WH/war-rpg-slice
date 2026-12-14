extends Node
## 主場景編排：開局生成世界內容（或套用讀檔進度）、綁定勝負結算
## 讀檔旗標掛在 autoload GameManager 的 meta 上（不用 SceneTree/root meta：
## --script 模式下兩者不是同一物件，跨模式行為不一致）

@onready var spawn_system: Node = $SpawnSystem
@onready var player: Node3D = $Player


const LOAD_FLAG := "load_pending"


func _ready() -> void:
	GameManager.start_game()
	# 讀檔旗標：選單「繼續遊戲」設定，只消費一次
	var load_pending := false
	if GameManager.has_meta(LOAD_FLAG):
		load_pending = bool(GameManager.get_meta(LOAD_FLAG))
		GameManager.remove_meta(LOAD_FLAG)
	# 等兩幀：第一幀讓 World._ready 完成拼場與出生點，第二幀讓 ModelHost 掛好模型
	await get_tree().process_frame
	await get_tree().process_frame
	var data: Variant = null
	if load_pending:
		data = SaveSystem.load_game()
		if data == null:
			load_pending = false
	if load_pending:
		var killed := int(data.get("monsters_killed", 0))
		var taken := int(data.get("relics_collected", 0))
		# 順序重要：set_skip_counts 要在 spawn_all 前；apply_loaded_progress
		# 要在 spawn_all 後（SpawnSystem 會把 total 歸零重新累加）
		spawn_system.set_skip_counts(killed, taken)
		player.restore_vitals(
			float(data.get("player_hp", 120.0)), float(data.get("player_mana", 80.0)))
	spawn_system.spawn_all()
	if load_pending:
		GameManager.apply_loaded_progress(
			int(data.get("monsters_total", 0)),
			int(data.get("monsters_killed", 0)),
			int(data.get("relics_collected", 0)))
	GameManager.game_won.connect(_on_won)
	GameManager.game_lost.connect(_on_lost)
	AudioBuses.ensure_buses()
	ConfigStore.apply_audio()
	_start_bgm()
	# 掉出世界外視為死亡（例如地圖破洞）
	get_tree().create_timer(0.5).timeout.connect(_check_fall)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## 背景音樂：進 Main 時播一次，跨場景切回由 autoload 管（此處簡化：Main 內循環）
const BGM_PATH := "res://assets/audio/bgm/battle_field.wav"

## BGM 循環點（sample）：實測本曲為 3 小節（3 秒）樂句循環——逐週期逐 sample
## 比對一致；循環點設在整檔末端會在小節中段硬切回开头產生咔聲。
## 依 sample 精算：44100Hz × 3s = 132300。
const BGM_LOOP_END_SAMPLES := 132300


## 取得 BGM 串流並把循環點蓋成精算值。import 檔（edit/loop_*）只對「匯出後」
## 的 .sample 生效，editor 執行期走源頭 WAV（loop 標記全 0）——執行期一律
## 自己設，兩種模式才一致。
static func load_bgm() -> AudioStreamWAV:
	if not ResourceLoader.exists(BGM_PATH):
		return null
	var st := load(BGM_PATH) as AudioStreamWAV
	if st == null:
		return null
	st.loop_mode = AudioStreamWAV.LOOP_FORWARD
	st.loop_begin = 0
	st.loop_end = clampi(BGM_LOOP_END_SAMPLES, 0, st.data.size() / 2)
	return st


func _start_bgm() -> void:
	if get_node_or_null("Bgm") != null:
		return
	var stream := load_bgm()
	if stream == null:
		return
	var p := AudioStreamPlayer.new()
	p.name = "Bgm"
	p.stream = stream
	p.volume_db = -14.0
	p.bus = "Master"
	add_child(p)
	p.play()


## 拆場／退出前的音訊收尾：把整棵樹上播放器的 stream 全部擰掉。
## headless 無真實播放裝置，stop() 不會觸發播放核心的釋放路徑（實測：
## 只要 WAV 有被 play() 過，stop／free 都清不掉，退出必報 ObjectDB 洩漏——
## Godot 4.8 headless 已知行為，僅影響測試輸出，不影響真機），擰掉 stream
## 可讓單測（無 play 殘留）保持乾淨輸出。Bgm 節點一併移除，
## 避免重建場景時 _start_bgm 因殘留節點 early-return。
func _shutdown_bgm() -> void:
	var bgm := get_node_or_null("Bgm")
	if bgm != null:
		if bgm is AudioStreamPlayer:
			(bgm as AudioStreamPlayer).stop()
			bgm.stream = null
		remove_child(bgm)
		bgm.free()


func _check_fall() -> void:
	if GameManager.state != GameManager.AppState.PLAYING:
		return
	if is_instance_valid(player) and player.global_position.y < -25.0:
		player.take_damage(9999.0, null)
		player.global_position = Vector3(0, 0.1, -6)


func _on_won() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_lost() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	# Esc 開/關暫停由 PauseMenu 自己處理；這裡只管結算後重開
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_R:
		if GameManager.state == GameManager.AppState.WON or GameManager.state == GameManager.AppState.LOST:
			get_tree().paused = false
			# 同 HUD 結算按鈕：換場前釋放玩家，迴避 4.8 remove_from_group
			# 群組改名 bug 讓屍體跨場景殘留（reload 會重建玩家）
			var pl := get_tree().get_first_node_in_group("player")
			if pl != null and is_instance_valid(pl):
				pl.free()
			get_tree().reload_current_scene()

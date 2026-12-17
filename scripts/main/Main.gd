extends Node
## 主場景編排：開局生成世界內容（或套用讀檔進度）、綁定勝負結算
## 讀檔旗標掛在 autoload GameManager 的 meta 上（不用 SceneTree/root meta：
## --script 模式下兩者不是同一物件，跨模式行為不一致）

@onready var spawn_system: Node = $SpawnSystem
@onready var player: Node3D = $Player


const LOAD_FLAG := "load_pending"


func _enter_tree() -> void:
	# ★ 讀檔生成閘門必須在進樹段點火：--script 模式手動 add_child 的場景，
	# 引擎只對「非根節點」觸發 _ready（實測踩坑 iter-16：子節點 SpawnSystem
	# 的 _ready 正常執行、場景根 Main 的 _ready 完全不被呼叫），但
	# _enter_tree 對根節點照觸發，且一定早於子節點 _ready 排的生成 Timer
	if GameManager.has_meta(LOAD_FLAG) and bool(GameManager.get_meta(LOAD_FLAG)):
		var ss_early := get_node_or_null("SpawnSystem")
		if ss_early != null:
			ss_early.call("arm_spawn_when_skipped")
			# ★ 存檔已收聖物要在「進樹段」就注入：回填收斂（_process 狀態機）
			# 可能早於 Main._ready 協程恢復的 set_pending_load_relics——晚到的
			# 話灌帳扣抵拿到 0（iter-35 踩坑邊界局 left=9）。--script 模式
			# 子節點 _ready 先於本根節點 _ready，同幀清零競態也在此避開
			var sv: Variant = SaveSystem.load_game()
			if sv != null:
				ss_early.call("set_pending_load_relics",
					int(float(sv.get("relics_collected", 0))))
				ss_early.call("set_pending_load_total",
					int(float(sv.get("monsters_total", 0))))


func _ready() -> void:
	# 讀檔旗標：選單「繼續遊戲」設定，只消費一次。
	# ★ 邊界存檔（怪全滅＋聖物全收）跳過 start_game：state 留在選單切好的
	# BOOT，_check_victory 的 PLAYING 閘門就不會打開，殭屍局不會在 spawn
	# 途中被判 WON；計數清零也不會把邊界態的讀檔判據沖掉
	var load_pending := false
	if GameManager.has_meta(LOAD_FLAG):
		load_pending = bool(GameManager.get_meta(LOAD_FLAG))
		GameManager.remove_meta(LOAD_FLAG)
	var data: Variant = null
	if load_pending:
		data = SaveSystem.load_game()
		if data == null:
			load_pending = false
		else:
			# iter-41：等級账本回填要「先於任務回填」。★ 殭屍線實測踩坑：
			# QuestSystem.restore_all 會補發 quest_completed，掛在該訊號上的
			# ProgressSystem 隨手 add_xp 又 emit level_changed——此刻新玩家
			# _enter_hook 已把 apply_level_bonuses 接上（add_child 同步段早於
			# 本協程），套用的是「還沒回填」的 level=1，把剛記的乾淨等級基準
			# 整個沖掉。先灌 progress 再放任務事件，殭屍觸發就是冪等值
			SaveSystem.apply_progress_state(data)
			# iter-37：任務階段＋NPC 解鎖回填，必須在任何區重建（佈點）
			# 之前——WorldDirector._place_npcs 要查 NpcRegistry
			SaveSystem.apply_quest_state(data)
	# iter-35 多區化：非 arena 的讀檔位置→該區門口（回最近入口）。
	# 必須在 _ready 同步段、任何 await 之前切換：SpawnSystem 的生成排程
	# 在兩幀後開火，屆時 _track_world 已指向新區，skip 閘／回填路徑照常。
	# 邊界局（已通關）留 arena 決戰區讀檔，不跳區。
	var region_v := String(data.get("region", "arena")) if data != null else "arena"
	if load_pending and region_v != "arena" and region_v != "":
		var dir_early := get_node_or_null("WorldDirector")
		if dir_early != null and dir_early.has_method("switch_to_start"):
			dir_early.call("switch_to_start", StringName(region_v))
	# 邊界存檔＝存檔瞬間怪全滅＋聖物已收滿：讀檔重建後場上 0 怪 0 聖物，
	# 正常生成路徑不會再觸發任何勝利檢查（殭屍局），要走專屬回填路徑。
	# 非讀檔局 data 是 null，全部取值走預設 0 → boundary=false。
	# ★ 取值一律 int(float(...))：JSON.parse 把存檔所有數字解析成 float，
	# 對 Variant-float 直接呼叫 int() 在 Godot 4.8 headless 會中斷執行
	var total_v := int(float(data.get("monsters_total", 0))) if data != null else 0
	var killed_v := int(float(data.get("monsters_killed", 0))) if data != null else 0
	var relics_v := int(float(data.get("relics_collected", 0))) if data != null else 0
	var boundary := load_pending and total_v > 0 \
		and killed_v >= total_v and relics_v >= GameManager.RELICS_REQUIRED
	if not boundary:
		GameManager.start_game()
	elif load_pending:
		# 邊界局跳過 start_game（見上），但 start_game 裡「與怪物生成無關」
		# 的复位必須照做。踩過的坑（iter-16）：relics_collected 不清零，
		# 上一局（正常打完→回選單→存檔）殘留的 3 会让 SpawnSystem 讀檔
		# 回填路徑的同步清點 3+3=6 ≥ RELICS_REQUIRED，讀檔第一幀就被誤判
		# WON（正常讀檔局直接跳結算畫面）
		GameManager.state = GameManager.AppState.PLAYING
		GameManager.relics_collected = 0
		GameManager._defeat_timer = 0.0
	# 等兩幀：第一幀讓 World._ready 完成拼場與出生點，第二幀讓 ModelHost 掛好模型
	await get_tree().process_frame
	await get_tree().process_frame
	# await 之後控制權可能回到呼叫端（測試手動 add_child 的場景尤其明顯），
	# 玩家可能在等待期間被釋放，節點引用一律重取
	spawn_system = get_node_or_null("SpawnSystem")
	player = get_node_or_null("Player")
	if spawn_system == null or player == null:
		return
	# iter-35：把敵人／聖物場景交給 WorldDirector（程序化區佈防用）。
	# 晚於首次 _enter 也無妨：arena 是 built 區不吃注入，其他區進區時才讀
	var dir := get_node_or_null("WorldDirector")
	if dir != null and dir.has_method("set_enemy_scenes"):
		dir.call("set_enemy_scenes", {
			"warrior": spawn_system.get("warrior_scene"),
			"mage": spawn_system.get("mage_scene"),
		}, spawn_system.get("relic_scene") as PackedScene)
	if load_pending:
		# 讀檔局：生成由 _ready 同步段的 arm_spawn_when_skipped 閘住，
		# 等本協程恢復、set_skip_counts 之後才由 SpawnSystem._process 執行
		spawn_system.set_skip_counts(killed_v, relics_v)
		player.restore_vitals(
			float(data.get("player_hp", 120.0)), float(data.get("player_mana", 80.0)))
		# iter-41 讀檔 Hp 回填：restore_vitals 的鉗制上限來自玩家 _enter_hook
		# 當下的 stats.max_hp——讀檔局此刻可能還是無等級基準（升級補的
		# 上限要等下一幀 gear 重連 apply_to 才補回），會把存檔 Hp 無聲削掉。
		# 下一幀重播一次：此刻上限已由装备/等級兩條線定案。
		var ph := float(data.get("player_hp", 120.0))
		var pm := float(data.get("player_mana", 80.0))
		await get_tree().process_frame
		if is_instance_valid(player):
			player.restore_vitals(ph, pm)
		# 等 SpawnSystem 回填完成旗標（生成＋計數安定）後再接線收尾
		_finish_ready(boundary, total_v, killed_v, relics_v, load_pending)
		return
	_after_spawn(boundary, total_v, killed_v, relics_v)


## 讀檔局尾段：等 SpawnSystem 回填旗標點火（register 鏈穩定＋計數回填
## 完成）後再套用存檔計數與勝負檢查。不等旗標會搶在回填之前執行、
## 拿到半截 total（實測踩坑 total=5）
func _finish_ready(boundary: bool, total_v: int, killed_v: int, relics_v: int, load_pending := false) -> void:
	var guard := 0
	var ss := spawn_system
	while not bool(ss.get("_load_settled")) and guard < 600:
		await get_tree().process_frame
		guard += 1
		if not is_inside_tree():
			return
	if not is_instance_valid(spawn_system) or not bool(spawn_system.get("_load_settled")):
		# 等待期間場景被拆（換場）或旗標逾時未點火：後續作廢
		return
	if GameManager.state == GameManager.AppState.WON or GameManager.state == GameManager.AppState.LOST:
		# 防呆：等待期間局已結算（殭屍殘局自然打完/玩家陣亡），計數與
		# 接線都由結算鏈負責，這裡再套存檔值會把 WON 覆蓋回 PLAYING
		return
	if not boundary:
		# 普通讀檔局：total/alive 已由本局生成路徑回填（arena 局＝spawn_all
		# 回填；非 arena 吞局＝_process 吞局段）；relics 用存檔權威值補上並
		# 發 HUD 訊號。
		# ★ 不能再呼叫 apply_loaded_progress：它按 killed 重算 alive，
		# 會把 spawn_all 已扣過的 killed 再扣一次（實測 alive 雙扣）
		# ★ 邊界局不進這裡（邊界分支在上面），計數由 _after_spawn 的
		# apply_loaded_progress 從存檔重建
		GameManager.relics_collected = relics_v
		# ★ 存檔 total 為權威（iter-35 多區）：吞局段以「本區額＋存檔殲滅＋
		# 區外未探明額」重建 total，無法涵蓋「存檔瞬間已探明但未殲滅」的
		# 其他區帳（例如玩家曾進場又離開的區）——實測 total=11＜存檔 13。
		# 探明額只增不減：取大合併。arena spawn_all 回填局（吞局記號未設）
		# 行為完全不變
		if bool(spawn_system.get("_self_region_offset")):
			GameManager.monsters_total = maxi(GameManager.monsters_total, total_v)
		GameManager.monster_count_changed.emit(
			GameManager.monsters_alive, GameManager.monsters_total)
		GameManager.monsters_slain_changed.emit(
			GameManager._slain_total(), GameManager.monsters_total)
	_after_spawn(boundary, total_v, killed_v, relics_v)


## spawn 計數就緒後的收尾（正常局同步路徑與讀檔局旗標路徑共用）
func _after_spawn(boundary: bool, total_v: int, killed_v: int, relics_v: int) -> void:
	if boundary:
		# 邊界存檔（存檔瞬間怪全滅＋聖物已收滿）：重建後場上 0 顆聖物、
		# 0 隻怪。計數全部從存檔回填（start_game 被跳過、SpawnSystem
		# 跳過生成不計數），再切 PLAYING 打開 _check_victory 閘門補跑
		# 檢查——條件直接成立，同步判 WON＋設 4 秒倒數，路徑與正常收
		# 聖物一致。順序重要：計數要在切 PLAYING 前灌好，否則閘門一開
		# 條件不成立就永遠不會再有人檢查（殭屍局）
		# ★ 聖物帳要先清（iter-35 踩坑 left=9 吞勝利）：邊界語意＝全圖聖物
		# 已收光，區外靜態額全部認帳為「已進場」。必須在 check_victory_now
		# 之前——relics_left 判據含 _offregion_relics_left()
		GameManager.set("_offregion_relics_spawned",
			int(GameManager.relics_offregion))
		GameManager.apply_loaded_progress(total_v, killed_v, relics_v)
		GameManager.state = GameManager.AppState.PLAYING
		GameManager.check_victory_now()
		# 邊界防呆：這種局的勝利是真的（存檔瞬間玩家確實打完了），結算
		# 面板該顯示；但 4 秒倒數把剛讀好的局踢回選單才是 bug——保留
		# WON 態、掐掉倒數，玩家自己點按鈕收尾
		if GameManager.state == GameManager.AppState.WON:
			GameManager.cancel_countdown()
	_wire_and_finish(boundary)


## HUD 接線＋BGM＋倒數哨兵（正常局同步路徑與讀檔局旗標路徑共用尾段）
func _wire_and_finish(boundary: bool) -> void:
	# HUD 的 game_won→結算面板、Main 的解鎖滑鼠在下面才 connect；邊界局
	# （_after_spawn）同步判 WON 時 emit 沒人收聽，connect 之後補發一次
	# 驅動 UI，讓邊界讀檔局的結算面板與正常勝利完全一致。
	# ★ 只在邊界局補發（不查 state==WON）：正常局的 WON 在遊戲中自然發生
	# 時 connect 已全部掛好、emit 自己會驅動 UI。實測踩坑：補發條件查
	# state 的話，玩家在 _ready 的 await 兩幀內自然打完的殭屍局會補發—
	# —那时 _on_won 尚未 connect，補發完才 connect，等於 game_won 對 Main
	# 發了兩次，第二次 _on_won→on_defeat_timeout 把剛判贏的局踢回選單
	# （結算面板被吞）。補發的語意本來就只屬於邊界局
	GameManager.game_won.connect(_on_won)
	GameManager.game_lost.connect(_on_lost)
	AudioBuses.ensure_buses()
	ConfigStore.apply_audio()
	_start_bgm()
	# 掉出世界外視為死亡（例如地圖破洞）。
	# ★ 防呆（iter-17 實測）：本函式經 _finish_ready 的協程鏈到達時，換場
	# （--roar-shot 切場景）可能已把本節點移出樹，get_tree() 回 null →
	# create_timer on null 的 SCRIPT ERROR。不在樹上就沒有落坑檢測的意義，直接跳過
	if is_inside_tree():
		get_tree().create_timer(0.5).timeout.connect(_check_fall)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if boundary and GameManager.state == GameManager.AppState.WON:
		# 補發驅動結算面板（connect 剛掛好）
		GameManager.game_won.emit()
		# ★★★ 倒數哨兵 -1（GameManager._process 對 timer<0 的語意：WON 態
		# 直接 return，永不再發 defeat_timeout）。邊界局的勝利是真的，結算
		# 面板該顯示；但 4 秒倒數把剛讀好的局踢回選單才是 bug。實測踩坑：
		# 設 0 的話，同幀後續的 emit／協程恢復鏈讓 _process 看到「WON 且
		# timer<=0」立刻補發 defeat_timeout。-1 是唯一活過同幀競態的值
		GameManager.set("_defeat_timer", -1.0)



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


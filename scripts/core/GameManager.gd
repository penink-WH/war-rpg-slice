extends Node
## 全局遊戲狀態中樞（訊號向上、呼叫向下）
## process_mode=ALWAYS：LOST 結算會暫停場景樹，遊戲層倒數（回主選單）
## 必須在暫停中繼續走

signal player_hp_changed(hp: float, max_hp: float)
signal player_mana_changed(mana: float, max_mana: float)
signal player_died
signal monster_count_changed(alive: int, total: int)
## 單隻怪確認死亡（本世代章＋去重之後、與帳務同一時點發射）。
## iter-37 任務系統進度計數用；殭屍帳（換場 free 的舊局死亡）不會到这里。
## kind："warrior"/"mage"/"boss"/""（未知）。區外怪死亡走
## take_offregion_kill，同樣經本訊號（無怪體的測試帳 kind=""）。
signal monster_died(m: Node, kind: String)
signal item_collected(item_name: String, count: int)
signal quest_completed(quest_id: StringName)
## 玩家殲滅數變化（alive, slain, total）。殲滅的權威定義＝走
## on_monster_died 的死亡帳：free（換場／切區清場）不是死亡，補帳／
## 回填用本訊號同步。iter-37 任務計數不用本訊號（新區灌帳會讓
## 差值灌水），任務只聽 monster_died 增量事件。
signal monsters_slain_changed(slain: int, total: int)
signal game_won
signal game_lost
## 戰敗結算倒數結束（遊戲層計時，綁 autoload 進主場景樹，暫停後照走）
signal defeat_timeout

enum AppState { BOOT, MENU, PLAYING, PAUSED, WON, LOST }

var state: int = AppState.BOOT
var monsters_alive := 0
var monsters_total := 0
## iter-35 殭屍帳防呆：每局 start_game 推進的世代號。怪生成時蓋章
## （meta reg_epoch），register／on_monster_died 只認本世代——換場空檔
## 送達的舊局 call_deferred 回呼直接忽略（實測 save_test 讀檔局 total 灌水）
var _register_epoch := 0


## 給新生成的怪蓋世代章（所有 register_monster 呼叫端在 register 前調用）。
## 章值＝當前沿用（不另推世代）；只有 start_game 推世代。
func stamp_monster(m: Node) -> void:
	if m != null:
		m.set_meta("reg_epoch", _register_epoch)
		m.set_meta("slain_counted", false)


## 呼叫端自律蓋章（iter-35）：未蓋章的物件（測試手動灌帳、外部生成器）
## 一律認作「本世代」——章的預設值 -1 會被 epoch 閘誤擋（殭屍防呆誤傷
## 正常帳）。所有自調 register/died 的路徑先經本閘。
func ensure_monster_stamped(m: Node) -> void:
	if m != null and not m.has_meta("reg_epoch"):
		stamp_monster(m)


## 世代號推進口（邊界讀檔局跳過 start_game 時由 Main 調用）
func bump_register_epoch() -> void:
	_register_epoch += 1


var relics_collected := 0
var _defeat_timer := 0.0
const RELICS_REQUIRED := 12  # 4 區 × 每區 3 顆（arena 3＋其他區 .tres relic_count 共 9）
## iter-35 多區化：其他區域（非 arena）的聖物總數（開局由 SpawnSystem
## 從 regions/*.tres 彙算灌入）。區外聖物是「靜態帳面額」：玩家未進區時
## 不在場、無法收；收帳全圖＝relics_collected（本局實際收過，含區外進區
## 後收的）＋尚未取得（群組清點 ＋ 區外未探明額）。
var relics_offregion := 0


## SpawnSystem 開局灌入區外靜態數額（見 SpawnSystem._grant_offregion_progress）。
## 區外怪只進 total 不进 alive（alive 的語意是「場上壓力」，未進區的怪
## 不構成壓力）。勝利判定因此用「total−alive ≥ 全圖總數」等價式：
## 區外怪尚未殲滅時 total−alive 恆低於總數，殲滅後（on_monster_died
## 把 alive 扣到負）恰好追齊——區外怪的死亡扣帳不需要進場 register。
## 讀檔回填（_backfill_totals）只加 killed 數、不動 total，兩帳不互沖。
func grant_offregion_totals(extra_monsters: int, extra_relics: int) -> void:
	monsters_total += maxi(0, extra_monsters)
	# ★ 同步扣 alive（iter-35 踩坑）：backfill 路徑先算 alive＝total−killed
	# 再灌區外額，不扣的話多區讀檔局 alive 灌水（實測 13 expect 5）。
	# 普通局呼叫時 alive 只含 arena 場上怪，扣 maxi(0,...) 後為 0？——不會：
	# 呼叫點在 spawn_all 尾端，此時 register 全部到齊、alive>0，
	# 只扣「新灌進 total 的區外額」對 alive 的影響＝0。為明確起見
	# alive 不動的語意由「區外額不進 alive」保證：total 加 N、alive 不變。
	relics_offregion = maxi(0, extra_relics)
	# ★ 冪等：重灌（換場/讀檔新局的 grant）要同步重置區外細分帳——
	# 靜態額是「全新一局的未探明額」，上一局的進場計數/殲滅計數不清零
	# 會新舊疊帳（實測踩坑：讀檔局 alive=16＝殭屍怪扣穿負數再被灌帳抬回）
	_offregion_relics_spawned = 0
	_offregion_kills = 0
	monster_count_changed.emit(monsters_alive, monsters_total)


func _ready() -> void:
	# LOST 結算會暫停場景樹（AI 停止追殺屍體）；遊戲層倒數必須照走
	process_mode = Node.PROCESS_MODE_ALWAYS


func start_game() -> void:
	state = AppState.PLAYING
	# iter-35 換場清帳：清帳與 register 之間隔著「異步拼場等待」（WorldDirector
	# 進區、地形拼完才生成），舊局殭屍怪（換場 free 觸發的 call_deferred 死亡
	# 回呼、跨場景存活）會落在這個空檔，把 total 從新局起點灌水（實測
	# save_test 讀檔局 register 從 11 起跳＝舊局 7 隻殭屍帳）。
	# 防呆：殭屍帳一律由 _register_epoch 擋——每次 start_game 推進代號，
	# register 只認本代號的怪（怪身上蓋章），舊局殘怪上報直接忽略。
	_register_epoch += 1
	monsters_alive = 0
	monsters_total = 0
	monsters_alive_died = 0
	_offregion_kills = 0
	_offregion_relics_spawned = 0
	relics_collected = 0
	relics_offregion = 0
	_defeat_timer = 0.0


## 掐掉結算倒數但保留 state（換場路徑自己會切 state；這裡是給
## 讀檔邊界防呆用：apply_loaded_progress 可能同步判出 WON 設了倒數，
## 玩家剛讀檔就被結算面板蓋臉）。state 留在 WON 沒有副作用：
## _process 只在 _defeat_timer≥0 才倒數，_check_victory 也只在 PLAYING 跑
func cancel_countdown() -> void:
	_defeat_timer = 0.0


## 清除上一局殘留的怪物與遺物（重開場景前呼叫）。
## 只清怪物群組：絕不能用 call_group 或把 "queue_free" 當字串方法名傳給
## CharacterBody3D——Godot 4 的字串 method 呼叫會解析到 Object.free()（同步釋放），
## 直接刪掉整個角色子樹（實測會連 Player 一起消失）。
func clear_world_entities() -> void:
	for m in get_tree().get_nodes_in_group("hostile_monster"):
		if is_instance_valid(m):
			m.queue_free()
	for r in get_tree().get_nodes_in_group("relic"):
		if is_instance_valid(r):
			r.queue_free()
	# iter-35 多區化：區外聖物是「帳面額」（尚未生成進場），清場時不會經
	# _collect 扣帳——計數器要跟著歸零，否则 _offregion_relics_left 永久殘留
	_offregion_relics_spawned = 0


## 讀檔對帳：灌入累計擊殺/聖物數。relics_collected 必須回填——HUD 任務列
## 直接讀這個計數，不回填的話讀檔後任務列永遠顯示 0/3。
## 聖物的「場上清點」由 relic 群組負責（勝利判定），與此計數互不重複。
## ★ 呼叫時機（iter-16 踩坑收斂）：必須在 SpawnSystem.spawn_all() 回填
## 完成「之後」。spawn_all 的語意是「本局 register 從零累加＋存檔 killed
## ＝ 總數」；本函式用存檔 total 直接覆蓋為權威值，順序反了會被回填沖掉
## iter-35 多區化開新局：start_game 之後把計數改成存檔值。
## 名實分離：start_game 負責「清場＋歸零＋切 PLAYING」（所有 reset 副作用
## 的單一來源），本函式只灌數字、不做勝負檢查——灌完時 relic 群組裡是
## 新一局的 3 顆聖物、alive 是本局進場數，check_victory_now 此刻跑會拿到
## 半截狀態。灌帳與勝負判定由 Main 在 spawn 回填完成後分段執行
## （先 apply_loaded_progress、再 PLAYING、最後 check_victory_now）。
func apply_loaded_progress(total: int, killed: int, relics: int) -> void:
	monsters_total = maxi(0, total)
	# iter-35：邊界局的 total 是灌了區外額的全圖帳，存檔 killed 也是全圖
	# slain。alive 的語意是「場上可殺的壓力」：邊界局場上 0 怪（殲滅後
	# 的聖域，存檔瞬間 alive 本來就是 0）。★ 不是 killed 的函式（iter-35
	# 踩坑 alive=3：把 killed 反灌成 alive 是無中生有——區外額從未進 alive，
	# arena 額在邊界局全部已死，場上重建為 0 怪）
	monsters_alive = 0
	relics_collected = maxi(0, relics)
	# 殲滅細分帳同步回填（勝利判據 slain vs total 與存檔瞬間同態）
	var off_share: int = mini(_loaded_offregion_share(total), maxi(0, killed))
	load_kill_split(maxi(0, killed - off_share), off_share)
	monster_count_changed.emit(monsters_alive, monsters_total)
	monsters_slain_changed.emit(_slain_total(), monsters_total)


## 從存檔 total 反推區外帳面額：存檔 total＝arena 基礎＋區外額。
## 呼叫端（Main 邊界局）傳進來的 total 就是存檔值；區外額由 .tres 現算
## （SpawnSystem.offregion_expect，與灌帳同源）。SpawnSystem 不在（純測試
## 局）時回 0＝舊契約 total−killed。
func _loaded_offregion_share(_total: int) -> int:
	# Main 是場景根、SpawnSystem 是其直接子節點（tscn 結構）；--script
	# 測試局手動 add_child 同構。找不到回 0＝舊契約 total−killed
	var main := get_tree().current_scene
	if main != null:
		var ss := main.get_node_or_null("SpawnSystem")
		if ss != null and ss.has_method("offregion_expect"):
			return int(ss.call("offregion_expect"))
	return 0


func register_monster(m: Node) -> void:
	# 殭屍帳防呆（iter-35）：怪在生成時蓋上「世代章」；只有本世代的怪記帳。
	# 換場空檔（清帳→拼場完成）到達的舊局死亡/註冊回呼一律忽略。
	# 未蓋章＝呼叫端自律補章，認作本世代（見 ensure_monster_stamped）。
	ensure_monster_stamped(m)
	if m != null:
		var ep: Variant = m.get_meta("reg_epoch", -1)
		if int(ep) != _register_epoch:
			return
	monsters_total += 1
	monsters_alive += 1
	monster_count_changed.emit(monsters_alive, monsters_total)


func on_monster_died(m: Node) -> void:
	# 殭屍帳防呆（iter-35）：只認本世代章的怪（與 register_monster 同判據）。
	# ★ 未蓋章＝預設本世代（呼叫端自律 ensure：殭屍怪的判斷靠「章值不符」，
	# 新進場的怪必須有章才分得出新舊）
	ensure_monster_stamped(m)
	if m != null:
		var ep: Variant = m.get_meta("reg_epoch", -1)
		if int(ep) != _register_epoch:
			return
		if bool(m.get_meta("slain_counted", false)):
			return
		m.set_meta("slain_counted", true)
		# 怪種標記（iter-37 任務用）：帳務去重的同一時點打種別 meta，
		# 任務按種獵殺靠它匹配（scene_file 在 free 後不可靠，meta 隨帳走）
		var kind := _monster_kind(m)
		m.set_meta("monster_kind", kind)
		monster_died.emit(m, kind)
	# ★ 去重（iter-35）：舊契約「alive 只減不負」由呼叫端自律；多區化後
	# 殭屍重複上報會把 alive 扣負、slain 灌水。殭屍怪的 Die 狀態有自我
	# 標記，重複上報機率低，但雙扣 bug 一旦觸發就是整局報廢——防呆加帳
	# 本（只減有帳的：alive>0 才減，slain 恆累加）。
	if monsters_alive > 0:
		monsters_alive -= 1
	monsters_alive_died += 1
	monster_count_changed.emit(monsters_alive, monsters_total)
	monsters_slain_changed.emit(_slain_total(), monsters_total)
	_check_victory()


## iter-35 多區化殲滅計數：只累計「有帳的死亡」。
## 場外 free（換場／切區清場、結算倒數拆場）不經過本函式——佇列容器
## 注釋同款契約：free 不是死亡。die 通知一律經 on_monster_died。
var monsters_alive_died := 0


## 區外怪（RegionBuilder 佈防、未 register）的死亡接線：
## 它們不在 total 的本局進場帳裡——total 由 grant_offregion_totals
## 一次性含區外額，死亡時只加 slain、不動 alive（區外怪從頭就沒進 alive）。
var _offregion_kills := 0


## 讀檔回填殲滅細分帳（iter-35）：存檔 killed 是 slain 總額，拆回
## arena（場上死亡）與區外兩本帳。呼叫端自行拆分（區外額 cap 在 killed 內）。
func load_kill_split(arena_killed: int, offregion_killed: int) -> void:
	monsters_alive_died = maxi(0, arena_killed)
	_offregion_kills = maxi(0, offregion_killed)


func take_offregion_kill(m: Node = null) -> void:
	# ★ 世代章閘（iter-35 踩坑 save_test 讀檔局 alive=16）：切區/換場 free
	# 觸發的舊局佈防怪死亡（MonsterDieState 依 meta ambush_region 走本函式，
	# 原本不驗章）會跨場景送達，把新局 alive 扣穿。傳入怪體時驗章＋去重
	# （RegionBuilder 生成時已蓋章）；不傳＝測試/帳務路徑直接認帳。
	if m != null:
		ensure_monster_stamped(m)
		var ep: Variant = m.get_meta("reg_epoch", -1)
		if int(ep) != _register_epoch:
			return
		if bool(m.get_meta("slain_counted", false)):
			return
		m.set_meta("slain_counted", true)
		# kind 只算一次（iter-37）：slain_counted 去重保证每隻怪只進到
		# 這裡一次，kind 必須在此算一次並同時用於 meta 與訊號
		var kind := _monster_kind(m)
		m.set_meta("monster_kind", kind)
		monster_died.emit(m, kind)
	_offregion_kills += 1
	_check_victory()


## 區外聖物「進場」接線：區外額是尚未進場的帳面額，RegionBuilder 佈防生成
## 時逐顆呼叫本函式移入場上（_offregion_relics_left 減、群組清點加）。
## 之後被收走時群組清點自然減，兩本帳不互扣、不漏帳。
## ★ 去重：同一顆只認一次（生成時掛 meta，見 RegionBuilder._spawn_ambush）
var _offregion_relics_spawned := 0


func note_offregion_relic_spawned(relic: Node) -> void:
	if relic != null and bool(relic.get_meta("offregion_counted", false)):
		return
	if relic != null:
		relic.set_meta("offregion_counted", true)
	_offregion_relics_spawned += 1


func _offregion_relics_left() -> int:
	return maxi(0, relics_offregion - _offregion_relics_spawned)


func _slain_total() -> int:
	return monsters_alive_died + _offregion_kills


## 怪種 id（iter-37 任務匹配用）："boss" / "warrior" / "mage" / ""。
## 判據：is_boss → BOSS；場景檔名 SkeletonWarrior/SkeletonMage → 對應種。
func _monster_kind(m: Node) -> String:
	if m == null:
		return ""
	if bool(m.get("is_boss")):
		return "boss"
	# Null Variant 在 --script 模式沒有 String 建構式（實測：get 缺欄位回
	# null → String(null) 直接噴錯），改 str()（null → "<null>"，下方 _
	# 分支照樣回 ""）
	var sf := str(m.get("scene_file"))
	match sf.get_file().get_basename():
		"SkeletonWarrior":
			return "warrior"
		"SkeletonMage":
			return "mage"
		_:
			return ""


func on_relic_collected(_item_name: String) -> void:
	# 保留 item_collected 訊號給 HUD/任務；聖物勝利門檻以 relics 群組清點為準
	relics_collected += 1
	item_collected.emit(_item_name, relics_collected)
	_check_victory()


func _check_victory() -> void:
	if state != AppState.PLAYING:
		return
	# iter-35 多區化殲滅判定：全圖已死＝場上死亡計數（monsters_alive_died，
	# 只由 on_monster_died 累計）＋區外怪死亡（_offregion_kills，由
	# RegionBuilder 佈防怪的死亡接線累計）。
	# ★ 不再用 monsters_alive<=0：多區 total 含區外額，場上打完 alive 仍 >0，
	#   舊判據在多區局永不成立。殭屍怪重複上報由 on_monster_died 去重。
	var slain := _slain_total()
	# 聖物：場上群組清點 ＋ 區外尚未生成進場的靜態額。
	# 區外聖物被收＝已進場且離開群組，靜態額同時要扣掉（_take_offregion_relic）
	var relics_left := get_tree().get_nodes_in_group("relic").size() \
		+ _offregion_relics_left()
	if slain >= monsters_total and monsters_total > 0 and relics_left <= 0:
		# 經 GameManager 統一入口：設結算倒數後才發 game_won
		on_player_won()


func on_player_died() -> void:
	if state == AppState.PLAYING:
		state = AppState.LOST
		_defeat_timer = Constants.DEFEAT_MENU_DELAY
		_defeat_last_usec = Time.get_ticks_usec()
		player_died.emit()
		game_lost.emit()


## 勝利也走同款倒數：結算不用滑鼠也能自動回主選單（勝敗對稱）。
## 訊號沿用 defeat_timeout（語意＝「結算倒數結束回選單」），
## HUD._on_defeat_timeout 統一處理換場。
func on_player_won() -> void:
	if state == AppState.PLAYING:
		state = AppState.WON
		_defeat_timer = Constants.DEFEAT_MENU_DELAY
		_defeat_last_usec = Time.get_ticks_usec()
		game_won.emit()


## 給讀檔路徑補跑勝利檢查（private 的 _check_victory 只在 PLAYING 跑，
## 详见 Main.gd 讀檔段：邊界存檔重建後條件成立但没人觸發檢查）
func check_victory_now() -> void:
	_check_victory()


## 結算倒數回主選單（掛 autoload 的 _process：process_mode=ALWAYS，
## 結算暫停場景樹時倒數照走；計時器綁場景節點會在換場時靜默消失）
## 用真實秒（ticks_usec）而不是 delta：結算瞬間常撞上致命一擊的頓幀
## （Engine.time_scale 壓到 0.2），delta 計時會把 4 秒倒數拖成 20 秒。
var _defeat_last_usec := 0


func _process(_delta: float) -> void:
	# 結算/換場（_on_retry / _on_menu / _on_defeat_timeout）第一步都把 state
	# 切離結算態，這裡同步取消待觸發的倒數——否則 4 秒計時器會在玩家已經
	# 「重新開始」或「回到選單」後再發作，把新戰役踢回主選單
	if state != AppState.LOST and state != AppState.WON:
		_defeat_timer = 0.0
		return
	if _defeat_timer < 0.0:
		return
	var now_usec := Time.get_ticks_usec()
	var real := float(now_usec - _defeat_last_usec) / 1_000_000.0
	_defeat_last_usec = now_usec
	# 时钟跳動（系統時間被改）不出現負扣；單幀最多扣 1 秒
	_defeat_timer -= clampf(real, 0.0, 1.0)
	if _defeat_timer <= 0.0:
		_defeat_timer = -1.0
		defeat_timeout.emit()


func set_paused(paused: bool) -> void:
	if state != AppState.PLAYING and state != AppState.PAUSED:
		return
	state = AppState.PAUSED if paused else AppState.PLAYING
	get_tree().paused = paused

extends Node3D
## 生成系統（iter-35 多區化）：本節點直接在 arena 生成本局內容
## （warriors+mages 隻怪＋relics 顆聖物＋BOSS 鎮守北門）。
## 其他三個區域的敵人与聖物由 RegionBuilder 依 resources/regions/*.tres
## 的 enemy_counts/relic_count 佈防進場。
##
## ★ 計帳單一來源（iter-35 定案）：全圖總數只從 .tres 資料算，**不做
## 逐隻 register**——逐區逐幀補帳在「玩家移動觸發進區」的正式局永遠追不
## 齊（real 局 total 隨移動漂移、讀檔回填收歛性直接爆）。既有測試的計數
## 判據（save_test total=7）保持不變：arena 的怪仍逐隻 register，
## register 數＋其他區靜態數 = 全圖 total。
##
## 世界容器由 WorldDirector 持有（$WorldDirector/RegionHost/World），
## 本節點逐幀追隨目前區域（_world 換指），怪／聖物掛容器下＝切區連容器
## free，零跨區殘留。

@export var warriors := 4
@export var mages := 2
@export var relics := 3
## 世界區域數（全圖聖物總數的帳面來源＝各區 relic_count 之和；
## 實際分佈在 resources/regions/*.tres）
@export var world_regions := 4
## 首批上場怪數量（其餘為後備波）。開局 7 隻全場一起衝臉，玩家第一波
## 就被圍死；先上 4 隻、場上活著的 ≤2 隻時逐隻補上。只影響「上場節奏」
## 不影響總數——全部怪從生成起就 register（見 _spawn 的 _on_wave 佇列），
## total 恆為 warriors+mages+1（BOSS），既有測試（boss/smoke/save/
## won_boundary）的計數判據全部不動
@export var wave_initial := 4
## 場上存活低於此數才補下一隻
@export var wave_threshold := 2
## 補怪冷卻（幀）：殲滅一波後給玩家喘息，不至於秒接下一隻
@export var wave_refill_frames := 180
@export var warrior_scene: PackedScene
@export var mage_scene: PackedScene
@export var relic_scene: PackedScene
@export var boss_scene: PackedScene
@export var boss_pos := Vector3(0, 0.1, ARENA_SPAWN_Z)

const ARENA_SPAWN_Z := -16.0

var _world: Node = null
## 目前區域 id（WorldDirector.current_id 的鏡像）：BOSS 只在 arena 生成，
## 多區佈防的 skip 帳也按區結算
var _region_id: StringName = &""
## 本區扣除旗標（iter-35 多區讀檔）：非 arena 讀檔落點局，玩家所在區的
## 佈防敵人是場上帳（RegionBuilder 實生成），不進區外靜態額（防雙帳）
var _self_region_offset := false
## 本區佈防怪已「進場」數（iter-35 多區讀檔）：進場額從帳面額移入場上帳
## （total 不變、alive 加進場數）；去重用——同一區不重複補帳
var _region_appeared := 0


## 從 .tres 讀某區佈防怪數（非 arena；無 Director/查無→0）
func _region_spawn_count(rid: StringName) -> int:
	var dir := get_node_or_null("../WorldDirector")
	if dir == null or rid == &"arena" or String(rid) == "":
		return 0
	var def: Resource = dir.call("def_of", rid)
	if def == null:
		return 0
	var counts_v: Variant = def.get("enemy_counts")
	var n := 0
	if typeof(counts_v) == TYPE_DICTIONARY:
		for c in (counts_v as Dictionary).values():
			n += int(c)
	return n
var _spawn_started := false
var _spawned := false
## 生成排程旗標：_ready 設起、_on_spawn_timer 清掉。Timer 訊號若因場景
## 暫停/換場丟失，_process 逐幀補跑（見那裡注釋）
var _spawn_pending := false
## 讀檔局回填狀態機（_process 驅動，見 _step_backfill）
var _backfill_wait := false
var _backfill_guard := 0
var _backfill_stable := 0
var _backfill_prev := -1
var _skip_monsters := 0
var _skip_relics := 0
## 讀檔局的存檔全圖已收聖物（Main 在回填前用 set_pending_load_relics 注入）。
## ★ 不能用 _skip_relics 做區外扣抵：set_skip_counts 的 cap 在 arena 生成
## 數（3），邊界局存檔已收 12 會失真（iter-35 踩坑 left=9）
var _pending_load_relics := 0
## 讀檔局的存檔全圖 total（同上由 Main 進樹段注入；邊界局計數重建用）
var _pending_load_total := 0


## 讀檔局由 Main 在 set_skip_counts 同段呼叫：存檔的 relics_collected 全圖值
func set_pending_load_relics(relics_saved: int) -> void:
	_pending_load_relics = maxi(0, relics_saved)


## 讀檔局由 Main 進樹段呼叫：存檔的 monsters_total（邊界局計數重建用）
func set_pending_load_total(total_saved: int) -> void:
	_pending_load_total = maxi(0, total_saved)
## 讀檔局生成延後計數（幀）：Main._ready 先 call defer_spawn(n) 把生成往後
## 推 n 幀，再在「await 兩幀」之後 call set_skip_counts——skip 一定趕得上。
## 實測踩坑（iter-16）：_ready 排 Timer/pending 補跑最早下一幀就生成，
## 而 Main 的 set_skip_counts 排在兩次 await 之後（晚 2 幀），讀檔局
## spawn_all 永遠用 skip=0 全量生成、回填旗標永不點火
var _spawn_defer_frames := 0
## 讀檔局回填完成旗標：register 鏈穩定＋total/alive 回填後點火，
## Main._finish_ready 輪詢它決定何時套用存檔計數（見該處注釋）
var _load_settled := false

## 就位訊號：回填完成時發（_backfill_totals）。正常局不发——等待方
## （PlayerController 回血閘）用 is_settled() 輪詢兜底即可。
signal settled


## 本局是否已就位。★ 兩條點火路徑（iter-27 盤點，少認一條＝回血永遠關）：
##  · 讀檔回填局：_backfill_totals 點火 _load_settled
##  · 正常局：spawn 已開始且不在回填等待＝就位（is_settled 兜底分支）。
##    舊設計正常局永不點火（當時無人等待）；玩家脫戰回血上線後
##    PlayerController 成了等待者，訊號必須補全。
func is_settled() -> bool:
	if _load_settled:
		return true
	# 正常局兜底：spawn 已開始且不在回填等待中＝就位。
	# （回填局 _backfill_wait=True 攔住，不會誤判）
	return _spawn_started and not _backfill_wait


func _ready() -> void:
	_track_world()

	# ★ 生成排程用「本節點自己的一帧 Timer」訊號鏈延後一幀。實測踩坑
	# （iter-16）：(a) 呼叫端 await 執行期協程——4.8 parse 期拒絕；
	# (b) _ready 協程 await process_frame 延後——測試腳本手動 add_child＋
	# free 重建場景時協程恢復鏈隨舊場景丟棄，靜默死亡（實測重建局永不
	# 生成）；(c) SceneTree.create_timer——process 驅動，結算暫停/樹狀態
	# 異常時不觸發（實測正常局 total 恆 0）。本節點的 SceneTreeTimer 由
	# 引擎持有、timeout 訊號進 Callable，配 _spawn_pending 旗標＋逐幀補跑
	# （見 _process）兜住所有丟失路徑。
	# ★ 讀檔局（Main._enter_tree 已 arm_spawn_when_skipped）不排 Timer：
	# 實測踩坑（iter-16）手動 add_child 場景裡本節點 ready＋Timer 比
	# Main 協程恢復早一幀，Timer 必然搶在 skip 之前生成。生成改由
	# _process 的「skip 就緒」閘門獨佔驅動（協程恢復先於同幀 _process，
	# 實測 set_skip_counts 一定趕得上）
	_spawn_pending = true
	# ★ 跨局殘留清零（iter-35 踩坑邊界讀檔局 left=9）：本節點腳本跨場景
	# 復用，上一局的 pending（回填局暫存未落地被拆）/吞局記號/本章 appeared
	# 不清的話，新局灌帳扣抵與去重全部錯帳
	_pending_grant_mons = 0
	_pending_grant_relics = 0
	_self_region_offset = false
	_region_appeared = 0
	_load_settled = false
	_grant_done = false
	_backfill_wait = false
	_skip_monsters = 0
	_skip_relics = 0
	_skip_ready = false
	_pending_load_relics = 0
	_pending_load_total = 0
	_ready_frame = Engine.get_frames_drawn()
	if not _spawn_armed_pending:
		var t := get_tree().create_timer(0.001)
		t.timeout.connect(_on_spawn_timer)


var _pending_frames := 0
## _ready 執行時的引擎幀號（補跑 2 幀閘門用；-1 = 尚未 _ready）
var _ready_frame := -1


## 追隨目前區域容器（iter-35 多區化）：
## - 有 WorldDirector（正式局）→ 用 $WorldDirector 的 current_id／區域根，
##   容器統一命名 "World"（WorldDirector 保證），怪與聖物掛容器下＝切區
##   連容器 free，零跨區殘留。
## - 無 WorldDirector（既有測試直掛 World 的場景、選單背景）→ 退回
##   "../World"（舊行為完全不變）。
func _track_world() -> void:
	var dir := get_node_or_null("../WorldDirector")
	if dir != null:
		# ★ 必須等 current_id 點火（Director._ready 已進區）才改追。
		# 本節點 _ready 早於 Director（相鄰節點先序），此時 current_id
		# 仍空——若直接退回 "../World"，正式局該路徑不存在，spawn_all
		# 的 _world==null 閘會永遠攔住生成（iter-35 實測踩坑）。
		# 未就緒時保持 _world=null，spawn Timer（延後多幀）自然等得到。
		var cid: StringName = dir.get("current_id")
		if String(cid) == "":
			_world = null
			return
		_region_id = cid
		# ★ 切區補帳（iter-35）：從 arena 走進程序化區時，該區佈防怪的帳
		# 原本在區外靜態額（帳面額）；怪「進場」後改走場上帳——total 不變
		# （帳面額減、場上額加），alive 加上進場數（可殺壓力）。
		# ★ 只補「場上出現」不碰 total：total 灌水實測踩坑（alive 6≠5）
		if _world != null and is_instance_valid(_world) \
				and String(cid) != "" and cid != &"arena":
			var appear: int = _region_spawn_count(cid) - _region_appeared
			if appear > 0:
				# ★ 進場＝帳面額轉場上帳：怪已計入 total（正常局灌帳含全部
				# 程序化區額；非 arena 讀檔局由吞局段加回本區額）。進場只
				# 加 alive（可殺壓力），動 total 必雙帳（實測踩坑 total=15）
				GameManager.monsters_alive += appear
		_region_appeared = _region_spawn_count(cid) if String(cid) != "" else 0
		var w := dir.get("_region_root") as Node
		_world = w if w != null and is_instance_valid(w) else null
		return
	_world = get_node_or_null("../World")


func _process(_delta: float) -> void:
	# ★ 非 arena 讀檔落點局（iter-35 多區讀檔）：玩家落在郊區/墓穴/高地
	# 入口，本區佈防敵人是場上帳（RegionBuilder 實生成），不進區外帳；
	# arena 的 7 怪 3 聖物不重生（照跑會把決戰區敵人灌進郊區局——實測
	# 雙帳 total=2 alive=16）。吞局只做「帳務」：灌帳（扣本區額）＋細分帳
	# ＋就位旗標；計數細分由 Main._finish_ready 的存檔回填收尾。
	# 判據：skip 就位＋Director 現區≠arena＋本局尚未灌帳未就位
	if _spawn_armed_pending and _skip_ready and not _grant_done and not _load_settled:
		var dir_p := get_node_or_null("../WorldDirector")
		var rid := StringName(String(dir_p.get("current_id"))) if dir_p != null else &""
		if String(rid) != "" and rid != &"arena":
			# ★ 邊界局（存檔瞬間已全圖通關）走專屬收斂段：不生成、不吞局，
			# 但計數必須有「本局权威值」——Main 邊界路徑跳過 start_game，
			# total 殘留舊局帳（實測雙帳 total=40）。計數從存檔重建後點火，
			# 順序仍由 Main 主導（_finish_ready 等旗標 → apply_loaded_progress）
			if _pending_load_relics >= GameManager.RELICS_REQUIRED:
				_spawn_armed_pending = false
				_spawn_pending = false
				_grant_done = true
				GameManager.monsters_total = _pending_load_total
				GameManager.monsters_alive = 0
				# 聖物帳同態：區外靜態額全數認帳為「已進場」（存檔已收 ≥ 門檻
				# ＝場外已無未探明聖物），否則 _offregion_relics_left 殘留
				# 9 顆把勝利判據吞掉（實測 won 不觸發）
				GameManager.grant_offregion_totals(0, 0)
				GameManager.set("_offregion_relics_spawned",
					int(GameManager.relics_offregion))
				# ★ 細分帳不在此灌（iter-35 踩坑 slain=29）：Main._ready 之後
				# 才跑 apply_loaded_progress，它按存檔 killed 自己做 load_kill_split
				_backfill_wait = false
				_load_settled = true
				settled.emit()
				_tick_backlog()
				return
			_region_id = rid
			_self_region_offset = true
			_spawn_pending = false
			_spawn_armed_pending = false
			# ★ 帳務三段（存檔同態 total ＝ 帳面額＋殲滅＋本區額）：
			#  1) 本區場上額 ＝ RegionBuilder 佈防數（RegionBuilder 自己生成，
			#     帳在此單筆補進 total/alive；_self_region_offset 讓 grant 扣本區）
			#  2) 存檔殲滅額 off_killed → 加 total ＋ 細分帳
			#  3) 區外帳面額（其他區未探明）＝ _offregion_totals()。存檔
			#     killed 的構成（本區額／區外額）本地無法拆——若 cap 殲滅額
			#     再疊 total，會把「本區被殺的」重複計帳（實測踩坑 total=20）；
			#     殲滅扣抵交給 Main 回填段的 max(重建值, 存檔 total) 收斂
			var off_killed: int = mini(offregion_expect(), maxi(0, _skip_monsters))
			var self_region_pending: int = _region_spawn_count(rid)
			# ★ 先灌帳再加殲滅額（iter-35 踩坑 total=20）：吞局時 _backfill_wait
			# 恆 false，grant 直接落地——若先加 off_killed 進 total，灌帳不再
			# 經 pending 路徑扣它，殲滅額雙帳
			_grant_offregion_progress_capped(_skip_relics, 0)
			GameManager.monsters_total += self_region_pending + off_killed
			GameManager.monsters_alive += self_region_pending
			_region_appeared = self_region_pending
			# ★ 本區聖物帳（iter-35）：RegionBuilder 生成的 relic 走 _collect
			# 路徑（玩家收），但「場上有幾顆」的帳要先進 _offregion_relics_spawned
			# 口徑——_offregion_relics_left 是「未進場」額，本區 relic 已進場，
			# 計數器必須認帳（RegionBuilder 自己 note，見 _spawn_relics）
			# 細分帳：存檔 killed 全數認帳為區外殲滅
			GameManager.load_kill_split(maxi(0, _skip_monsters - off_killed), off_killed)
			_backfill_wait = false
			_load_settled = true
			settled.emit()
			_tick_backlog()
			return
	# 多區化：逐幀同步區域引用（WorldDirector 進區／換區都發生在兩幀之間，
	# 本節點所有世界依賴動作——spawn_all／聖物掛載——都讀 _world）
	_track_world()
	# 讀檔局（Main._enter_tree 已 arm_spawn_when_skipped）：本節點是
	# _process 狀態機的最早消費者——skip 就緒（Main 協程恢復段設好）後
	# 在這裡一次性生成，順序天然排在 Main 之前，回填鏈同幀點火
	if _spawn_armed_pending and _skip_ready:
		_spawn_armed_pending = false
		_spawn_defer_frames = 0
		if _spawn_pending and _world != null and is_instance_valid(_world):
			_on_spawn_timer()
		if _backfill_wait:
			_step_backfill()
		_tick_backlog()
		return
	# 生成 Timer 丟失（場景暫停/訊號丟失）時的逐幀補跑。正常路徑
	# _on_spawn_timer 先清旗標，永遠輪不到這裡。
	# ★ 補跑有 2 幀閘門：實測踩坑（iter-16）手動 add_child 場景裡
	# Timer 與 ready 同幀觸發，Main 協程恢復段要再晚一幀——補跑必須等
	# 「_ready 已排定 pending 且至少過了 2 幀」才允許兜底。
	# ★ 兜底分支清 _spawn_pending（iter-27 盤點）：走到這裡＝Timer
	# 確定沒了，旗標留在身上會讓之後任何讀它的人都以為「還有 Timer
	# 會來」。行為不變（spawn_all 本來就防重入），屬清帳性質。
	if _spawn_pending and not _spawn_armed_pending:
		# _ready 排定時點：本幀計 0，下一幀起才累加
		if _ready_frame >= 0:
			_pending_frames = Engine.get_frames_drawn() - _ready_frame
		if _pending_frames < 2:
			pass
		elif _spawn_defer_frames > 0:
			_spawn_defer_frames -= 1
		elif _world == null or not is_instance_valid(_world):
			# 世界未就緒（等 WorldDirector 進區）：不清旗標、下幀再試
			pass
		else:
			_spawn_pending = false
			_on_spawn_timer()
	if _backfill_wait:
		_step_backfill()
	_tick_backlog()


## 讀檔局由 Main._ready 同步段呼叫：取消 Timer/補跑的生成權，生成改由
## _process 等「skip 就緒」（set_skip_counts 被呼叫）後執行。
## 可在 SpawnSystem._ready 之前呼叫（父先於子 ready）——旗標先記下，
## _process 的閘門同時查 pending＋skip，順序怎麼排都不會搶跑
func arm_spawn_when_skipped() -> void:
	_spawn_armed_pending = true


var _spawn_armed_pending := false
## set_skip_counts 已執行的標記（讀檔局生成閘門的第二個條件）
var _skip_ready := false


## 讀檔局由 Main._ready 在 set_skip_counts 前先呼叫：把生成往後推 n 幀
## （覆盖 Timer 已排定的可能）。Timer 觸發時同樣受本計數管控
func defer_spawn(frames: int) -> void:
	# 只在尚未生成時有效：補跑已執行（pending 已清）時推遲無意義，靜默忽略
	if not _spawn_pending:
		return
	_spawn_defer_frames = maxi(_spawn_defer_frames, frames)


## 讀檔局回填狀態機（_process 驅動）：等本局 register 連續兩幀不成長
## （上限 30 幀），回填 total/alive 並點火 _load_settled
func _step_backfill() -> void:
	if not is_inside_tree():
		return
	var t := GameManager.monsters_total
	if t == _backfill_prev and t > 0:
		_backfill_stable += 1
	else:
		_backfill_stable = 0
	_backfill_prev = t
	_backfill_guard += 1
	if _backfill_stable >= 2 or _backfill_guard >= 30:
		_backfill_wait = false
		_backfill_totals(_skip_monsters)


func _on_spawn_timer() -> void:
	if not _spawn_pending:
		# 同幀重複觸發（Timer 與 _process 補跑競態）
		return
	# ★ Timer 也要過延後計數的閘。實測踩坑（iter-16）：手動 add_child 的
	# 場景裡，父節點 Main._ready 協程恢復段晚於本節點 ready＋Timer 一幀，
	# defer_spawn 來不及在 Timer 觸發前到達。Timer 這次讓路（不清旗標），
	# 之後由 _process 逐幀倒數補跑
	if _spawn_defer_frames > 0:
		# 讀檔局：Main 用 defer_spawn() 把生成往後推，等 set_skip_counts
		# 就位。Timer 已消耗，之後由 _process 逐幀倒數後補跑
		return
	# ★ 世界未就緒不生成也不清旗標（iter-35）：正式局的 _world 要等
	# WorldDirector._ready 進區點火 current_id，Timer 可能早於它一幀。
	# 保持 _spawn_pending 讓 _process 補跑鏈逐幀重試直到世界出現
	if _world == null or not is_instance_valid(_world):
		return
	_spawn_pending = false

	if not is_inside_tree():
		return
	# ★ 等「本局 register 全部到齊」→ 生成 → 等 register 穩定 → 回填 →
	# 點火。踩過的坑（iter-16）：register 由怪的 _ready 觸發，ModelHost
	# 掛模型的協程把部分怪的進樹推遲很多幀；在 spawn_all 尾端 await
	# 回填的話，呼叫端（Main._ready）拿不到協程對象（Godot 4.8 對 parse
	# 期回傳 void 的函式不給 await），只能輪詢旗標——回填排在哪都有競態。
	# 收斂：整條鏈都在 SpawnSystem 自己的計時器回呼裡一口氣做完
	spawn_all()
	if _skip_monsters <= 0 and _skip_relics <= 0:
		# 正常局：無回填需求，旗標不點火也無人在等
		return
	# ★ 回填鏈不放在本回呼的協程裡。實測踩坑（iter-16）：訊號回呼裡
	# await 之後的續跑在「手動 add_child＋free 重建場景」的 headless
	# 測試環境下靜默消失（print 完全不執行、旗標永不點火）——Godot 4.8
	# 對「回呼函式變協程」的恢復排程與一般 _process 協程不同步。
	# 改用本節點 _process 的狀態機（引擎每幀驅動，無協程競態）
	_backfill_wait = true
	_backfill_guard = 0
	_backfill_stable = 0
	_backfill_prev = -1


func _backfill_totals(killed_v: int) -> void:
	# ★ 先灌區外帳（見 _grant_offregion_progress）、再算 alive（iter-35
	# 踩坑：先 alive＝total−killed 後才 grant，區外額 13 隻被算進 alive）。
	# grant 只加 total 不加 alive；alive 用「灌帳前」的 arena 帳算：
	#   alive ＝ arena_total（灌帳前 total）− killed
	# killed 是存檔的 arena 殲滅數（skip 閘已把區外殲滅排除在回填之外——
	# 存檔 killed 若含區外額，那是 won_boundary 測試直接灌的帳，
	# 下方 clamp 保底不為負）
	var arena_total := GameManager.monsters_total
	var off_killed_v := 0
	# ★ 殭屍 register 防呆（iter-35 踩坑 save_test 讀檔局 arena_total=18）：
	# 回填收斂（本函式執行點）時 total 必須只有本局 arena register。
	# 讀檔局灌帳只有 pending 路徑（暫存不落地）與吞局段（不經本函式），
	# 此刻 total＞本局 arena 應有額＝換場空檔的舊局怪 register 混入
	# （章閘擋不住「新局 spawn 窗內才送達」的舊局 register）。权威上限：
	# arena 全量＝warriors＋mages＋BOSS。超出的殭屍帳直接裁掉
	if _skip_monsters > 0:
		arena_total = mini(arena_total, warriors + mages + 1)
	if _skip_monsters > 0:
		# Main 傳進的存檔值 killed_v 為準，不用回填等待期間累加的
		# monsters_alive_died——換場 free 觸發的舊局殭屍死亡會污染它
		# （殭屍怪 Die 狀態的 call_deferred 回呼跨場景送達）
		off_killed_v = mini(offregion_expect(), maxi(0, killed_v))
		# ★ 帳面額已扣掉的殲滅額要加回 total（存檔同態）：grant 路徑只灌
		# 「未探明額 13−2＝11」，殲滅帳 2 在此加回——區外殲滅經 killed 進
		# total（iter-35 踩坑 region 讀檔局 total 少算殲滅額）
		# arena 讀檔局（arena_total>0）不需要：它的 killed 由下方
		# `monsters_total += killed_v` 統一進帳
	if _pending_grant_mons > 0 or _pending_grant_relics > 0:
		_grant_done = true
		# 讀檔局的區外帳用「存檔口徑」灌帳：存檔 total 是存檔瞬間的帳，
		# 當時可能已有區外怪被殺（它們離開帳面額、進 killed）。帳面額
		# 只剩「未探明」部分＝靜態額−存檔區外殲滅，殲滅額經 killed 加回
		# total，兩本帳加起來與存檔瞬間同態。聖物帳同理：存檔 relics_v
		# 含已收的區外聖物，靜態額要扣掉已收額。
		# ★ 扣抵額口徑（iter-35 踩坑邊界讀檔局 left=9、勝利吞局）：
		# 存檔已收 relics_v 是跨區全圖帳，區外靜態額要扣掉「已收中屬區外
		# 的部分」。本地無分佈資訊——保守假設已收優先落在 arena 場
		# （本局生成上限 relics 顆），殘差認帳為區外已收
		var relic_credit: int = mini(
			maxi(0, _pending_load_relics - relics), _pending_grant_relics)
		GameManager.grant_offregion_totals(
			maxi(0, _pending_grant_mons - off_killed_v),
			maxi(0, _pending_grant_relics - relic_credit))
		_pending_grant_mons = 0
		_pending_grant_relics = 0
		# ★ 帳本錨定（iter-35 踩坑 alive=16）：回填等待的數幀裡，換場 free
		# 觸發的舊局殭屍死亡照樣經 on_monster_died 污染 alive/died。
		# 殭屍帳的準確判據是「章」：殭屍怪帶舊世代章，其帳全部在
		# _offregion_kills（take_offregion_kill 不查章，只認 meta）。
		# grant 剛把 _offregion_kills 歸零，此刻非零＝全是回填窗殭屍帳，
		# 退回 alive、清掉 died。本局真實死亡只可能在 settled 之後。
		var zombie_off: int = int(GameManager.get("_offregion_kills"))
		GameManager.monsters_alive += maxi(0, int(zombie_off))
		GameManager.set("_offregion_kills", 0)
		GameManager.monsters_alive_died = 0
		# ★ 區外殲滅帳加回 total（存檔同態）：grant 灌的是「未探明額」，
		# killed 裡的區外殲滅額經本行進帳。arena 讀檔局 off_killed_v 同值
		# 但下方 `+= killed_v` 已含全部殲滅——只在無 arena register 鏈
		# （非 arena 讀檔局，arena_total=0）時補這筆
		if arena_total == 0 and off_killed_v > 0:
			GameManager.monsters_total += off_killed_v
	else:
		# ★ grant 在回填收斂前就落地（正常順序：spawn_all 尾端直接灌）：
		# 帳已在 total 內，不能再加，但要清掉 pending 旗標——留著的話
		# 後續「偽回填」（Main 對已就位局補發 load_pending）會重灌一次，
		# total 灌水（iter-35 實測 save_test total=26）
		_grant_done = true
	GameManager.monsters_total = GameManager.monsters_total + killed_v
	GameManager.monsters_alive = clampi(arena_total - killed_v, 0, GameManager.monsters_total)
	# ★ 殭屍帳防呆（iter-35 實測踩坑 alive=1）：回填等待的數幀裡，換場 free
	# 觸發的舊局殭屍死亡經 on_monster_died 扣穿 alive／污染 died。本局
	# register 鏈（arena_total，收斂判定已保证其穩定＝本局權威數）＋存檔帳
	# 才是權威口徑：alive 恒為 arena 全量−存檔殲滅，died 只認存檔細分
	GameManager.monsters_alive_died = 0
	GameManager.monsters_alive = clampi(arena_total - killed_v, 0, GameManager.monsters_total)
	# iter-35：殲滅細分帳回填（存檔 killed 是 slain 總額，拆回兩本帳）：
	# 區外額優先認帳（cap 在存檔值內），殘差（存檔 killed < 區外帳面額）
	# 留在未死帳——讀檔局還可殺的數＝total−slain，與存檔瞬間同態
	GameManager.load_kill_split(maxi(0, int(killed_v) - off_killed_v), off_killed_v)
	GameManager.monster_count_changed.emit(
		GameManager.monsters_alive, GameManager.monsters_total)
	GameManager.monsters_slain_changed.emit(
		GameManager._slain_total(), GameManager.monsters_total)
	_load_settled = true
	settled.emit()


func spawn_all() -> void:
	if _spawn_started or _spawned or _world == null:
		return
	# 防重入要補查「是否還在樹裡」：call_deferred／協程排程到執行之間，
	# 場景可能已被拆（測試快進換場）。實測踩坑（iter-16）：拆場後協程恢復
	# 時 GameManager 是 autoload 仍合法，register 把計數加到「下一局」的
	# _ready 之後，total 翻倍（save_test 實測 total=14 expect 7）
	if not is_inside_tree():
		return
	_spawn_started = true
	_spawned = true
	_used_points.clear()

	# ★★★ 讀檔局計數：不歸零、不清場（歸零反而把「本局已 register」的
	# 累加一起抹掉；實測踩坑 iter-16 total=5）。語意：
	#   本局 register 數（殭屍怪不會再 register）＋存檔 killed ＝ 總數
	# 見函式尾端 _backfill_totals
	var points: Array[Vector3] = []
	if _world.has_method("spawn_points"):
		points = _world.call("spawn_points")
	elif _world.has_method("get_exit_points"):
		# 程序化區（RegionBuilder）沒有 spawn_points：用門口當生成點池
		# （怪在門附近出沒，符合 ambush 語意；iter-35 踩坑 Nonexistent call）
		for ex in _world.call("get_exit_points").values():
			var p := ex as Vector3
			var inward := Vector3(-p.x, 0, -p.z)
			points.append(p + (inward.normalized() * 6.0 if inward.length_squared() > 0.01 else Vector3.ZERO))
		if points.is_empty():
			points.append(Vector3(8, 0.1, 8))
	var player_pos := Vector3.ZERO
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if pl != null:
		player_pos = pl.global_position
	# 讀檔合併：跳過前 skip_monsters 隻（視為已擊殺）、只補剩下的聖物。
	# 注意：BOSS 排在最後生成，存檔 killed <= 基礎敵數時 BOSS 照生，
	# killed > 基礎敵數代表含 BOSS，_spawn_boss 自行跳過。
	var total_mons := warriors + mages
	# ★ 分批出場（iter-21）：全部怪從生成起就 register（total 恆定、
	# 勝利檢查的 total>0 閘不破、讀檔回填的「register 不成長」收歛性
	# 不破），但只有首批 wave_initial 隻真的進樹；其餘掛成 pause 佇列
	# 節點，場上存活 ≤ wave_threshold 時由 _process 逐隻喚醒。
	# 為什麼「pause＋佇列節點」而不是「延後 add_child」：
	#  · register 必須在進樹時發生（怪的 _ready 不報，只有 SpawnSystem
	#    報），延後進樹＝延後 register＝total 隨幀成長，讀檔局的回填
	#    狀態機（等 register 連續兩幀不成長）與所有「等齊 7 隻」的
	#    測試判據全被拖下水。
	#  · process_mode=PAUSED 的節點及其子樹完全凍結：AI 不會在場外
	#    先追玩家、不會擋路、不會被玩家提前砍到；換場時跟隨本場景
	#    一起 free，零洩漏。
	#  · 佇列節點是「純容器」不是怪：free 它不會觸發 on_monster_died
	#    （死亡回報在怪的 Die 狀態裡，不在 _exit_tree），所以結算倒數
	#    期間換場，佇列殘怪不會把下一局的 alive 扣爆（wiring 測試實測
	#    踩過：用 free() 假裝殺死會污染計數）。
	_backlog.clear()
	_backlog_guard = 0
	var skip_eff := mini(_skip_monsters, total_mons)
	for k in range(skip_eff, total_mons):
		var is_warrior := k < warriors
		var pos := _far_point(points, k, player_pos)
		if k < maxi(0, wave_initial):
			_spawn(warrior_scene if is_warrior else mage_scene, pos)
		else:
			_spawn_queued(warrior_scene if is_warrior else mage_scene, pos)

	for k in range(_skip_relics, relics):
		if relic_scene == null:
			break
		var r := relic_scene.instantiate()
		# 群組在進樹前設好（Godot 4.8 雷：運行動詞加群組不穩）
		r.add_to_group("relic")
		var ang := randf() * TAU
		var d := randf_range(1.5, 4.0)
		r.position = Vector3(cos(ang) * d, 0.6, sin(ang) * d)
		# 至少離玩家 1.5m：玩家出生點隨機漂移，貼身聖物會在進樹同幀被碰觸
		# 自動撿走，玩家根本看不到（smoke 偶發 relics<3 的根因）
		var pl2 := get_tree().get_first_node_in_group("player") as Node3D
		if pl2 != null:
			var flat := Vector3(r.position.x, 0.0, r.position.z)
			var pp := Vector3(pl2.global_position.x, 0.0, pl2.global_position.z)
			if flat.distance_to(pp) < 1.5:
				var away := flat - pp
				if away.length_squared() < 0.0001:
					away = Vector3(cos(ang), 0.0, sin(ang))
				r.position = (pp + away.normalized() * 1.5) + Vector3(0, 0.6, 0)
		get_parent().add_child(r)
	_spawn_boss()
	_grant_offregion_progress()


## iter-35 多區計帳（單一來源＝.tres 資料，不做逐隻 register）：
## 其他區域的佈防敵人与聖物不進場就無法逐隻記帳（玩家何時進區不可控，
## 逐區補帳會造成 total 漂移——iter-35 實測踩坑）。開局直接把「非 arena
## 區」的靜態數額一次灌入 total 與 relics 帳：
##   monsters_total ＝ arena（register 鏈：warriors+mages+BOSS）＋Σ其他區
##   relics_collected 語意＝全圖「尚存聖物」由 relic 群組清點；这里把
##   其他區的 relic_count 總數加進 GameManager 的新欄區外聖物數，
##   HUD／勝利判定用「群組清點＋區外清點」合計。
## 讀檔 skip 只作用在 arena 本局生成（既有語意完全不變）。
func _grant_offregion_progress() -> void:
	_grant_offregion_progress_capped(0, 0)


## iter-35 吞局專用：灌帳減去「存檔殲滅額／已收聖物」（這些已另行進帳，
## 帳面額只灌未探明部分）。cap 由呼叫端傳入
func _grant_offregion_progress_capped(relic_cap: int, kill_cap: int) -> void:
	var totals := _offregion_totals()
	var extra_mons := maxi(0, int(totals[0]) - kill_cap)
	var extra_relics := maxi(0, int(totals[1]) - relic_cap)
	if _grant_done:
		return
	# ★ 灌帳必須在回填收歛「之後」：_step_backfill 用「monsters_total 連續
	# 兩幀不成長」判定 register 鏈安定——本函式若同步加 total，對照組永遠
	# 追不上（讀檔局回填誤判）。正常局（無回填等待）直接灌；回填局暫存，
	# 由 _backfill_totals 點火後補跑。
	if _backfill_wait:
		_pending_grant_mons = extra_mons
		_pending_grant_relics = extra_relics
	else:
		_grant_done = true
		GameManager.grant_offregion_totals(extra_mons, extra_relics)


## 灌帳暫存（回填局專用，見 _grant_offregion_progress 注釋）
var _pending_grant_mons := 0
var _pending_grant_relics := 0
## 冪等防呆：區外帳一局只灌一次（實測踩坑：讀檔鏈多條路徑都碰灌帳，
## 重複加帳 total 灌水）。見 _grant_offregion_progress／_backfill_totals
var _grant_done := false


## iter-35：區外帳的公開彙算口（從 .tres 現算，與 _grant_offregion_progress
## 同來源）。讀檔路徑（GameManager.apply_loaded_progress）拆帳用：存檔
## total 含區外額，本局只重建 arena register 鏈。
func offregion_expect() -> int:
	return int(_offregion_totals()[0])


func offregion_relics_expect() -> int:
	return int(_offregion_totals()[1])


## 從 WorldDirector 的 .tres 彙算 [怪數, 聖物數]。無 Director（舊測試局）→ 0
func _offregion_totals() -> Array:
	var dir := get_node_or_null("../WorldDirector")
	if dir == null:
		return [0, 0]
	var extra_mons := 0
	var extra_relics := 0
	for rid_v in dir.call("regions"):
		var rid := StringName(String(rid_v))
		if rid == &"arena":
			continue
		# ★ 本區扣除（iter-35 踩坑雙帳 17＞13）：非 arena 讀檔落點局，
		# 玩家所在區的佈防敵人是「場上帳」（RegionBuilder 實生成），
		# 不能同時留在區外靜態額——扣本區額
		if _self_region_offset and rid == _region_id:
			continue
		var def: Resource = dir.call("def_of", rid)
		if def == null:
			continue
		var counts_v: Variant = def.get("enemy_counts")
		if typeof(counts_v) == TYPE_DICTIONARY:
			for c in (counts_v as Dictionary).values():
				extra_mons += int(c)
		var rc_v: Variant = def.get("relic_count")
		if rc_v != null:
			extra_relics += int(rc_v)
	return [extra_mons, extra_relics]


## BOSS 生成：讀檔時若存檔總數已含 BOSS（>= 基礎敵數＋1）視為已擊殺，跳過。
## BOSS 不佔普通生成點、不参与 _spread（體型大、固定鎮守北門）。
## iter-35 多區化：BOSS 只鎮守 arena（終局區）——程序化區沒有北門地形，
## 且全圖 BOSS 一筆帳，BOSS 戰就是收集完 12 顆聖物後回競技場決戰。
func _spawn_boss() -> void:
	if boss_scene == null:
		return
	# ★ 用 _region_id 閘會誤傷讀檔局（iter-35 踩坑）：本局首次 spawn 可能
	# 發生在 Main.switch_to_start 換區之後（_region_id 已是別區），BOSS 是
	# 全圖一筆帳、鎮守 arena 北門，跟「玩家目前在哪」無關。改讀 Director 的
	# 「本局決戰區」常數（無 Director 的舊測試局退回 _region_id 語意）
	var dir := get_node_or_null("../WorldDirector")
	var boss_region := String(_region_id)
	if dir != null:
		boss_region = String(dir.call("boss_region"))
	if boss_region != "" and boss_region != "arena":
		return  # 其他區域的敵人由區域自身佈防（iter-35）
	if _skip_monsters > warriors + mages:
		return
	var b := boss_scene.instantiate()
	if b == null or not _is_monster(b):
		if b != null:
			b.free()
		return
	b.position = boss_pos
	# 注入召喚場景（避免 BoneWarlord.tscn 反向引用 SkeletonWarrior.tscn）
	var st := b.get_node_or_null("StateMachine/Main")
	if st != null and warrior_scene != null:
		st.set("summon_scene", warrior_scene)
	# ★ 章在進樹前蓋（同 _spawn 的注釋：換場 exit 回呼順序）
	GameManager.stamp_monster(b)
	get_parent().add_child(b)
	GameManager.register_monster(b)
	_ensure_hostile_group(b)


## 讀檔後由 Main.gd 在 spawn_all() 前設定：跳過已擊殺怪物與已拾取聖物的數量
func set_skip_counts(skip_monsters: int, skip_relics: int) -> void:
	# 上限含 BOSS（總數 = warriors + mages + 1）
	_skip_monsters = clampi(skip_monsters, 0, warriors + mages + 1)
	_skip_relics = clampi(skip_relics, 0, relics)
	# 讀檔局生成閘門的「skip 就緒」條件（見 arm_spawn_when_skipped）
	_skip_ready = true


## 從生成點挑離玩家最遠的候选（避免出生被圍毆）
func _far_point(points: Array[Vector3], idx: int, from: Vector3) -> Vector3:
	if points.is_empty():
		return Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
	var best := points[idx % points.size()]
	var best_d := -1.0
	for k in range(points.size()):
		var p := points[(idx + k * 5) % points.size()]
		var d := p.distance_squared_to(from)
		if d > best_d:
			best_d = d
			best = p
	return best


var _used_points: Array[Vector3] = []


func _spread(pos: Vector3) -> Vector3:
	# 同生成點的多隻怪要錯開（至少 1.2m），否則模型互相重疊
	var p := pos
	var guard := 0
	while guard < 24:
		var clash := false
		for u in _used_points:
			if p.distance_to(u) < 1.2:
				clash = true
				break
		if not clash:
			break
		p += Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
		p.x = clampf(p.x, -6.0, 6.0)
		p.z = clampf(p.z, -6.0, 6.0)
		guard += 1
	_used_points.append(p)
	return p


func _spawn(ps: PackedScene, pos: Vector3) -> void:
	if ps == null:
		return
	var m := ps.instantiate()
	if not _is_monster(m):
		# --script（headless test）模式下 class_name 不在全域命名空間，
		# `as MonsterAI` 會得到 null——改 duck-typing，只認 register 訊號路徑
		if m != null:
			m.free()
		return
	var mon := m
	mon.position = _spread(pos) + Vector3(0, 0.1, 0)
	# 掛進目前區域容器（多區化）：切區連容器一起 free，殭屍怪不會跨區殘留
	(_world if _world != null and is_instance_valid(_world) else get_parent()).add_child(mon)
	# ★ 章在「進樹前」蓋（iter-35 踩坑 alive=16）：換場 free 舊場景時，
	# 舊怪的 Die 狀態 exit 回呼在同幀送達死亡帳——章若晚於進樹，
	# exit 回呼落在蓋章之前，殭屍帳就計進新局。進樹前排隊、進樹時觸發
	# exit，順序天然正確
	GameManager.stamp_monster(mon)
	GameManager.register_monster(mon)
	# ★ 群組補發（--script 模式實測雷）：headless --script 下怪進樹時
	# CharacterBase._ready 的 add_to_group 會靜默失效（同幀對照組：手動
	# 重演同一串 add_child 卻正常）。正式跑遊戲不觸發，但分批邏輯必須
	# 在兩種模式都成立——這裡統一「該在場的就補發」，冪等無副作用
	_ensure_hostile_group(mon)


## 怪是否「該在敵人群組」：不在 WaveQueue 佇列容器內即在場。
## 沿父鏈找容器（CharacterBase._ready 同款判據）
func _in_wave_queue(m: Node) -> bool:
	var pa := m.get_parent()
	while pa != null:
		if String(pa.name) == "WaveQueue" or bool(pa.get_meta("wave_queue", false)):
			return true
		pa = pa.get_parent()
	return false


## hp≤0 視為已死（殭屍怪在 Die 狀態 queue_free 前仍留在樹上）。
## 用 duck 讀 hp，--script 模式下 class_name 認不出也照樣能判
func _is_dead(m: Node) -> bool:
	var hp_v: Variant = m.get("hp")
	return hp_v != null and float(hp_v) <= 0.0


func _ensure_hostile_group(m: Node) -> void:
	if _in_wave_queue(m):
		return
	if _is_dead(m):
		# 死亡清場路徑（MonsterDieState._exit_tree）可能正好排在補發之前，
		# 補了就把「已死待 free」的怪永久留在敵人群組裡
		return
	var is_boss_v := false
	var boss_v: Variant = m.get("is_boss")
	if boss_v != null:
		is_boss_v = bool(boss_v)
	if bool(m.call("is_in_group", "character")):
		if not bool(m.call("is_in_group", "hostile_monster")):
			m.call("add_to_group", "hostile_monster")
		if is_boss_v and not bool(m.call("is_in_group", "boss_warlord")):
			m.call("add_to_group", "boss_warlord")


## 分批出場的佇列（iter-21）。容器節點本身不是怪：free 容器不會觸發
## on_monster_died（死亡回報在怪的 Die 狀態，不在 _exit_tree）。
var _backlog: Array[Node] = []
var _backlog_guard := 0


## 怪物件判據（iter-21 修正）：`m is MonsterAI` 在 --script headless 模式下
## 恒為 false——class_name 全域命名空間快取在 --script 載入期未重建，
## `is`/`as` 認不出（實測：佇列怪被當非怪 free 掉、場上全量 7）。
## 改 duck-typing：認 MonsterAI 的專屬屬性組合（machine＋faction）。
func _is_monster(m: Object) -> bool:
	if m == null or not (m is Node):
		return false
	return ("machine" in m) and ("faction" in m)


## 生成一隻「已 register 但凍結在佇列」的怪：怪進 pause 容器 →
## 整棵子樹凍結（AI 醒不來、群組不在場），register 照常計入 total。
func _spawn_queued(ps: PackedScene, pos: Vector3) -> void:
	if ps == null:
		return
	var m := ps.instantiate()
	if not _is_monster(m):
		if m != null:
			m.free()
		return
	var mon := m
	var holder := Node3D.new()
	holder.name = "WaveQueue"
	holder.set_meta("wave_queue", true)
	holder.process_mode = Node.PROCESS_MODE_ALWAYS
	mon.position = _spread(pos) + Vector3(0, 0.1, 0)
	mon.process_mode = Node.PROCESS_MODE_DISABLED
	# ★ 順序決定身分：先掛進容器、再進樹。CharacterBase._ready 沿父鏈
	# 找 WaveQueue 容器決定「不入 hostile_monster 群組」——若先進樹再
	# reparent，_ready 那瞬間父節點還是 Main，佇列怪就被當成正規敵人生成
	# （實測踩坑：場上 5 隻）。reparent 換父不重跑 _ready，群組歸屬
	# 因此在進樹那一刻永久定下來
	holder.add_child(mon)
	# 怪在容器裡正常進樹：群組、hurtbox、_ready 全部照走——只有
	# 「思考」（_process/_physics_process）被 DISABLED 凍結。
	# ★ 用 DISABLED 不用 PAUSABLE：結算面板就是 get_tree().pause=True，
	# PAUSABLE 的佇列怪在結算那幾秒會集体醒過來（實測踩坑）；DISABLED 在
	# 任何 pause 狀態下都不動，放行一律靠上面显式改回 INHERIT。
	# 容器掛進目前區域（多區化）：切區連容器一起 free，佇列怪不跨區
	var host_parent: Node = _world if _world != null and is_instance_valid(_world) else get_parent()
	# ★ 章在進樹前蓋（同 _spawn 的注釋：換場 exit 回呼順序）
	GameManager.stamp_monster(mon)
	host_parent.add_child(holder)
	GameManager.register_monster(mon)
	_backlog.append(holder)


## 補怪節流：場上存活（alive＝register−死亡，佇列怪沒死過自然算活著，
## 所以存活只隨首批殲滅而下降）低於 threshold 才逐隻放行。
func _tick_backlog() -> void:
	if _backlog.is_empty():
		return
	var gm := get_node_or_null("/root/GameManager")
	if gm == null or not is_inside_tree():
		return
	# 結算中不放行（勝敗已定，別在結算面板背後多放一隻怪）。
	# AppState 是 GameManager 裡的內枚舉，字串取（--script 模式無全域名）
	var app_state: Variant = gm.get("AppState")
	if app_state != null:
		var state: int = int(gm.get("state"))
		var lost_v: int = int(app_state.get("LOST"))
		var won_v: int = int(app_state.get("WON"))
		if state == lost_v or state == won_v:
			return
	_backlog_guard += 1
	# 放行條件看「場上實際在打的怪」，不看 monsters_alive：alive 含佇列怪，
	# 且死亡計數在 Die 狀態結算時有延遲，容易在一次 _process 裡誤放行。
	# 只算 MonsterAI 根節點；hostile_monster 群組可能含掛在怪下的子物理體。
	var field := 0
	for m in get_tree().get_nodes_in_group("hostile_monster"):
		if m == null or not is_instance_valid(m):
			continue
		var scr: Script = m.get_script()
		if scr == null or not String(scr.resource_path).ends_with("MonsterAI.gd"):
			continue
		if not _in_wave_queue(m):
			if m.get("hp") == null or float(m.get("hp")) > 0.0:
				field += 1
	if field > wave_threshold:
		_backlog_guard = 0
		return
	if field > 0 and _backlog_guard < wave_refill_frames:
		return
	# ★ 巡拍 run36/37 踩雷：切區時容器隨舊區 free（或 mon 已被 reparent 走），
	# 佇列殘留死條目。run36 是 `h.get_child(0)` 對已釋放容器取子噴錯；run37
	# 修了那行還在 886 噴——真兇是 typed `var h: Node = _backlog.pop_front()`：
	# 對已釋放的 typed 元素「指派」本身就 invalid。先裸取、驗活才落地並出列，
	# 死條目直接丟掉繼續下一條
	var hv: Variant = _backlog[0]
	if hv == null or not (hv is Node) or not is_instance_valid(hv):
		_backlog.pop_front()
		return
	var h := hv as Node
	var mon := h.get_child(0) if h.get_child_count() > 0 else null
	if mon == null or not is_instance_valid(mon):
		_backlog.pop_front()
		return
	_backlog.pop_front()
	_backlog_guard = 0
	if mon is Node3D:
		# 解凍＝交還場景：先改 INHERIT 再摘出容器（順序不能反！
		# 容器 process_mode=ALWAYS，若先摘出，怪在那一瞬是 ALWAYS
		# 子嗣＝暫停中也醒著，結算面板背後會多一隻會動的殭屍怪——
		# won_boundary 實測踩坑）。reparent 後再補一次群組
		# （CharacterBase._ready 認得 WaveQueue 容器、生成時未入群）
		(mon as Node).process_mode = Node.PROCESS_MODE_INHERIT
		h.remove_child(mon)
		get_parent().add_child(mon)
		if mon.is_in_group("character") and not mon.is_in_group("hostile_monster"):
			mon.add_to_group("hostile_monster")
		# 出場演出：遠處一聲低吼（「深處有什麼醒了」的聽覺提示，不搶
		# 戰鬥音效）＋一小段塵爆標示出場位置。
		# ★ 用 get_parent()（場景層）不用 get_tree().current_scene：
		# save_test 手動 add_child 的場景不是 current_scene，特效會掛錯
		# 地方（實測雷）。
		# ★ 延後進樹的特效必須先 visible=false：容器是 PROCESS_MODE_ALWAYS，
		# queue_free 排隊中的怪在「摘出→deferred 進樹」之間仍會跑 _process，
		# 醒來的殭屍怪會把掛在自己底下的特效一起拖進場（won_boundary
		# 實測踩坑）。特效自己 tree_entered 時再現身
		var scene_root := get_parent()
		Sfx.play_at(&"monster_die", mon.global_position, -16.0, 0.75)
		var burst: PackedScene = load("res://scenes/fx/SummonBurst.tscn")
		if burst != null:
			var fx := burst.instantiate()
			fx.position = mon.position + Vector3(0, -0.23, 0)
			fx.visible = false
			# 掛到場景層（get_parent()=Main）而不是怪腳下：容器是
			# PROCESS_MODE_ALWAYS，掛怪底下＝特效進樹前被 queue_free
			# 排隊中的殭屍怪當子嗣拖著走（won_boundary 實測踩坑）
			# OneShotFx._ready 只 kick 當下「已在場」的粒子：本節點是
			# call_deferred 進樹，它的 _ready 早於掛特效——粒子 must 在
			# 特效自己進樹時手動補 kick（實測：沒有這段，deferred 掛的
			# SummonBurst 塵爆永不發射、幀計數永遠不減）
			fx.tree_entered.connect(func():
				fx.visible = true
				for c in fx.get_children():
					if c is GPUParticles3D and not (c as GPUParticles3D).emitting:
						(c as GPUParticles3D).emitting = true
			)
			scene_root.add_child.call_deferred(fx)
	h.queue_free()

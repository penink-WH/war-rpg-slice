extends Node3D
## 生成系統：依配置在世界生成點生魔物、在場內放遺物（任務目標物）

@export var warriors := 4
@export var mages := 2
@export var relics := 3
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
	_world = get_node_or_null("../World")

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
	_ready_frame = Engine.get_frames_drawn()
	if not _spawn_armed_pending:
		var t := get_tree().create_timer(0.001)
		t.timeout.connect(_on_spawn_timer)


var _pending_frames := 0
## _ready 執行時的引擎幀號（補跑 2 幀閘門用；-1 = 尚未 _ready）
var _ready_frame := -1


func _process(_delta: float) -> void:
	# 讀檔局（Main._enter_tree 已 arm_spawn_when_skipped）：本節點是
	# _process 狀態機的最早消費者——skip 就緒（Main 協程恢復段設好）後
	# 在這裡一次性生成，順序天然排在 Main 之前，回填鏈同幀點火
	if _spawn_armed_pending and _skip_ready:
		_spawn_armed_pending = false
		_spawn_defer_frames = 0
		if _spawn_pending:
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
	GameManager.monsters_total = GameManager.monsters_total + killed_v
	GameManager.monsters_alive = GameManager.monsters_total - killed_v
	GameManager.monster_count_changed.emit(
		GameManager.monsters_alive, GameManager.monsters_total)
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
	var points: Array[Vector3] = _world.call("spawn_points")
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
	# ★ 讀檔局的計數回填不在這裡做。踩過的坑（iter-16）：在 spawn_all 尾端
	# await 回填，呼叫端（Main._ready）拿不到協程對象（Godot 4.8 對 parse
	# 期回傳 void 的函式不給 await），只能輪詢旗標——但回填排在本函式的
	# await 之後、旗標點火更晚，而 register 鏈因 ModelHost 掛模型被推遲
	# 很多幀，任何「呼叫端自己等」的寫法都有競態。收斂：生成（本函式）
	# 與「等 register 穩定→回填→點火」（_spawn_all_deferred 尾段）都在
	# SpawnSystem 自己的協程裡一口氣做完


## BOSS 生成：讀檔時若存檔總數已含 BOSS（>= 基礎敵數＋1）視為已擊殺，跳過。
## BOSS 不佔普通生成點、不参与 _spread（體型大、固定鎮守北門）。
func _spawn_boss() -> void:
	if boss_scene == null:
		return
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
	get_parent().add_child(mon)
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
	# PAUSABLE 的佇列怪在結算那幾秒會集体醒過來（實測踩坑）；
	# DISABLED 在任何 pause 狀態下都不動，放行一律靠上面显式改回 INHERIT。
	get_parent().add_child(holder)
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
	var h: Node = _backlog.pop_front()
	if h == null or not is_instance_valid(h):
		return
	_backlog_guard = 0
	var mon := h.get_child(0) if h.get_child_count() > 0 else null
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

extends Node3D
## 生成系統：依配置在世界生成點生魔物、在場內放遺物（任務目標物）

@export var warriors := 4
@export var mages := 2
@export var relics := 3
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


signal settled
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
		return
	# 生成 Timer 丟失（場景暫停/訊號丟失）時的逐幀補跑。正常路徑
	# _on_spawn_timer 先清旗標，永遠輪不到這裡。
	# ★ 補跑有 2 幀閘門：實測踩坑（iter-16）手動 add_child 場景裡
	# Timer 與 ready 同幀觸發，Main 協程恢復段要再晚一幀——補跑必須等
	# 「_ready 已排定 pending 且至少過了 2 幀」才允許兜底
	if _spawn_pending and not _spawn_armed_pending:
		# _ready 排定時點：本幀計 0，下一幀起才累加
		if _ready_frame >= 0:
			_pending_frames = Engine.get_frames_drawn() - _ready_frame
		if _pending_frames < 2:
			pass
		elif _spawn_defer_frames > 0:
			_spawn_defer_frames -= 1
		else:
			_on_spawn_timer()
	if _backfill_wait:
		_step_backfill()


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
	for k in range(mini(_skip_monsters, total_mons), total_mons):
		var is_warrior := k < warriors
		var pos := _far_point(points, k, player_pos)
		_spawn(warrior_scene if is_warrior else mage_scene, pos)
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
	if b == null or not (b is MonsterAI):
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
	if not (m is MonsterAI):
		# --script（headless test）模式下 class_name 不在全域命名空間，
		# `as MonsterAI` 會得到 null——改 duck-typing，只認 register 訊號路徑
		if m != null:
			m.free()
		return
	var mon := m as MonsterAI
	if mon == null:
		mon = m
	mon.position = _spread(pos) + Vector3(0, 0.1, 0)
	get_parent().add_child(mon)
	GameManager.register_monster(mon)
